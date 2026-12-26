import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'adapters.dart';
import 'models.dart';
import 'report.dart';
import 'store.dart';
import 'summarizer.dart';

/// HTTP API. Endpoints:
///   GET  /health           status + mode + sourceInfo
///   POST /ingest           load reviews+crashes (adapter or JSON body)
///   GET  /reviews          list stored reviews
///   GET  /crashes          list stored crash groups
///   POST /digest/generate  build + store a digest, return it
///   GET  /digest/latest    latest stored digest (generates if none)
///   GET  /digest/history   stored digests, newest first (?limit=20)
///   GET  /report           HTML daily report
///
/// POST /ingest and POST /digest/generate require header `x-api-key`
/// when an API key is configured (constructor [apiKey], else env
/// DIGEST_API_KEY). With no key set they stay open for local demo use
/// and a warning is logged once.
class DigestServer {
  DigestServer({
    required this.store,
    required this.adapter,
    required this.summarizer,
    String? apiKey,
  }) : apiKey = (apiKey == null || apiKey.isEmpty) ? _envApiKey() : apiKey;

  static String? _envApiKey() {
    final key = Platform.environment['DIGEST_API_KEY'];
    return (key == null || key.isEmpty) ? null : key;
  }

  final DigestStore store;
  final ReviewSourceAdapter adapter;
  final Summarizer summarizer;
  final String? apiKey;

  Digest? _lastDigest;
  bool _warnedNoApiKey = false;

  Handler get handler {
    final router = Router()
      ..get('/health', _health)
      ..post('/ingest', _ingest)
      ..get('/reviews', _reviews)
      ..get('/crashes', _crashes)
      ..post('/digest/generate', _generate)
      ..get('/digest/latest', _latest)
      ..get('/digest/history', _history)
      ..get('/report', _report);
    return const Pipeline()
        .addMiddleware(_cors())
        .addMiddleware(logRequests())
        .addHandler(router.call);
  }

  Middleware _cors() => (inner) => (request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: _corsHeaders);
        }
        final response = await inner(request);
        return response.change(headers: _corsHeaders);
      };

  static const _corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, x-api-key',
  };

  Response _json(Object body, {int status = 200}) => Response(
        status,
        body: jsonEncode(body),
        headers: {'Content-Type': 'application/json'},
      );

  /// True when the request may run a write endpoint.
  bool _authorized(Request request) {
    final key = apiKey;
    if (key == null) {
      if (!_warnedNoApiKey) {
        _warnedNoApiKey = true;
        stderr.writeln('WARNING: DIGEST_API_KEY is not set — '
            'POST /ingest and POST /digest/generate are unauthenticated. '
            'Set DIGEST_API_KEY before exposing this server.');
      }
      return true;
    }
    return request.headers['x-api-key'] == key;
  }

  Response _unauthorized() => _json(
        {
          'error': 'unauthorized',
          'message': 'Missing or invalid x-api-key header.',
        },
        status: 401,
      );

  Future<Response> _health(Request _) async {
    final c = store.counts();
    final info = adapter.sourceInfo;
    return _json({
      'status': 'ok',
      'service': 'app-review-crash-digest',
      'mode': info.mode,
      'demoData': adapter.isDemoData,
      'adapter': adapter.name,
      'sourceInfo': info.toJson(),
      'summarizer': summarizer.name,
      'stored': {'reviews': c.reviews, 'crashes': c.crashes},
    });
  }

  /// Body options:
  ///  - empty / {"source": ...} -> load via configured adapter
  ///  - {"reviews":[...], "crashes":[...]} -> ingest payload directly
  Future<Response> _ingest(Request request) async {
    if (!_authorized(request)) return _unauthorized();
    final text = await request.readAsString();
    List<Review> reviews;
    List<CrashReport> crashes;
    DateTime? fetchedAt;
    if (text.trim().isEmpty) {
      final data = await adapter.fetch();
      reviews = data.reviews;
      crashes = data.crashes;
      fetchedAt = adapter.sourceInfo.fetchedAt;
    } else {
      final body = jsonDecode(text) as Map<String, dynamic>;
      if (body['reviews'] == null && body['crashes'] == null) {
        final data = await adapter.fetch();
        reviews = data.reviews;
        crashes = data.crashes;
        fetchedAt = adapter.sourceInfo.fetchedAt;
      } else {
        reviews = ((body['reviews'] as List?) ?? [])
            .map((e) => Review.fromJson(e as Map<String, dynamic>))
            .toList();
        crashes = ((body['crashes'] as List?) ?? [])
            .map((e) => CrashReport.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    }
    final written = store.ingest(reviews, crashes, fetchedAt: fetchedAt);
    return _json({
      'ingested': {'reviews': written.reviews, 'crashes': written.crashes},
      'mode': adapter.sourceInfo.mode,
      'demoData': adapter.isDemoData,
      'source': adapter.name,
      'sourceInfo': adapter.sourceInfo.toJson(),
    });
  }

  Future<Response> _reviews(Request request) async {
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 100;
    final reviews = store.allReviews().take(limit).toList();
    return _json({
      'count': reviews.length,
      'demoData': adapter.isDemoData,
      'reviews': reviews.map((r) => r.toJson()).toList(),
    });
  }

  Future<Response> _crashes(Request _) async {
    final crashes = store.allCrashes();
    return _json({
      'count': crashes.length,
      'totalEvents': crashes.fold<int>(0, (s, c) => s + c.eventCount),
      'demoData': adapter.isDemoData,
      'crashes': crashes.map((c) => c.toJson()).toList(),
    });
  }

  Future<Digest> _buildDigest() async {
    // Only rows from the current adapter's source belong in this mode's
    // digest (demo-seed vs app-store-rss). Separate DB files per mode
    // already prevent mixing; this filter is the safety net if a DB is
    // ever shared or a payload was ingested directly.
    List<Review> currentReviews() =>
        store.allReviews().where((r) => r.source == adapter.name).toList();
    List<CrashReport> currentCrashes() =>
        store.allCrashes().where((c) => c.source == adapter.name).toList();

    var reviews = currentReviews();
    var crashes = currentCrashes();
    if (reviews.isEmpty) {
      // First run convenience: load from the adapter so a single command
      // works. Explicit /ingest still does the same.
      final data = await adapter.fetch();
      store.ingest(data.reviews, data.crashes,
          fetchedAt: adapter.sourceInfo.fetchedAt);
      reviews = currentReviews();
      crashes = currentCrashes();
    }
    final digest = await summarizer.summarize(
      reviews: reviews,
      crashes: crashes,
      appName: adapter.appName,
      demoData: adapter.isDemoData,
      dataSource: adapter.sourceInfo,
    );
    store.saveDigest(digest);
    _lastDigest = digest;
    return digest;
  }

  Future<Response> _generate(Request request) async {
    if (!_authorized(request)) return _unauthorized();
    return _json((await _buildDigest()).toJson());
  }

  Future<Response> _latest(Request _) async {
    final stored = store.latestDigestJson();
    if (stored != null) return _json(stored);
    return _json((await _buildDigest()).toJson());
  }

  Future<Response> _history(Request request) async {
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 20;
    final digests = store.digestHistory(limit: limit.clamp(1, 100));
    return _json({'count': digests.length, 'digests': digests});
  }

  Future<Response> _report(Request _) async {
    final digest = _lastDigest ?? await _buildDigest();
    return Response.ok(
      renderReportHtml(digest),
      headers: {'Content-Type': 'text/html; charset=utf-8'},
    );
  }
}
