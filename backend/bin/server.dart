import 'dart:io';

import 'package:digest_backend/digest_backend.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

/// App Review & Crash Digest backend.
///
/// Demo mode (default, fictional PulseFit data):
///   dart run bin/server.dart [--seed-now]
///
/// Real mode (public Apple App Store reviews, no credentials needed):
///   dart run bin/server.dart --mode real --fetch-now
///   dart run bin/server.dart --mode real --app-id 1037457231 --country us
///
/// Flags:
///   --mode demo|real   data mode (env DIGEST_MODE, default demo)
///   --app-id <id>      App Store app id (env APPSTORE_APP_ID,
///                      default 1037457231 = Google Ads;
///                      alternative preset 1612491897 = Wonderous,
///                      a Flutter app with almost no public reviews)
///   --country <cc>     storefront (env APPSTORE_COUNTRY, default us)
///   --app-name <name>  override the looked-up app name (real mode)
///   --fetch-now        ingest from the adapter on startup
///                      (--seed-now is kept as a demo-mode alias)
///   --refresh          bypass the 6h on-disk App Store cache (real mode)
///   --cache-dir <dir>  cache directory (default data/cache)
///   --seed <path>      demo seed file (default data/seed.json)
///   --db <path>        SQLite file (default digest.db in demo mode,
///                      digest-real.db in real mode, so demo and real
///                      rows never mix)
///   --port <n>         HTTP port (env PORT, default 8080)
///
/// Env:
///   AI_API_KEY / AI_BASE_URL / AI_MODEL  enable an OpenAI-compatible LLM
///                      summarizer; without them the rule-based summarizer
///                      runs ($0, no key) and is labelled as such.
///   DIGEST_API_KEY     when set, POST /ingest and POST /digest/generate
///                      require a matching x-api-key header.
Future<void> main(List<String> args) async {
  final env = Platform.environment;
  String arg(String name, String fallback) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  bool has(String name) => args.contains(name);

  if (has('--help') || has('-h')) {
    stdout.writeln('Usage: dart run bin/server.dart [--mode demo|real] '
        '[--app-id 1037457231] [--country us] [--app-name NAME] '
        '[--fetch-now] [--refresh] [--port 8080] [--db PATH] '
        '[--seed data/seed.json] [--seed-now]');
    return;
  }

  final mode = arg('--mode', env['DIGEST_MODE'] ?? 'demo').toLowerCase();
  if (mode != 'demo' && mode != 'real') {
    stderr.writeln('Unknown --mode "$mode" (expected demo or real).');
    exit(64);
  }
  final real = mode == 'real';

  final port = int.parse(arg('--port', env['PORT'] ?? '8080'));
  final seedPath = arg('--seed', 'data/seed.json');
  // Separate DB per mode by default: demo rows and real rows never mix.
  final dbPath = arg('--db', real ? 'digest-real.db' : 'digest.db');

  final ReviewSourceAdapter adapter;
  if (real) {
    adapter = AppStoreReviewsAdapter(
      appId: arg('--app-id',
          env['APPSTORE_APP_ID'] ?? AppStoreReviewsAdapter.defaultAppId),
      country: arg('--country', env['APPSTORE_COUNTRY'] ?? 'us'),
      appName: has('--app-name') ? arg('--app-name', '') : null,
      cacheDir: arg('--cache-dir', 'data/cache'),
      refresh: has('--refresh'),
    );
  } else {
    adapter = DemoSeedAdapter(seedPath);
  }

  final store = DigestStore(dbPath);
  final server = DigestServer(
    store: store,
    adapter: adapter,
    summarizer: summarizerFromEnv(env),
    apiKey: env['DIGEST_API_KEY'],
  );

  if (has('--fetch-now') || has('--seed-now')) {
    try {
      final data = await adapter.fetch();
      final written = store.ingest(data.reviews, data.crashes,
          fetchedAt: adapter.sourceInfo.fetchedAt);
      final dates = data.reviews.map((r) => r.date).toList()..sort();
      final range = dates.isEmpty
          ? 'no reviews'
          : '${dates.first.toIso8601String().substring(0, 10)} .. '
              '${dates.last.toIso8601String().substring(0, 10)}';
      stdout.writeln('Ingested ${written.reviews} reviews, '
          '${written.crashes} crash groups ($range)'
          '${adapter is AppStoreReviewsAdapter && adapter.lastFetchFromCache ? ' [from cache]' : ''}.');
    } catch (e) {
      stderr.writeln('Startup fetch failed: $e');
      stderr.writeln('Server still starting; retry with POST /ingest.');
    }
  }

  final http = await shelf_io.serve(server.handler, '0.0.0.0', port);
  final info = adapter.sourceInfo;
  stdout.writeln('App Review & Crash Digest backend '
      '(${real ? 'REAL DATA' : 'DEMO DATA'})');
  stdout.writeln('  mode:   ${info.mode} — ${info.label}');
  stdout.writeln('  app:    ${adapter.appName}'
      '${real ? ' (id ${info.appId}, ${info.country})' : ''}');
  stdout.writeln('  db:     $dbPath');
  stdout.writeln(
      '  auth:   ${server.apiKey == null ? 'DIGEST_API_KEY not set (write endpoints open, local use only)' : 'x-api-key required on write endpoints'}');
  stdout.writeln('  http://localhost:${http.port}/health');
  stdout.writeln('  POST http://localhost:${http.port}/ingest');
  stdout.writeln('  POST http://localhost:${http.port}/digest/generate');
  stdout.writeln('  GET  http://localhost:${http.port}/digest/latest');
  stdout.writeln('  GET  http://localhost:${http.port}/digest/history');
  stdout.writeln('  GET  http://localhost:${http.port}/report');
}
