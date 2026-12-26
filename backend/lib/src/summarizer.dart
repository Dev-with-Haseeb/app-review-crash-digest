import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'models.dart';

/// Turns raw reviews + crashes into a structured [Digest].
/// Provider-agnostic: the default is rule-based (no key, $0);
/// a real LLM provider plugs in behind the same interface via env vars.
abstract interface class Summarizer {
  String get name;
  Future<Digest> summarize({
    required List<Review> reviews,
    required List<CrashReport> crashes,
    required String appName,
    required bool demoData,
    required DataSourceInfo dataSource,
  });
}

/// One issue cluster definition: keywords that pull reviews/crashes in,
/// plus the plain-English title/action a founder reads.
class _Cluster {
  const _Cluster(this.key, this.title, this.action, this.keywords,
      {this.criticality = 1.0,
      this.crashHints = const [],
      this.positiveOnly = false,
      this.allowHighRatings = false});
  final String key;
  final String title;
  final String action;
  final List<String> keywords;
  final double criticality; // data loss / payments / lockout weigh more
  final List<String> crashHints; // substrings matched against crash titles

  /// Matches every rating >= 4 review (praise bucket; keywords ignored).
  final bool positiveOnly;

  /// Also match rating >= 4 reviews (default: complaints only, <= 3).
  final bool allowHighRatings;
}

/// Demo-mode clusters, tuned to the fictional PulseFit seed dataset.
const _demoClusters = <_Cluster>[
  _Cluster(
    'login-crash',
    'Login crashes after the 4.2 update',
    'Hotfix AuthRepository.signIn null check; add a login smoke test to the release checklist.',
    [
      'crash on login',
      'crashes on login',
      'login screen',
      'locked out',
      'sign back in',
      'account not found',
      'face id login',
      'logs me out',
      'crash after update',
      'black screen'
    ],
    criticality: 1.6,
    crashHints: ['AuthRepository'],
  ),
  _Cluster(
    'data-loss-sync',
    'Sync losing or duplicating user data',
    'Audit SyncEngine.merge conflict handling; never overwrite local history on a failed merge. Add a pre-sync backup snapshot.',
    [
      'history gone',
      'data loss',
      'vanished',
      'empty account',
      'reset to zero',
      'duplicate',
      'sync overwrote',
      'sync is unreliable',
      'never appear',
      'lost everything',
      'data gone'
    ],
    criticality: 1.8,
    crashHints: ['SyncEngine'],
  ),
  _Cluster(
    'payments',
    'Premium subscription not recognised',
    'Fix restore-purchases flow and entitlement check; show a clear "restore" state instead of spinning.',
    [
      'paywall',
      'subscription',
      'restore purchase',
      'premium',
      'money taken',
      'free tier'
    ],
    criticality: 1.7,
    crashHints: ['PaywallController', 'BillingService'],
  ),
  _Cluster(
    'notifications',
    'Workout reminders not arriving (or arriving wrong)',
    'Check Android 15 notification permission + exact-alarm handling; verify reminder timezone conversion.',
    ['notification', 'reminder'],
    criticality: 1.1,
    crashHints: ['NotificationService', 'ReminderScheduler'],
  ),
  _Cluster(
    'battery',
    'Excessive battery drain',
    'Profile background work: likely GPS or sync polling. Add battery regression check on a mid-range Android device.',
    ['battery', 'drain'],
    criticality: 1.2,
  ),
  _Cluster(
    'workout-crash',
    'Crashes during workout recording',
    'Guard SessionRecorder pause/resume; persist in-progress workout so a crash never loses the session.',
    [
      'mid-run',
      'during workout',
      'recording run',
      'lost the session',
      'crashes during'
    ],
    criticality: 1.5,
    crashHints: ['SessionRecorder', 'GpsTracker'],
  ),
  _Cluster(
    'performance',
    'Slow startup and laggy lists/charts',
    'Profile cold start and history list rendering; lazy-load chart data.',
    [
      'slow to open',
      'laggy',
      'stutter',
      'take ages',
      'splash screen',
      'freeze',
      'search takes'
    ],
    crashHints: ['ChartPainter', 'HistoryList'],
  ),
  _Cluster(
    'watch-health-sync',
    'Watch / health-platform sync gaps',
    'Make watch sync idempotent and surface sync status in-app instead of failing silently.',
    ['watch', 'apple health', 'health app'],
    crashHints: ['WatchSync', 'HealthImport'],
  ),
  _Cluster(
    'ui-polish',
    'UI polish: dark mode, widget, language',
    'Batch small fixes: widget refresh, theme contrast outdoors, locale fallback.',
    [
      'dark mode',
      'widget',
      'german',
      'untranslated',
      'searching exercises',
      'search broken'
    ],
    crashHints: ['WidgetUpdater'],
  ),
  _Cluster(
    'feature-requests',
    'Feature requests from happy users',
    'Interval timers and PDF export are the two asks from paying users — good premium candidates.',
    ['feature request', 'please add', 'wish it had', 'would help'],
    criticality: 0.6,
    allowHighRatings: true,
  ),
];

/// Real-mode clusters: generic themes that work for any app's public
/// store reviews, with keywords tuned to how real reviewers write.
const _realClusters = <_Cluster>[
  _Cluster(
    'login-account',
    'Login and account access problems',
    'Reproduce the sign-in flow end to end (password reset, verification codes, session expiry) and fix the step users get stuck on; add a login smoke test to the release checklist.',
    [
      'login',
      'log in',
      'sign in',
      'sign-in',
      'sign up',
      'password',
      'locked out',
      "can't access",
      'cannot access',
      'account access',
      'verification code',
      'two-factor',
      '2fa',
      'authentication',
      'register',
      'account not found',
      'logs me out',
      'logged out'
    ],
    criticality: 1.6,
  ),
  _Cluster(
    'crashes-errors',
    'Crashes, errors and broken flows',
    'Reproduce the reported errors on the current release, check crash reporting for matching stack traces, and ship a hotfix for the most common one first.',
    [
      'crash',
      'error',
      'broken',
      'bug',
      'glitch',
      'not working',
      "doesn't work",
      'does not work',
      "won't open",
      'wont open',
      'blank screen',
      'black screen',
      'fails',
      'failure',
      'keeps closing',
      'closes immediately',
      'unusable',
      'stopped working'
    ],
    criticality: 1.5,
  ),
  _Cluster(
    'billing-charges',
    'Billing, charges and refunds',
    'Audit what users are actually charged vs what the app shows before they confirm; make charges, budgets and the refund path explicit in-app and reply to refund requests fast.',
    [
      'charge',
      'charged',
      'billed',
      'billing',
      'refund',
      'expensive',
      'overcharged',
      'invoice',
      'payment',
      'budget',
      'money',
      'cost',
      'price',
      'pricing',
      'subscription',
      'leads',
      'scam',
      'rip off',
      'ripoff',
      'paying'
    ],
    criticality: 1.7,
  ),
  _Cluster(
    'data-loss-sync',
    'Data loss and sync problems',
    'Audit sync/merge conflict handling; never overwrite local data on a failed merge. Add a pre-sync backup snapshot and surface sync status in-app.',
    [
      'data loss',
      'lost everything',
      'lost my',
      'disappeared',
      'vanished',
      'sync',
      'deleted',
      'data gone',
      'history gone',
      'reset to zero',
      'missing data',
      'gone'
    ],
    criticality: 1.8,
  ),
  _Cluster(
    'notifications',
    'Notification problems',
    'Check notification permission handling and scheduling/timezone conversion; verify alerts arrive once, on time, and stop when they should.',
    ['notification', 'alert', 'reminder', 'push'],
    criticality: 1.1,
  ),
  _Cluster(
    'performance',
    'Slow performance and loading',
    'Profile cold start and the slowest screens on a mid-range device; lazy-load heavy data and show progress instead of a frozen screen.',
    [
      'slow',
      'loading',
      'loads',
      'load time',
      'lag',
      'freeze',
      'frozen',
      'unresponsive',
      'takes forever',
      'performance',
      'stuck'
    ],
    criticality: 1.2,
  ),
  _Cluster(
    'usability',
    'Hard to use: confusing or complicated',
    'Watch where new users get stuck: simplify the first-run flow, rename jargon labels, and move the most-used actions to the first screen.',
    [
      'difficult',
      'complicated',
      'confusing',
      'confused',
      'hard to use',
      'not user friendly',
      'user-friendly',
      'interface',
      'navigation',
      'cluttered',
      'overwhelming',
      'learning curve',
      'setup',
      'set up',
      "can't find",
      'cannot find',
      'hard to find'
    ],
    criticality: 1.0,
  ),
  _Cluster(
    'support',
    'Support and help complaints',
    'Reply to every open support thread, publish a help page for the top questions, and put a visible contact path inside the app.',
    [
      'support',
      'customer service',
      'no response',
      'no reply',
      'contact',
      'representative',
      'help desk',
      'helpdesk',
      'unhelpful',
      'ignored',
      'need help',
      'help me',
      'no help'
    ],
    criticality: 1.1,
  ),
  _Cluster(
    'missing-features',
    'Missing features users ask for',
    'Rank the asks by how many paying users mention them; ship the smallest high-demand one and reply to reviewers when it lands.',
    [
      'missing',
      'wish',
      'please add',
      'feature',
      'would be nice',
      'no option',
      'lacks',
      'lack of',
      'needs a',
      'add support for'
    ],
    criticality: 0.7,
    allowHighRatings: true,
  ),
  _Cluster(
    'positive-praise',
    'Positive praise from happy users',
    'Keep doing what these users praise; ask happy users for a store review and (with permission) reuse their words in marketing.',
    [],
    criticality: 0.2,
    positiveOnly: true,
  ),
];

bool _matches(String text, List<String> keywords) =>
    keywords.any(text.contains);

/// Process-wide counter so digest ids stay unique even when two digests
/// are generated inside the same millisecond.
int _digestCounter = 0;

/// Monday (local date) of the week containing [d], at midnight.
DateTime _weekStart(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

DateTime _dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

/// Deterministic, dependency-free summarizer. This is the default:
/// it runs anywhere with no API key and produces the same structured
/// output shape a real LLM provider returns.
class RuleBasedSummarizer implements Summarizer {
  @override
  String get name => 'rule-based (no API key)';

  static const label = 'Rule-based summary';

  @override
  Future<Digest> summarize({
    required List<Review> reviews,
    required List<CrashReport> crashes,
    required String appName,
    required bool demoData,
    required DataSourceInfo dataSource,
  }) async {
    final sorted = [...reviews]..sort((a, b) => b.date.compareTo(a.date));
    final reportDate = sorted.isEmpty ? DateTime.now() : sorted.first.date;
    final dayAgo = reportDate.subtract(const Duration(days: 1));
    final weekAgo = reportDate.subtract(const Duration(days: 7));

    final newReviews = reviews.where((r) => !r.date.isBefore(dayAgo)).length;
    final totalCrashEvents = crashes.fold<int>(0, (s, c) => s + c.eventCount);
    final newCrashEvents = crashes
        .where((c) => !c.date.isBefore(dayAgo))
        .fold<int>(0, (s, c) => s + c.eventCount);

    double avg(Iterable<Review> rs) =>
        rs.isEmpty ? 0 : rs.fold<int>(0, (s, r) => s + r.rating) / rs.length;
    final recent = reviews.where((r) => !r.date.isBefore(weekAgo));
    final prior = reviews.where((r) => r.date.isBefore(weekAgo));
    final avgAll = avg(reviews);
    final trend = prior.isEmpty
        ? '${avgAll.toStringAsFixed(1)} average across ${reviews.length} reviews'
        : '${avg(recent).toStringAsFixed(1)} avg this week vs '
            '${avg(prior).toStringAsFixed(1)} before — '
            '${avg(recent) < avg(prior) ? (demoData ? 'dropping since the latest release' : 'down vs the earlier period') : 'stable or improving'}';

    // Severity thresholds: demo scores include crash-event weight, real
    // mode has no crash data, so its bar is lower — roughly: 8+ one-star
    // reviews on one theme = critical, 4-5 = high (before criticality).
    String severityFor(double score) => demoData
        ? (score >= 55
            ? 'critical'
            : score >= 32
                ? 'high'
                : score >= 16
                    ? 'medium'
                    : 'low')
        : (score >= 45
            ? 'critical'
            : score >= 24
                ? 'high'
                : score >= 10
                    ? 'medium'
                    : 'low');

    IssueGroup buildGroup({
      required String key,
      required String title,
      required String action,
      required List<Review> matched,
      required List<CrashReport> matchedCrashes,
      required double criticality,
    }) {
      final crashEvents =
          matchedCrashes.fold<int>(0, (s, c) => s + c.eventCount);
      final lowStarWeight =
          matched.fold<double>(0, (s, r) => s + (4 - r.rating).clamp(0, 3));
      final recentBoost =
          matched.where((r) => !r.date.isBefore(weekAgo)).length * 0.5;
      final score =
          (lowStarWeight * 2 + sqrt(crashEvents) * 1.5 + recentBoost) *
              criticality;
      final byNewest = [...matched]..sort((a, b) => b.date.compareTo(a.date));
      final example = byNewest.firstOrNull;
      final platforms = <String>{
        ...matched.map((r) => r.platform),
        ...matchedCrashes.map((c) => c.platform),
      }.toList()
        ..sort();
      final versions = <String>{
        ...matched.map((r) => r.appVersion),
        ...matchedCrashes.map((c) => c.appVersion),
      }.where((v) => v.isNotEmpty).toList()
        ..sort();
      return IssueGroup(
        key: key,
        title: title,
        severity: severityFor(score),
        score: score,
        reviewCount: matched.length,
        crashEvents: crashEvents,
        exampleQuote: example == null
            ? ''
            : '"${example.body}" — ${example.author}, ${example.rating}/5',
        suggestedAction: action,
        platforms: platforms,
        firstSeenVersion: versions.isEmpty ? '' : versions.first,
        reviews: byNewest.take(20).toList(),
      );
    }

    final clusters = demoData ? _demoClusters : _realClusters;
    final issues = <IssueGroup>[];
    final matchedIds = <String>{};
    for (final cluster in clusters) {
      final matched = reviews.where((r) {
        if (cluster.positiveOnly) return r.rating >= 4;
        if (r.rating >= 4 && !cluster.allowHighRatings) return false;
        return _matches('${r.title} ${r.body}'.toLowerCase(), cluster.keywords);
      }).toList();
      final matchedCrashes = crashes
          .where((c) => cluster.crashHints.any(c.title.contains))
          .toList();
      final crashEvents =
          matchedCrashes.fold<int>(0, (s, c) => s + c.eventCount);
      if (matched.isEmpty && crashEvents == 0) continue;
      matchedIds.addAll(matched.map((r) => r.id));
      issues.add(buildGroup(
        key: cluster.key,
        title: cluster.title,
        action: cluster.action,
        matched: matched,
        matchedCrashes: matchedCrashes,
        criticality: cluster.criticality,
      ));
    }

    if (!demoData) {
      // Nothing vanishes: low-star reviews no theme claimed still surface.
      final other = reviews
          .where((r) => r.rating <= 2 && !matchedIds.contains(r.id))
          .toList();
      if (other.isNotEmpty) {
        issues.add(buildGroup(
          key: 'other-complaints',
          title: 'Other complaints (no clear theme)',
          action: 'Read these individually — they do not share an obvious '
              'theme yet, but each one is a user who bothered to write.',
          matched: other,
          matchedCrashes: const [],
          criticality: 1.0,
        ));
      }
    }
    issues.sort((a, b) => b.score.compareTo(a.score));

    final ratingDistribution = <int, int>{
      for (var star = 1; star <= 5; star++)
        star: reviews.where((r) => r.rating == star).length,
    };

    // Weekly trend buckets over the whole dataset, chronological,
    // only weeks that actually have reviews.
    final byWeek = <DateTime, List<Review>>{};
    for (final r in reviews) {
      byWeek.putIfAbsent(_weekStart(r.date), () => []).add(r);
    }
    final weekKeys = byWeek.keys.toList()..sort();
    final trendPoints = [
      for (final w in weekKeys)
        TrendPoint(
            date: w, avgRating: avg(byWeek[w]!), count: byWeek[w]!.length),
    ];

    // Volume bars: daily buckets (last 14 days that have data) for
    // compact datasets; weekly buckets (last 14 weeks with data) when
    // the dataset spans > 60 days or is sparse (< 8 distinct days over
    // more than a fortnight) — real store reviews trickle in over months.
    final volumeBars = <VolumeBar>[];
    if (reviews.isNotEmpty || crashes.isNotEmpty) {
      final allDates = [
        ...reviews.map((r) => r.date),
        ...crashes.map((c) => c.date),
      ]..sort();
      final spanDays = allDates.last.difference(allDates.first).inDays;
      final distinctDays = reviews.map((r) => _dayStart(r.date)).toSet().length;
      final weekly = spanDays > 60 || (spanDays > 14 && distinctDays < 8);
      DateTime bucketOf(DateTime d) => weekly ? _weekStart(d) : _dayStart(d);
      final reviewCounts = <DateTime, int>{};
      final crashCounts = <DateTime, int>{};
      for (final r in reviews) {
        reviewCounts.update(bucketOf(r.date), (n) => n + 1, ifAbsent: () => 1);
      }
      for (final c in crashes) {
        crashCounts.update(bucketOf(c.date), (n) => n + c.eventCount,
            ifAbsent: () => c.eventCount);
      }
      final buckets = {...reviewCounts.keys, ...crashCounts.keys}.toList()
        ..sort();
      for (final b in buckets.skip(max(0, buckets.length - 14))) {
        volumeBars.add(VolumeBar(
          date: b,
          reviews: reviewCounts[b] ?? 0,
          crashEvents: crashCounts[b] ?? 0,
        ));
      }
    }

    final top = issues.isEmpty ? null : issues.first;
    final urgent = <String>[
      for (final i in issues.where((i) => i.severity == 'critical'))
        '${i.title} — ${i.reviewCount} reviews'
            '${i.crashEvents > 0 ? ', ${i.crashEvents} crash events' : ''}. '
            'Fix before the next release.',
    ];

    final headline = top == null
        ? 'Quiet day: no dominant issue in ${reviews.length} reviews.'
        : '${top.title} is the #1 issue — ${top.reviewCount} reviews'
            '${top.crashEvents > 0 ? ' and ${top.crashEvents} crash events' : ''} point at it.';

    final String summary;
    if (demoData) {
      summary = 'Analysed ${reviews.length} reviews and '
          '$totalCrashEvents crash events for $appName. '
          '$newReviews reviews and $newCrashEvents crash events landed in the '
          'last day of the dataset. Average rating '
          '${avgAll.toStringAsFixed(1)}/5 ($trend). '
          '${issues.length} issue groups found; '
          '${urgent.length} flagged urgent.';
    } else {
      final store = dataSource.store ?? 'the app store';
      final country = dataSource.country?.toUpperCase();
      final fetched = dataSource.fetchedAt == null
          ? ''
          : ', fetched '
              '${dataSource.fetchedAt!.toIso8601String().substring(0, 10)}';
      summary = 'Analysed ${reviews.length} real public reviews for '
          '$appName from $store${country == null ? '' : ' ($country)'}'
          '$fetched. Average rating ${avgAll.toStringAsFixed(1)}/5 '
          '($trend). ${issues.length} issue groups found; '
          '${urgent.length} flagged urgent. '
          'Crash data is not public — connect Crashlytics/Play Console '
          'in a client version.';
    }

    final now = DateTime.now().toUtc();
    return Digest(
      id: 'digest-${reportDate.toIso8601String().substring(0, 10)}'
          '-${now.millisecondsSinceEpoch}-${_digestCounter++}',
      generatedAt: now,
      reportDate: reportDate,
      appName: appName,
      demoData: demoData,
      dataSource: dataSource,
      headline: headline,
      summary: summary,
      totalReviews: reviews.length,
      newReviews: newReviews,
      totalCrashEvents: totalCrashEvents,
      newCrashEvents: newCrashEvents,
      averageRating: avgAll,
      ratingTrend: trend,
      issues: issues,
      fixOrder: issues.take(5).map((i) => i.title).toList(),
      urgentFlags: urgent,
      summarizer: name,
      summarizerLabel: label,
      ratingDistribution: ratingDistribution,
      trendPoints: trendPoints,
      volumeBars: volumeBars,
    );
  }
}

/// Real-provider path: any OpenAI-compatible chat API. Enabled only when
/// AI_API_KEY is set in the environment; never required for the demo.
/// Falls back to the rule-based digest shape so downstream code is identical.
class OpenAiCompatibleSummarizer implements Summarizer {
  OpenAiCompatibleSummarizer({
    required this.apiKey,
    this.baseUrl = 'https://api.openai.com/v1',
    this.model = 'gpt-4o-mini',
  });

  final String apiKey;
  final String baseUrl;
  final String model;
  final _fallback = RuleBasedSummarizer();

  @override
  String get name => 'llm:$model (env-configured)';

  String get label => 'AI summary ($model)';

  @override
  Future<Digest> summarize({
    required List<Review> reviews,
    required List<CrashReport> crashes,
    required String appName,
    required bool demoData,
    required DataSourceInfo dataSource,
  }) async {
    // Structured counts/severity stay deterministic; the LLM rewrites the
    // headline + summary in founder language. That split keeps numbers
    // trustworthy while prose improves — and keeps the demo honest.
    final base = await _fallback.summarize(
        reviews: reviews,
        crashes: crashes,
        appName: appName,
        demoData: demoData,
        dataSource: dataSource);
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/chat/completions'));
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $apiKey')
        ..set(HttpHeaders.contentTypeHeader, 'application/json');
      // Bytes, not req.write(String): write() defaults to latin1 and
      // throws on non-latin1 text (e.g. the em dash in ratingTrend).
      req.add(utf8.encode(jsonEncode({
        'model': model,
        'messages': [
          {
            'role': 'system',
            'content': 'You write a 2-sentence daily digest headline+summary '
                'for an app founder. Plain language, no hype. Return JSON '
                '{"headline": "...", "summary": "..."} only.',
          },
          {
            'role': 'user',
            'content': jsonEncode({
              'appName': appName,
              'stats': base.toJson()['stats'],
              'topIssues': base.issues
                  .take(5)
                  .map((i) => {
                        'title': i.title,
                        'severity': i.severity,
                        'reviews': i.reviewCount,
                        'crashEvents': i.crashEvents,
                      })
                  .toList(),
            }),
          },
        ],
        'response_format': {'type': 'json_object'},
      })));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) return base;
      final content =
          (jsonDecode(body)['choices'][0]['message']['content'] as String);
      final parsed = jsonDecode(content) as Map<String, dynamic>;
      return base.copyWith(
        headline: parsed['headline'] as String? ?? base.headline,
        summary: parsed['summary'] as String? ?? base.summary,
        summarizer: name,
        summarizerLabel: label,
      );
    } catch (e) {
      stderr.writeln('LLM summarizer failed, using rule-based fallback: $e');
      return base; // never let a provider outage break the daily report
    } finally {
      client.close(force: true);
    }
  }
}

/// Picks the summarizer from the environment. No key = rule-based mode.
Summarizer summarizerFromEnv(Map<String, String> env) {
  final key = env['AI_API_KEY'];
  if (key == null || key.isEmpty) return RuleBasedSummarizer();
  return OpenAiCompatibleSummarizer(
    apiKey: key,
    baseUrl: env['AI_BASE_URL'] ?? 'https://api.openai.com/v1',
    model: env['AI_MODEL'] ?? 'gpt-4o-mini',
  );
}
