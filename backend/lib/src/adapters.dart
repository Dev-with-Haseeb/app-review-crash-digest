import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// A source of reviews + crashes. Two adapters ship: the demo seed and
/// Apple's public App Store reviews feed (real data, no credentials).
/// A client build plugs in Google Play / App Store Connect / Crashlytics
/// adapters behind this same interface without touching digest/report code.
///
/// [name] doubles as the `source` stamped on every review/crash the
/// adapter produces, which is how the server filters a mixed database
/// down to the current mode's rows.
abstract interface class ReviewSourceAdapter {
  String get name;
  bool get isDemoData;
  String get appName;
  DataSourceInfo get sourceInfo;
  Future<({List<Review> reviews, List<CrashReport> crashes})> fetch();
}

/// Reads the clearly-labelled demo dataset from a JSON file.
class DemoSeedAdapter implements ReviewSourceAdapter {
  DemoSeedAdapter(this.seedPath);

  final String seedPath;

  @override
  String get name => 'demo-seed';

  @override
  bool get isDemoData => true;

  @override
  String get appName => _appName;
  String _appName = 'Demo app';

  @override
  DataSourceInfo get sourceInfo => DataSourceInfo(
        mode: 'demo',
        label: 'Demo data (fictional app, invented reviews and crashes)',
        appName: _appName,
        crashData: 'demo',
      );

  @override
  Future<({List<Review> reviews, List<CrashReport> crashes})> fetch() async {
    final raw = await File(seedPath).readAsString();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    _appName = json['appName'] as String? ?? 'Demo app';
    final reviews = (json['reviews'] as List)
        .map((e) => Review.fromJson(e as Map<String, dynamic>))
        .toList();
    final crashes = (json['crashes'] as List)
        .map((e) => CrashReport.fromJson(e as Map<String, dynamic>))
        .toList();
    return (reviews: reviews, crashes: crashes);
  }
}

/// Fetches a URL and returns the response body. Injectable so tests can
/// run fully offline against inline fixtures.
typedef JsonFetcher = Future<String> Function(Uri url);

Future<String> _httpGet(Uri url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader,
        'app-review-crash-digest/1.1 (portfolio demo)');
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) {
      throw HttpException('GET $url -> HTTP ${resp.statusCode}');
    }
    return body;
  } finally {
    client.close();
  }
}

/// Real public reviews from Apple's App Store RSS feed (no auth needed):
///   https://itunes.apple.com/{country}/rss/customerreviews/
///       id={appId}/sortBy=mostRecent/json
/// Returns up to ~50 most recent reviews. Crash data is NOT public, so
/// [fetch] always returns `crashes: []` — a client version connects
/// Crashlytics / Play Console for that half.
///
/// Responses are cached on disk (default `data/cache/`, 6h TTL) so
/// restarts and repeated ingests don't hammer Apple; `refresh: true`
/// bypasses the cache.
///
/// Presets: default target is the Google Ads app (id 1037457231, US —
/// plenty of recent, mostly 1-star reviews, good digest material).
/// Alternative: Wonderous (id 1612491897) is a well-known Flutter app
/// but has almost no public reviews, so it makes a poor demo target.
class AppStoreReviewsAdapter implements ReviewSourceAdapter {
  AppStoreReviewsAdapter({
    required this.appId,
    this.country = 'us',
    String? appName,
    this.cacheDir = 'data/cache',
    this.cacheTtl = const Duration(hours: 6),
    this.refresh = false,
    JsonFetcher? fetcher,
    DateTime Function()? clock,
  })  : _appNameOverride = appName,
        _fetcher = fetcher ?? _httpGet,
        _clock = clock ?? DateTime.now;

  static const defaultAppId = '1037457231'; // Google Ads (US)
  static const wonderousAppId = '1612491897'; // alternative preset, few reviews

  final String appId;
  final String country;
  final String cacheDir;
  final Duration cacheTtl;
  final bool refresh;
  final String? _appNameOverride;
  final JsonFetcher _fetcher;
  final DateTime Function() _clock;

  String? _resolvedAppName;
  DateTime? _fetchedAt;
  bool _lastFetchFromCache = false;

  @override
  String get name => 'app-store-rss';

  @override
  bool get isDemoData => false;

  @override
  String get appName =>
      _appNameOverride ?? _resolvedAppName ?? 'App Store app $appId';

  /// When the current payload was fetched from Apple (null before the
  /// first fetch; the cache's original fetch time on a cache hit).
  DateTime? get fetchedAt => _fetchedAt;

  bool get lastFetchFromCache => _lastFetchFromCache;

  @override
  DataSourceInfo get sourceInfo => DataSourceInfo(
        mode: 'real',
        label: 'Real public reviews from Apple App Store '
            '(${country.toUpperCase()})',
        appName: appName,
        store: 'Apple App Store',
        appId: appId,
        country: country,
        fetchedAt: _fetchedAt,
        crashData: 'not-public',
      );

  Uri get _reviewsUrl =>
      Uri.parse('https://itunes.apple.com/$country/rss/customerreviews/'
          'id=$appId/sortBy=mostRecent/json');

  Uri get _lookupUrl =>
      Uri.parse('https://itunes.apple.com/lookup?id=$appId&country=$country');

  File get _cacheFile => File('$cacheDir/appstore-$appId-$country.json');

  @override
  Future<({List<Review> reviews, List<CrashReport> crashes})> fetch() async {
    if (!refresh) {
      final cached = await _readCache();
      if (cached != null) {
        _fetchedAt = cached.fetchedAt;
        _resolvedAppName = cached.appName ?? _resolvedAppName;
        _lastFetchFromCache = true;
        return (
          reviews: parseReviews(cached.payload),
          crashes: const <CrashReport>[]
        );
      }
    }

    final raw = await _fetcher(_reviewsUrl);
    final payload = jsonDecode(raw);
    _fetchedAt = _clock().toUtc();
    _lastFetchFromCache = false;
    if (_appNameOverride == null) {
      _resolvedAppName = await _lookupAppName() ?? _resolvedAppName;
    }
    await _writeCache(payload);
    return (reviews: parseReviews(payload), crashes: const <CrashReport>[]);
  }

  /// Best-effort app-name lookup; failure just leaves the fallback name.
  Future<String?> _lookupAppName() async {
    try {
      final json = jsonDecode(await _fetcher(_lookupUrl));
      final results = (json as Map<String, dynamic>)['results'] as List?;
      if (results == null || results.isEmpty) return null;
      return (results.first as Map<String, dynamic>)['trackName'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<({DateTime fetchedAt, String? appName, Object? payload})?>
      _readCache() async {
    try {
      final file = _cacheFile;
      if (!await file.exists()) return null;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final fetchedAt = DateTime.parse(json['fetchedAt'] as String);
      if (_clock().toUtc().difference(fetchedAt) > cacheTtl) return null;
      return (
        fetchedAt: fetchedAt,
        appName: json['appName'] as String?,
        payload: json['payload'],
      );
    } catch (_) {
      return null; // corrupt cache = cache miss, refetch live
    }
  }

  Future<void> _writeCache(Object? payload) async {
    try {
      await Directory(cacheDir).create(recursive: true);
      await _cacheFile.writeAsString(jsonEncode({
        'fetchedAt': _fetchedAt!.toIso8601String(),
        'appId': appId,
        'country': country,
        'appName': _appNameOverride ?? _resolvedAppName,
        'payload': payload,
      }));
    } catch (_) {
      // Cache is an optimisation; a read-only disk must not break ingest.
    }
  }

  /// Parses an Apple customer-reviews feed payload (decoded JSON, or a
  /// raw JSON string). Entries without `im:rating` (the feed's app-info
  /// entry) are skipped; duplicate review ids are dropped, first wins.
  static List<Review> parseReviews(Object? payload) {
    final json = payload is String ? jsonDecode(payload) : payload;
    if (json is! Map<String, dynamic>) return const [];
    final feed = json['feed'] as Map<String, dynamic>?;
    final entry = feed?['entry'];
    // Apple returns a bare object instead of a list for a single entry.
    final entries = entry is List
        ? entry
        : entry is Map<String, dynamic>
            ? [entry]
            : const [];

    String label(Object? node) =>
        node is Map<String, dynamic> ? (node['label'] as String? ?? '') : '';

    final seen = <String>{};
    final reviews = <Review>[];
    for (final e in entries) {
      if (e is! Map<String, dynamic>) continue;
      final rating = int.tryParse(label(e['im:rating']));
      if (rating == null) continue; // app-info entry, not a review
      final rawId = label(e['id']);
      if (rawId.isEmpty || !seen.add(rawId)) continue; // dedupe by id
      final author = e['author'] as Map<String, dynamic>?;
      reviews.add(Review(
        id: 'appstore-$rawId',
        rating: rating.clamp(1, 5),
        title: label(e['title']),
        body: label(e['content']),
        author: label(author?['name']).isEmpty
            ? 'Anonymous'
            : label(author?['name']),
        platform: 'ios',
        appVersion: label(e['im:version']),
        date: DateTime.tryParse(label(e['updated'])) ?? DateTime.now(),
        source: 'app-store-rss',
      ));
    }
    return reviews;
  }
}

/// Placeholder showing where a real store adapter plugs in. Intentionally
/// not implemented in the demo: it needs the client's own store credentials,
/// which a portfolio demo must never hold.
class GooglePlayAdapter implements ReviewSourceAdapter {
  @override
  String get name => 'google-play';

  @override
  bool get isDemoData => false;

  @override
  String get appName => 'Google Play app (client build only)';

  @override
  DataSourceInfo get sourceInfo => DataSourceInfo(
        mode: 'real',
        label: 'Google Play (client build only)',
        appName: appName,
        store: 'Google Play',
        crashData: 'client-only',
      );

  @override
  Future<({List<Review> reviews, List<CrashReport> crashes})> fetch() =>
      throw UnimplementedError(
        'Client build: call Play Developer API reviews endpoint + '
        'Crashlytics export with the client-owned service account.',
      );
}
