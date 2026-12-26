/// Domain models mirroring the backend digest JSON (contract v1.1).
///
/// Every v1.1 field parses defensively: an older payload (e.g. the
/// bundled sample before it gained the new fields) still loads, with
/// defaults derived from the legacy `demoData` flag.
library;

// --- Defensive JSON helpers -------------------------------------------------
// The backend is trusted, but a missing/mistyped optional field should
// degrade to a sensible default instead of crashing the whole digest.

String _asString(Object? v, [String fallback = '']) {
  if (v is String) return v.isEmpty ? fallback : v;
  return v == null ? fallback : '$v';
}

String? _asNullableString(Object? v) => v is String && v.isNotEmpty ? v : null;

int _asInt(Object? v, [int fallback = 0]) =>
    v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;

double _asDouble(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? fallback;

List<String> _asStringList(Object? v) =>
    v is List ? v.map((e) => '$e').toList() : const [];

List<Map<String, dynamic>> _asMapList(Object? v) => v is List
    ? v
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList(growable: false)
    : const [];

Map<String, dynamic> _asMap(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};

/// Where the digest's data came from. Demo data is always labelled as
/// such; real mode carries the store/app it was fetched from.
class DataSourceInfo {
  const DataSourceInfo({
    required this.mode,
    required this.label,
    required this.appName,
    this.store,
    this.appId,
    this.country,
    this.fetchedAt,
    required this.crashData,
  });

  /// 'demo' | 'real'
  final String mode;
  final String label;
  final String appName;
  final String? store;
  final String? appId;
  final String? country;

  /// ISO-8601 timestamp of when real reviews were fetched, if known.
  final String? fetchedAt;

  /// 'demo' (invented crash events) | 'none' (crash data is not public).
  final String crashData;

  bool get isDemo => mode != 'real';
  bool get isReal => mode == 'real';
  bool get hasCrashData => crashData == 'demo';

  /// Date part of [fetchedAt] for display, or null.
  String? get fetchedDate {
    final raw = fetchedAt;
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw.split('T').first;
    final m = parsed.month.toString().padLeft(2, '0');
    final d = parsed.day.toString().padLeft(2, '0');
    return '${parsed.year}-$m-$d';
  }

  factory DataSourceInfo.fromJson(
    Map<String, dynamic> j, {
    required bool demoData,
    required String appName,
  }) {
    final mode = _asString(j['mode'], demoData ? 'demo' : 'real');
    final isReal = mode == 'real';
    return DataSourceInfo(
      mode: isReal ? 'real' : 'demo',
      label: _asString(
        j['label'],
        isReal ? 'Real public reviews' : 'Demo data',
      ),
      appName: _asString(j['appName'], appName),
      store: _asNullableString(j['store']),
      appId: _asNullableString(j['appId']),
      country: _asNullableString(j['country']),
      fetchedAt: _asNullableString(j['fetchedAt']),
      crashData: _asString(j['crashData'], isReal ? 'none' : 'demo'),
    );
  }
}

/// One day's average rating, for the trend sparkline.
class TrendPoint {
  const TrendPoint({
    required this.date,
    required this.avgRating,
    required this.count,
  });

  final String date; // yyyy-MM-dd
  final double avgRating;
  final int count;

  factory TrendPoint.fromJson(Map<String, dynamic> j) => TrendPoint(
        date: _asString(j['date']),
        avgRating: _asDouble(j['avgRating']),
        count: _asInt(j['count']),
      );
}

/// One day's review / crash-event volume, for the volume bars.
class VolumeBar {
  const VolumeBar({
    required this.date,
    required this.reviews,
    required this.crashEvents,
  });

  final String date; // yyyy-MM-dd
  final int reviews;
  final int crashEvents;

  factory VolumeBar.fromJson(Map<String, dynamic> j) => VolumeBar(
        date: _asString(j['date']),
        reviews: _asInt(j['reviews']),
        crashEvents: _asInt(j['crashEvents']),
      );
}

/// A single store review attached to an issue group.
class IssueReview {
  const IssueReview({
    required this.id,
    required this.rating,
    required this.title,
    required this.body,
    required this.author,
    required this.date,
    required this.platform,
    required this.appVersion,
  });

  final String id;
  final int rating; // 1..5 (0 = unknown)
  final String title;
  final String body;
  final String author;
  final String date;
  final String platform;
  final String appVersion;

  factory IssueReview.fromJson(Map<String, dynamic> j) => IssueReview(
        id: _asString(j['id']),
        rating: _asInt(j['rating']).clamp(0, 5),
        title: _asString(j['title']),
        body: _asString(j['body']),
        author: _asString(j['author'], 'Anonymous'),
        date: _asString(j['date']),
        platform: _asString(j['platform']),
        appVersion: _asString(j['appVersion']),
      );
}

class IssueGroup {
  const IssueGroup({
    required this.key,
    required this.title,
    required this.severity,
    required this.reviewCount,
    required this.crashEvents,
    required this.exampleQuote,
    required this.suggestedAction,
    required this.platforms,
    required this.firstSeenVersion,
    this.reviews = const [],
  });

  final String key;
  final String title;
  final String severity; // critical | high | medium | low
  final int reviewCount;
  final int crashEvents;
  final String exampleQuote;
  final String suggestedAction;
  final List<String> platforms;
  final String firstSeenVersion;

  /// The reviews behind this issue (backend caps at 20; we cap again
  /// defensively so a bad payload can't blow up the detail screen).
  final List<IssueReview> reviews;

  /// Distinct app versions seen in [reviews], sorted, blanks removed.
  List<String> get reviewVersions {
    final versions = reviews
        .map((r) => r.appVersion)
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return versions;
  }

  factory IssueGroup.fromJson(Map<String, dynamic> j) => IssueGroup(
        key: _asString(j['key']),
        title: _asString(j['title']),
        severity: _asString(j['severity'], 'low').toLowerCase(),
        reviewCount: _asInt(j['reviewCount']),
        crashEvents: _asInt(j['crashEvents']),
        exampleQuote: _asString(j['exampleQuote']),
        suggestedAction: _asString(j['suggestedAction']),
        platforms: _asStringList(j['platforms']),
        firstSeenVersion: _asString(j['firstSeenVersion']),
        reviews: _asMapList(j['reviews'])
            .take(20)
            .map(IssueReview.fromJson)
            .toList(growable: false),
      );
}

class Digest {
  const Digest({
    required this.reportDate,
    required this.appName,
    required this.demoData,
    required this.headline,
    required this.summary,
    required this.newReviews,
    required this.newCrashEvents,
    required this.averageRating,
    required this.ratingTrend,
    required this.issues,
    required this.fixOrder,
    required this.urgentFlags,
    required this.fromBundledSample,
    this.dataSource = const DataSourceInfo(
      mode: 'demo',
      label: 'Demo data',
      appName: '',
      crashData: 'demo',
    ),
    this.summarizerLabel = 'Rule-based summary',
    this.totalReviews = 0,
    this.ratingDistribution = const {1: 0, 2: 0, 3: 0, 4: 0, 5: 0},
    this.trendPoints = const [],
    this.volumeBars = const [],
  });

  final String reportDate;
  final String appName;
  final bool demoData;
  final String headline;
  final String summary;
  final int newReviews;
  final int newCrashEvents;
  final double averageRating;
  final String ratingTrend;
  final List<IssueGroup> issues;
  final List<String> fixOrder;
  final List<String> urgentFlags;

  /// True when the backend was unreachable and the bundled sample digest
  /// (generated from the same demo seed) is shown instead. Labelled in UI.
  final bool fromBundledSample;

  // --- v1.1 contract fields ---
  final DataSourceInfo dataSource;

  /// 'Rule-based summary' or 'AI summary ({model})' — shown next to the
  /// summary so nobody mistakes rule-based text for AI output (or vice
  /// versa).
  final String summarizerLabel;
  final int totalReviews;

  /// Review counts per star rating, keys 1..5 always present.
  final Map<int, int> ratingDistribution;

  /// Chronological daily average ratings (may be empty on old payloads).
  final List<TrendPoint> trendPoints;

  /// Chronological daily review/crash volume (may be empty).
  final List<VolumeBar> volumeBars;

  bool get isRealData => dataSource.isReal;

  factory Digest.fromJson(Map<String, dynamic> j,
      {bool fromBundledSample = false}) {
    final stats = _asMap(j['stats']);
    final appName = _asString(j['appName']);
    final dataSourceJson = _asMap(j['dataSource']);
    // Legacy flag wins when present; otherwise infer from dataSource.mode.
    final demoData = j['demoData'] is bool
        ? j['demoData'] as bool
        : _asString(dataSourceJson['mode'], 'demo') != 'real';
    final distributionJson = _asMap(stats['ratingDistribution']);
    final newReviews = _asInt(stats['newReviews']);
    return Digest(
      reportDate: _asString(j['reportDate']),
      appName: appName,
      demoData: demoData,
      headline: _asString(j['headline']),
      summary: _asString(j['summary']),
      newReviews: newReviews,
      newCrashEvents: _asInt(stats['newCrashEvents']),
      averageRating: _asDouble(stats['averageRating']),
      ratingTrend: _asString(stats['ratingTrend']),
      issues: _asMapList(j['issues'])
          .map(IssueGroup.fromJson)
          .toList(growable: false),
      fixOrder: _asStringList(j['fixOrder']),
      urgentFlags: _asStringList(j['urgentFlags']),
      fromBundledSample: fromBundledSample,
      dataSource: DataSourceInfo.fromJson(
        dataSourceJson,
        demoData: demoData,
        appName: appName,
      ),
      summarizerLabel: _asString(j['summarizerLabel'], 'Rule-based summary'),
      totalReviews: _asInt(stats['totalReviews'], newReviews),
      ratingDistribution: {
        for (var star = 1; star <= 5; star++)
          star: _asInt(distributionJson['$star']),
      },
      trendPoints: _asMapList(j['trendPoints'])
          .map(TrendPoint.fromJson)
          .toList(growable: false),
      volumeBars: _asMapList(j['volumeBars'])
          .map(VolumeBar.fromJson)
          .toList(growable: false),
    );
  }
}
