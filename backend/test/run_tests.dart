/// Dependency-free test runner (no package:test needed, runs offline):
///   dart run test/run_tests.dart
/// Exits non-zero on the first failure count > 0.
/// All network access is faked: adapter fixtures are inline JSON and the
/// LLM provider is tested against a local mock HttpServer.
import 'dart:convert';
import 'dart:io';

import 'package:digest_backend/digest_backend.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:sqlite3/sqlite3.dart' show sqlite3;

int _passed = 0;
int _failed = 0;

void check(bool condition, String label) {
  if (condition) {
    _passed++;
    stdout.writeln('  PASS  $label');
  } else {
    _failed++;
    stdout.writeln('  FAIL  $label');
  }
}

Review mkReview(String id, int rating, String body, DateTime date,
        {String source = 'app-store-rss', String title = ''}) =>
    Review(
      id: id,
      rating: rating,
      title: title,
      body: body,
      author: 'Tester $id',
      platform: 'ios',
      appVersion: '5.0',
      date: date,
      source: source,
    );

Future<void> main() async {
  stdout.writeln('Summarizer + store + report (demo mode)');
  final adapter = DemoSeedAdapter('data/seed.json');
  final data = await adapter.fetch();
  check(data.reviews.length >= 50,
      'seed has >=50 reviews (${data.reviews.length})');
  check(data.crashes.length == 20, 'seed has 20 crash groups');
  check(
      adapter.sourceInfo.mode == 'demo' &&
          adapter.sourceInfo.crashData == 'demo',
      'demo sourceInfo labelled demo');

  final digest = await RuleBasedSummarizer().summarize(
    reviews: data.reviews,
    crashes: data.crashes,
    appName: adapter.appName,
    demoData: true,
    dataSource: adapter.sourceInfo,
  );
  check(digest.demoData, 'digest labelled demo data');
  check(digest.issues.isNotEmpty, 'digest has issue groups');
  final topKeys = digest.issues.take(3).map((i) => i.key).toSet();
  check(topKeys.contains('login-crash'), 'login crash in top 3 ($topKeys)');
  check(topKeys.contains('data-loss-sync'), 'data-loss sync in top 3');
  check(['critical', 'high'].contains(digest.issues.first.severity),
      'top issue severity critical/high (${digest.issues.first.severity})');
  check(digest.fixOrder.length == 5, 'fix order has 5 entries');
  check(digest.totalCrashEvents == 683,
      'total crash events 683 (${digest.totalCrashEvents})');
  check(
      digest.issues.every(
          (i) => i.exampleQuote.isNotEmpty && i.suggestedAction.isNotEmpty),
      'every issue has quote + suggested action');
  check(digest.urgentFlags.isNotEmpty, 'urgent flags present');
  check(digest.summarizerLabel == 'Rule-based summary',
      'demo digest summarizerLabel is rule-based');
  check(digest.dataSource.mode == 'demo', 'demo digest dataSource mode demo');
  check(!digest.summary.contains('★') && digest.summary.contains('/5'),
      'summary uses /5, no broken star glyph');
  final distSum =
      digest.ratingDistribution.values.fold<int>(0, (s, n) => s + n);
  check(distSum == data.reviews.length,
      'ratingDistribution sums to review count ($distSum)');
  final digestJson = digest.toJson();
  check(
      (digestJson['stats']['ratingDistribution'] as Map)
              .keys
              .toSet()
              .containsAll({'1', '2', '3', '4', '5'}) &&
          digestJson['dataSource']['mode'] == 'demo' &&
          digestJson['summarizerLabel'] == 'Rule-based summary',
      'digest JSON carries ratingDistribution/dataSource/summarizerLabel');
  check(digest.trendPoints.isNotEmpty, 'trendPoints present (demo)');
  check(
      digest.trendPoints
          .every((t) => t.count > 0 && t.avgRating >= 1 && t.avgRating <= 5),
      'trendPoints buckets sane');
  final trendDates = digest.trendPoints.map((t) => t.date).toList();
  check(trendDates.toString() == ([...trendDates]..sort()).toString(),
      'trendPoints chronological');
  check(digest.volumeBars.isNotEmpty && digest.volumeBars.length <= 14,
      'volumeBars present, <=14 bars (${digest.volumeBars.length})');
  check(
      digest.volumeBars.fold<int>(0, (s, v) => s + v.reviews) <=
          data.reviews.length,
      'volumeBars review counts within total');
  check(
      digest.issues.every((i) => i.reviews.length <= 20) &&
          digest.issues.first.reviews.isNotEmpty,
      'issue groups carry capped reviews');
  final issueJson = (digestJson['issues'] as List).first as Map;
  check((issueJson['reviews'] as List).isNotEmpty,
      'issue reviews serialized in JSON');

  final empty = await RuleBasedSummarizer().summarize(
      reviews: const [],
      crashes: const [],
      appName: 'Empty',
      demoData: true,
      dataSource: adapter.sourceInfo);
  check(empty.issues.isEmpty && empty.headline.contains('Quiet'),
      'empty input handled');

  final store = DigestStore.memory();
  final written = store.ingest(data.reviews, data.crashes);
  check(written.reviews == data.reviews.length, 'ingest writes reviews');
  check(store.allCrashes().length == 20, 'crashes read back');
  store.ingest(data.reviews, data.crashes);
  check(store.counts().reviews == data.reviews.length,
      're-ingest idempotent (upsert)');
  store.saveDigest(digest);
  check(store.latestDigestJson()?['id'] == digest.id, 'digest persisted');

  final html = renderReportHtml(digest);
  check(html.contains('Daily App Digest'), 'report has title');
  check(html.contains('Demo data'), 'report labels demo data');
  check(html.contains(digest.issues.first.title), 'report shows top issue');
  check(html.contains('#0A5CB2'), 'report uses royal blue brand');
  check(!html.contains('<script'), 'report has no scripts (email-safe)');
  check(html.contains('Rule-based summary'),
      'report header/footer show summarizer label');
  check(html.contains('new crash events'), 'demo report keeps crash stat cell');
  check(!html.contains('★'), 'report has no broken star glyph');

  stdout.writeln('App Store adapter (fixture, cache, dedupe)');
  Map<String, dynamic> entry(String id, String? rating, String title,
          String content, String author, String updated) =>
      {
        'id': {'label': id},
        if (rating != null) 'im:rating': {'label': rating},
        'im:version': {'label': '5.0.1'},
        'title': {'label': title},
        'content': {'label': content},
        'author': {
          'name': {'label': author}
        },
        'updated': {'label': updated},
      };
  final fixture = jsonEncode({
    'feed': {
      'entry': [
        entry(
            '111',
            '1',
            'Charged twice',
            'I was charged twice and want a refund',
            'Sam',
            '2026-12-10T10:00:00-07:00'),
        entry('222', '5', 'Great', 'Love it, easy to use', 'Jo',
            '2026-12-12T09:30:00-07:00'),
        entry('111', '1', 'Charged twice (dupe)', 'duplicate id', 'Sam',
            '2026-12-10T10:00:00-07:00'),
        entry('999', null, 'App info entry', 'no rating here', 'Apple',
            '2026-12-12T00:00:00-07:00'),
      ],
    },
  });
  final fixture2 = jsonEncode({
    'feed': {
      'entry': [
        entry('333', '2', 'Slow', 'Loading takes forever', 'Kim',
            '2026-12-15T08:00:00-07:00'),
      ],
    },
  });
  final lookup = jsonEncode({
    'resultCount': 1,
    'results': [
      {'trackName': 'Google Ads'}
    ],
  });

  final cacheDir = await Directory.systemTemp.createTemp('digest-cache-test-');
  var fetchCalls = 0;
  Future<String> fakeFetch(Uri url) async {
    fetchCalls++;
    return url.path.contains('lookup') ? lookup : fixture;
  }

  final appStore = AppStoreReviewsAdapter(
    appId: '1037457231',
    country: 'us',
    cacheDir: cacheDir.path,
    fetcher: fakeFetch,
  );
  final real = await appStore.fetch();
  check(real.reviews.length == 2,
      'adapter parses 2 reviews, skips no-rating + dedupes (${real.reviews.length})');
  check(real.crashes.isEmpty, 'adapter returns no crashes (not public)');
  final first = real.reviews.first;
  check(
      first.id == 'appstore-111' &&
          first.platform == 'ios' &&
          first.source == 'app-store-rss' &&
          first.author == 'Sam' &&
          first.appVersion == '5.0.1' &&
          first.rating == 1,
      'adapter maps id/platform/source/author/version/rating');
  check(appStore.appName == 'Google Ads',
      'app name resolved via lookup (${appStore.appName})');
  final info = appStore.sourceInfo;
  check(
      info.mode == 'real' &&
          info.store == 'Apple App Store' &&
          info.appId == '1037457231' &&
          info.country == 'us' &&
          info.fetchedAt != null &&
          info.crashData == 'not-public',
      'real sourceInfo metadata complete');
  check(await File('${cacheDir.path}/appstore-1037457231-us.json').exists(),
      'cache file written');
  check(fetchCalls == 2, 'one reviews fetch + one lookup ($fetchCalls)');

  final cachedAdapter = AppStoreReviewsAdapter(
    appId: '1037457231',
    country: 'us',
    cacheDir: cacheDir.path,
    fetcher: (_) async => throw StateError('network must not be called'),
  );
  final fromCache = await cachedAdapter.fetch();
  check(fromCache.reviews.length == 2 && cachedAdapter.lastFetchFromCache,
      'second fetch served from cache within TTL');
  check(cachedAdapter.appName == 'Google Ads', 'app name restored from cache');
  check(
      cachedAdapter.sourceInfo.fetchedAt?.toIso8601String() ==
          info.fetchedAt?.toIso8601String(),
      'cache preserves original fetchedAt');

  final refreshAdapter = AppStoreReviewsAdapter(
    appId: '1037457231',
    country: 'us',
    cacheDir: cacheDir.path,
    refresh: true,
    fetcher: (url) async => url.path.contains('lookup') ? lookup : fixture2,
  );
  final refreshed = await refreshAdapter.fetch();
  check(
      refreshed.reviews.length == 1 &&
          refreshed.reviews.first.id == 'appstore-333' &&
          !refreshAdapter.lastFetchFromCache,
      '--refresh bypasses cache');

  final staleAdapter = AppStoreReviewsAdapter(
    appId: '1037457231',
    country: 'us',
    cacheDir: cacheDir.path,
    clock: () => DateTime.now().add(const Duration(hours: 7)),
    fetcher: (url) async => url.path.contains('lookup') ? lookup : fixture,
  );
  final stale = await staleAdapter.fetch();
  check(stale.reviews.length == 2 && !staleAdapter.lastFetchFromCache,
      'expired cache (TTL 6h) refetches');
  await cacheDir.delete(recursive: true);

  stdout.writeln('Real-mode digest (generic clusters)');
  final realInfo = DataSourceInfo(
    mode: 'real',
    label: 'Real public reviews from Apple App Store (US)',
    appName: 'Google Ads',
    store: 'Apple App Store',
    appId: '1037457231',
    country: 'us',
    fetchedAt: DateTime.utc(2026, 12, 20, 10),
    crashData: 'not-public',
  );
  final realReviews = <Review>[
    for (var i = 0; i < 12; i++)
      mkReview(
          'bill-$i',
          1,
          'Charged again, billed twice, budget blown, want a refund',
          DateTime(2026, 9, 7).add(Duration(days: i * 7)),
          title: 'Overcharged'),
    for (var i = 0; i < 3; i++)
      mkReview('login-$i', 2, 'Cannot sign in, locked out of my account',
          DateTime(2026, 12, 1 + i)),
    for (var i = 0; i < 3; i++)
      mkReview('happy-$i', 5, 'Great app, love it, very helpful',
          DateTime(2026, 12, 5 + i)),
    mkReview('other-1', 1, 'Terrible. Worst experience ever, deleting it.',
        DateTime(2026, 12, 8)),
    mkReview('other-2', 1, 'Awful, do not download this thing.',
        DateTime(2026, 12, 9)),
  ];
  final realDigest = await RuleBasedSummarizer().summarize(
    reviews: realReviews,
    crashes: const [],
    appName: 'Google Ads',
    demoData: false,
    dataSource: realInfo,
  );
  final byKey = {for (final i in realDigest.issues) i.key: i};
  check(byKey.containsKey('billing-charges'),
      'generic billing cluster present (${byKey.keys.toList()})');
  check(['critical', 'high'].contains(byKey['billing-charges']?.severity),
      '12 one-star billing reviews = critical/high without crash data (${byKey['billing-charges']?.severity})');
  check(byKey['login-account']?.reviewCount == 3, 'login cluster matched');
  check(
      byKey['positive-praise']?.reviewCount == 3 &&
          byKey['positive-praise']?.severity == 'low',
      'positive praise group, low severity');
  check(byKey['other-complaints']?.reviewCount == 2,
      'unmatched low-star reviews land in other-complaints');
  check(!realDigest.demoData && realDigest.dataSource.mode == 'real',
      'real digest not labelled demo');
  check(
      realDigest.summary.contains('real public reviews') &&
          realDigest.summary.contains('Apple App Store (US)') &&
          realDigest.summary.contains('fetched 2026-12-20'),
      'real summary states source + fetched date');
  check(
      realDigest.summary.contains(
          'Crash data is not public — connect Crashlytics/Play Console in a client version.'),
      'real summary carries crash-data note');
  check(!realDigest.summary.contains('★') && realDigest.summary.contains('/5'),
      'real summary uses /5, no star glyph');
  check(realDigest.summarizerLabel == 'Rule-based summary',
      'real digest rule-based label');
  check(
      realDigest.ratingDistribution[1] == 14 &&
          realDigest.ratingDistribution[5] == 3,
      'real ratingDistribution counts (${realDigest.ratingDistribution})');
  check(realDigest.trendPoints.length >= 10,
      'weekly trendPoints over long dataset (${realDigest.trendPoints.length})');
  check(realDigest.volumeBars.isNotEmpty && realDigest.volumeBars.length <= 14,
      'weekly volumeBars for sparse/long dataset (${realDigest.volumeBars.length})');
  check(realDigest.volumeBars.every((v) => v.crashEvents == 0),
      'real volumeBars have zero crash events');
  check(byKey['billing-charges']!.reviews.length == 12,
      'billing group carries its reviews');
  final realJson = realDigest.toJson();
  check(
      realJson['dataSource']['store'] == 'Apple App Store' &&
          realJson['stats']['ratingDistribution']['1'] == 14 &&
          (realJson['trendPoints'] as List).isNotEmpty &&
          (realJson['volumeBars'] as List).isNotEmpty,
      'real digest JSON shape complete');

  final capped = await RuleBasedSummarizer().summarize(
    reviews: [
      for (var i = 0; i < 25; i++)
        mkReview('cap-$i', 1, 'charged and billed, refund please',
            DateTime(2026, 12, 1).add(Duration(hours: i))),
    ],
    crashes: const [],
    appName: 'Google Ads',
    demoData: false,
    dataSource: realInfo,
  );
  final cappedBilling =
      capped.issues.firstWhere((i) => i.key == 'billing-charges');
  check(cappedBilling.reviewCount == 25 && cappedBilling.reviews.length == 20,
      'issue reviews capped at 20, count keeps total');
  check(
      cappedBilling.reviews.first.id == 'cap-24', 'issue reviews newest first');

  final again = await RuleBasedSummarizer().summarize(
    reviews: realReviews,
    crashes: const [],
    appName: 'Google Ads',
    demoData: false,
    dataSource: realInfo,
  );
  check(again.id != realDigest.id,
      'digest ids unique per generation (${realDigest.id} vs ${again.id})');

  final realHtml = renderReportHtml(realDigest);
  check(
      realHtml.contains('Real public reviews from Apple App Store (US)') &&
          realHtml.contains('fetched 2026-12-20'),
      'report real-mode banner with store + fetched date');
  check(realHtml.contains('Crash data is not public'),
      'report banner carries crash-data note');
  check(!realHtml.contains('Demo data:'), 'real report has no demo banner');
  check(realHtml.contains('Rule-based summary'),
      'real report shows summarizer label');
  check(
      realHtml.contains('total reviews') &&
          !realHtml.contains('new crash events'),
      'real report stat cell swaps crash events for total reviews');
  check(!realHtml.contains('<script') && !realHtml.contains('★'),
      'real report email-safe, no star glyph');

  stdout.writeln('LLM summarizer (local mock provider)');
  var mockFails = false;
  final mock = await HttpServer.bind('127.0.0.1', 0);
  mock.listen((request) async {
    await request.drain<void>();
    if (mockFails) {
      request.response.statusCode = 500;
      request.response.write('provider down');
    } else {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'choices': [
          {
            'message': {
              'content': jsonEncode({
                'headline': 'AI rewritten headline',
                'summary': 'AI rewritten summary.',
              }),
            },
          },
        ],
      }));
    }
    await request.response.close();
  });
  final llm = OpenAiCompatibleSummarizer(
    apiKey: 'test-key',
    baseUrl: 'http://127.0.0.1:${mock.port}/v1',
    model: 'mock-model',
  );
  final aiDigest = await llm.summarize(
    reviews: realReviews,
    crashes: const [],
    appName: 'Google Ads',
    demoData: false,
    dataSource: realInfo,
  );
  check(aiDigest.headline == 'AI rewritten headline',
      'LLM success rewrites headline (got: ${aiDigest.headline})');
  check(aiDigest.summarizerLabel == 'AI summary (mock-model)',
      'LLM success label is AI summary (model)');
  check(aiDigest.dataSource.mode == 'real' && aiDigest.issues.isNotEmpty,
      'LLM digest keeps dataSource + deterministic issues');
  mockFails = true;
  final fallbackDigest = await llm.summarize(
    reviews: realReviews,
    crashes: const [],
    appName: 'Google Ads',
    demoData: false,
    dataSource: realInfo,
  );
  check(fallbackDigest.summarizerLabel == 'Rule-based summary',
      'LLM failure falls back to rule-based label');
  check(fallbackDigest.headline == realDigest.headline,
      'LLM failure keeps rule-based headline');
  await mock.close(force: true);

  stdout.writeln('Store migration + fetched_at');
  final tmpDb = File(
      '${Directory.systemTemp.path}/digest-migration-test-${DateTime.now().millisecondsSinceEpoch}.db');
  final old = sqlite3.open(tmpDb.path);
  old.execute('''
    CREATE TABLE reviews (
      id TEXT PRIMARY KEY, rating INTEGER, title TEXT, body TEXT,
      author TEXT, platform TEXT, app_version TEXT, date TEXT, source TEXT
    );
  ''');
  old.dispose();
  final migrated = DigestStore(tmpDb.path);
  final fetchedAt = DateTime.utc(2026, 12, 20, 12);
  migrated.ingest(
      [mkReview('appstore-1', 1, 'charged', DateTime(2026, 12, 1))], const [],
      fetchedAt: fetchedAt);
  check(migrated.fetchedAtFor('appstore-1') == fetchedAt,
      'old DB migrated, fetched_at recorded');
  migrated.ingest(
      [mkReview('appstore-1', 1, 'charged', DateTime(2026, 12, 1))], const [],
      fetchedAt: fetchedAt);
  check(migrated.counts().reviews == 1, 'real re-ingest dedupes by PK');
  migrated.close();
  await tmpDb.delete();

  stdout.writeln('HTTP API end to end');
  final client = HttpClient();
  Future<(int, String, Map<String, String>)> call(
      int port, String method, String path,
      [String? body, Map<String, String>? headers]) async {
    final req =
        await client.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
    headers?.forEach(req.headers.set);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(body);
    }
    final resp = await req.close();
    final responseHeaders = <String, String>{};
    resp.headers.forEach((name, values) {
      responseHeaders[name] = values.join(',');
    });
    return (
      resp.statusCode,
      await resp.transform(utf8.decoder).join(),
      responseHeaders,
    );
  }

  final api = DigestServer(
    store: store,
    adapter: DemoSeedAdapter('data/seed.json'),
    summarizer: RuleBasedSummarizer(),
  );
  final server = await shelf_io.serve(api.handler, '127.0.0.1', 0);
  final port = server.port;

  var (status, body, headers) = await call(port, 'GET', '/health');
  final health = jsonDecode(body) as Map<String, dynamic>;
  check(status == 200 && health['status'] == 'ok', 'GET /health');
  check(
      health['mode'] == 'demo' &&
          health['sourceInfo']['mode'] == 'demo' &&
          health['sourceInfo']['crashData'] == 'demo',
      'GET /health carries mode + sourceInfo');

  (status, body, headers) = await call(port, 'OPTIONS', '/ingest');
  check(
      status == 200 &&
          (headers['access-control-allow-headers'] ?? '').contains('x-api-key'),
      'CORS allows x-api-key header');

  (status, body, headers) = await call(port, 'POST', '/ingest');
  check(status == 200 && (jsonDecode(body)['ingested']['reviews'] as int) >= 50,
      'POST /ingest seeds demo data');

  (status, body, headers) = await call(port, 'GET', '/reviews?limit=5');
  check(status == 200 && (jsonDecode(body)['reviews'] as List).length == 5,
      'GET /reviews?limit=5');

  (status, body, headers) = await call(port, 'POST', '/digest/generate');
  final generated = jsonDecode(body) as Map<String, dynamic>;
  check(
      status == 200 && generated['demoData'] == true, 'POST /digest/generate');
  check((generated['issues'] as List).isNotEmpty, 'generated issues present');
  check(
      generated['stats']['totalCrashEvents'] == 683, 'generated stats correct');
  check(
      generated['dataSource']['mode'] == 'demo' &&
          generated['summarizerLabel'] == 'Rule-based summary' &&
          (generated['trendPoints'] as List).isNotEmpty &&
          (generated['volumeBars'] as List).isNotEmpty,
      'generated digest carries v1.1 fields');

  (status, body, headers) = await call(port, 'GET', '/digest/latest');
  check(status == 200 && jsonDecode(body)['id'] == generated['id'],
      'GET /digest/latest matches generated');

  (status, body, headers) = await call(port, 'GET', '/report');
  check(status == 200 && body.contains('Daily App Digest'), 'GET /report HTML');

  final payload = jsonEncode({
    'reviews': [
      {
        'id': 'ext-1',
        'rating': 1,
        'title': 'Crash on login',
        'body': 'Crashes on login every time',
        'author': 'Test',
        'platform': 'android',
        'appVersion': '9.9.9',
        'date': '2026-12-20',
        'source': 'test',
      }
    ],
    'crashes': <dynamic>[],
  });
  (status, body, headers) = await call(port, 'POST', '/ingest', payload);
  check(status == 200 && jsonDecode(body)['ingested']['reviews'] == 1,
      'POST /ingest accepts direct payload');

  await server.close(force: true);
  store.close();

  stdout.writeln('API key auth + history + source filter');
  final keyStore = DigestStore.memory();
  final keyApi = DigestServer(
    store: keyStore,
    adapter: DemoSeedAdapter('data/seed.json'),
    summarizer: RuleBasedSummarizer(),
    apiKey: 'secret-key',
  );
  final keyServer = await shelf_io.serve(keyApi.handler, '127.0.0.1', 0);
  final kport = keyServer.port;
  const auth = {'x-api-key': 'secret-key'};

  (status, body, headers) = await call(kport, 'POST', '/ingest');
  check(status == 401 && jsonDecode(body)['error'] == 'unauthorized',
      'POST /ingest without key -> 401');
  (status, body, headers) = await call(
      kport, 'POST', '/digest/generate', null, {'x-api-key': 'wrong'});
  check(status == 401, 'POST /digest/generate with wrong key -> 401');
  (status, body, headers) = await call(kport, 'POST', '/ingest', null, auth);
  check(status == 200, 'POST /ingest with key -> 200');
  (status, body, headers) = await call(kport, 'GET', '/health');
  check(status == 200, 'GET /health stays open with key configured');

  (status, body, headers) =
      await call(kport, 'POST', '/digest/generate', null, auth);
  final gen1 = jsonDecode(body) as Map<String, dynamic>;
  check(status == 200, 'POST /digest/generate with key -> 200');
  (status, body, headers) =
      await call(kport, 'POST', '/digest/generate', null, auth);
  final gen2 = jsonDecode(body) as Map<String, dynamic>;
  check(gen1['id'] != gen2['id'], 'two generates produce distinct ids');

  (status, body, headers) = await call(kport, 'GET', '/digest/history');
  final history = jsonDecode(body) as Map<String, dynamic>;
  check(status == 200 && (history['count'] as int) >= 2,
      'GET /digest/history returns >=2 after two generates (${history['count']})');
  check((history['digests'] as List).first['id'] == gen2['id'],
      'history newest first');
  (status, body, headers) = await call(kport, 'GET', '/digest/history?limit=1');
  check((jsonDecode(body)['count'] as int) == 1, 'history limit respected');
  await keyServer.close(force: true);
  keyStore.close();

  // A DB polluted with other-mode rows must not leak into the digest:
  // only demo-seed rows count, and the adapter auto-loads them.
  final mixedStore = DigestStore.memory();
  mixedStore.ingest(
      [mkReview('appstore-x', 1, 'charged a fortune', DateTime(2026, 12, 19))],
      const []);
  final mixedApi = DigestServer(
    store: mixedStore,
    adapter: DemoSeedAdapter('data/seed.json'),
    summarizer: RuleBasedSummarizer(),
  );
  final mixedServer = await shelf_io.serve(mixedApi.handler, '127.0.0.1', 0);
  (status, body, headers) =
      await call(mixedServer.port, 'POST', '/digest/generate');
  final mixed = jsonDecode(body) as Map<String, dynamic>;
  check(
      status == 200 &&
          mixed['stats']['totalReviews'] == data.reviews.length &&
          mixed['demoData'] == true,
      'digest filters to current source rows (${mixed['stats']['totalReviews']})');
  await mixedServer.close(force: true);
  mixedStore.close();

  client.close();
  stdout.writeln('\n$_passed passed, $_failed failed');
  if (_failed > 0) exit(1);
}
