import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../domain/digest.dart';

/// Talks to the custom Dart backend. Falls back to a bundled sample digest
/// (generated from the same demo seed) when the backend is not running,
/// so the demo never shows a dead screen — and says so in the UI.
class DigestRepository {
  DigestRepository({
    http.Client? client,
    this.baseUrl = _defaultBaseUrl,
    this.apiKey = _defaultApiKey,
  }) : _injectedClient = client;

  /// Override at build/run time:
  /// flutter run -d chrome --dart-define=API_BASE=http://localhost:8080
  static const _defaultBaseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://localhost:8080',
  );

  /// Sent as `x-api-key` on POST /digest/generate when non-empty, for
  /// backends started with an API key configured:
  /// flutter run -d chrome --dart-define=DIGEST_API_KEY=...
  static const _defaultApiKey = String.fromEnvironment('DIGEST_API_KEY');

  final http.Client? _injectedClient;
  http.Client get _client => _injectedClient ?? http.Client();
  final String baseUrl;
  final String apiKey;

  Future<Digest> fetchLatest() async {
    try {
      final resp = await _client
          .get(Uri.parse('$baseUrl/digest/latest'))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        return Digest.fromJson(
            (jsonDecode(resp.body) as Map).cast<String, dynamic>());
      }
    } catch (_) {
      // fall through to bundled sample
    }
    return _bundledSample();
  }

  /// Past digests, newest first, from GET /digest/history
  /// (`{count, digests: [...]}`). Returns an empty list when the
  /// backend is unreachable — the history screen shows an offline
  /// empty state rather than an error.
  Future<List<Digest>> fetchHistory() async {
    try {
      final resp = await _client
          .get(Uri.parse('$baseUrl/digest/history'))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final list = decoded is Map ? decoded['digests'] : decoded;
        if (list is List) {
          return list
              .whereType<Map>()
              .map((e) => Digest.fromJson(e.cast<String, dynamic>()))
              .toList(growable: false);
        }
      }
    } catch (_) {
      // offline / malformed: empty history, handled gracefully in UI
    }
    return const [];
  }

  /// Asks the backend to regenerate the digest from stored data.
  Future<Digest> regenerate() async {
    try {
      final resp = await _client
          .post(
            Uri.parse('$baseUrl/digest/generate'),
            headers: apiKey.isEmpty ? null : {'x-api-key': apiKey},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        return Digest.fromJson(
            (jsonDecode(resp.body) as Map).cast<String, dynamic>());
      }
    } catch (_) {
      // fall through
    }
    return _bundledSample();
  }

  Future<Digest> _bundledSample() async {
    final raw = await rootBundle.loadString('assets/digest_sample.json');
    return Digest.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>(),
        fromBundledSample: true);
  }
}
