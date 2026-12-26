/// Core data models shared by ingest, storage, digest and report layers.
library;

class Review {
  const Review({
    required this.id,
    required this.rating,
    required this.title,
    required this.body,
    required this.author,
    required this.platform,
    required this.appVersion,
    required this.date,
    required this.source,
  });

  final String id;
  final int rating; // 1..5
  final String title;
  final String body;
  final String author;
  final String platform; // android | ios
  final String appVersion;
  final DateTime date;
  final String source; // e.g. demo-seed, app-store-rss, google-play

  factory Review.fromJson(Map<String, dynamic> j) => Review(
        id: j['id'] as String,
        rating: (j['rating'] as num).toInt(),
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        author: j['author'] as String? ?? 'Anonymous',
        platform: j['platform'] as String? ?? 'android',
        appVersion: j['appVersion'] as String? ?? '',
        date: DateTime.parse(j['date'] as String),
        source: j['source'] as String? ?? 'unknown',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'rating': rating,
        'title': title,
        'body': body,
        'author': author,
        'platform': platform,
        'appVersion': appVersion,
        'date': date.toIso8601String().substring(0, 10),
        'source': source,
      };
}

class CrashReport {
  const CrashReport({
    required this.id,
    required this.title,
    required this.eventCount,
    required this.platform,
    required this.appVersion,
    required this.date,
    required this.stackTrace,
    required this.source,
  });

  final String id;
  final String title;
  final int eventCount;
  final String platform;
  final String appVersion;
  final DateTime date;
  final String stackTrace;
  final String source;

  factory CrashReport.fromJson(Map<String, dynamic> j) => CrashReport(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        eventCount: (j['eventCount'] as num?)?.toInt() ?? 1,
        platform: j['platform'] as String? ?? 'android',
        appVersion: j['appVersion'] as String? ?? '',
        date: DateTime.parse(j['date'] as String),
        stackTrace: j['stackTrace'] as String? ?? '',
        source: j['source'] as String? ?? 'unknown',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'eventCount': eventCount,
        'platform': platform,
        'appVersion': appVersion,
        'date': date.toIso8601String().substring(0, 10),
        'stackTrace': stackTrace,
        'source': source,
      };
}

/// Where a digest's data came from. Carried on every [Digest] and exposed
/// by each adapter via `sourceInfo`, so the app/report can always label
/// real vs demo data honestly.
class DataSourceInfo {
  const DataSourceInfo({
    required this.mode, // demo | real
    required this.label,
    required this.appName,
    required this.crashData, // demo | not-public | client-only
    this.store,
    this.appId,
    this.country,
    this.fetchedAt,
  });

  final String mode;
  final String label;
  final String appName;
  final String? store; // e.g. 'Apple App Store'; null in demo mode
  final String? appId;
  final String? country; // lowercase storefront code, e.g. 'us'
  final DateTime? fetchedAt; // when real data was fetched; null in demo
  final String crashData;

  bool get isReal => mode == 'real';

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'label': label,
        'appName': appName,
        'store': store,
        'appId': appId,
        'country': country,
        'fetchedAt': fetchedAt?.toUtc().toIso8601String(),
        'crashData': crashData,
      };
}

/// One weekly bucket of the rating trend (chronological in the digest).
class TrendPoint {
  const TrendPoint({
    required this.date,
    required this.avgRating,
    required this.count,
  });

  final DateTime date; // Monday of the bucket week
  final double avgRating;
  final int count;

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String().substring(0, 10),
        'avgRating': double.parse(avgRating.toStringAsFixed(2)),
        'count': count,
      };
}

/// One bar of the volume chart. Daily buckets for compact datasets,
/// weekly buckets when the dataset is sparse/long (see summarizer).
class VolumeBar {
  const VolumeBar({
    required this.date,
    required this.reviews,
    required this.crashEvents,
  });

  final DateTime date;
  final int reviews;
  final int crashEvents;

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String().substring(0, 10),
        'reviews': reviews,
        'crashEvents': crashEvents,
      };
}

/// One ranked issue group in a digest.
class IssueGroup {
  const IssueGroup({
    required this.key,
    required this.title,
    required this.severity, // critical | high | medium | low
    required this.score,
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
  final String severity;
  final double score;
  final int reviewCount;
  final int crashEvents;
  final String exampleQuote;
  final String suggestedAction;
  final List<String> platforms;
  final String firstSeenVersion;

  /// The reviews behind this group, newest first, capped at 20 by the
  /// summarizer (reviewCount keeps the true total).
  final List<Review> reviews;

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'severity': severity,
        'score': double.parse(score.toStringAsFixed(1)),
        'reviewCount': reviewCount,
        'crashEvents': crashEvents,
        'exampleQuote': exampleQuote,
        'suggestedAction': suggestedAction,
        'platforms': platforms,
        'firstSeenVersion': firstSeenVersion,
        'reviews': reviews.map((r) => r.toJson()).toList(),
      };
}

/// The structured digest produced by the summarizer layer.
class Digest {
  const Digest({
    required this.id,
    required this.generatedAt,
    required this.reportDate,
    required this.appName,
    required this.demoData,
    required this.dataSource,
    required this.headline,
    required this.summary,
    required this.totalReviews,
    required this.newReviews,
    required this.totalCrashEvents,
    required this.newCrashEvents,
    required this.averageRating,
    required this.ratingTrend,
    required this.issues,
    required this.fixOrder,
    required this.urgentFlags,
    required this.summarizer,
    required this.summarizerLabel,
    this.ratingDistribution = const {},
    this.trendPoints = const [],
    this.volumeBars = const [],
  });

  final String id; // unique per generation (date + epoch millis + counter)
  final DateTime generatedAt;
  final DateTime reportDate;
  final String appName;
  final bool demoData;
  final DataSourceInfo dataSource;
  final String headline;
  final String summary;
  final int totalReviews;
  final int newReviews; // in the last 24h of the dataset
  final int totalCrashEvents;
  final int newCrashEvents;
  final double averageRating;
  final String ratingTrend; // e.g. "3.4 avg, down from 3.9 last week"
  final List<IssueGroup> issues;
  final List<String> fixOrder;
  final List<String> urgentFlags;
  final String summarizer; // which summarizer produced this (technical name)

  /// Human label for UI/report: 'Rule-based summary' or 'AI summary (model)'.
  final String summarizerLabel;

  /// Star counts keyed 1..5; serialized in stats as {"1": n, ...}.
  final Map<int, int> ratingDistribution;

  /// Weekly average-rating buckets, chronological.
  final List<TrendPoint> trendPoints;

  /// Review/crash volume bars (daily or weekly buckets, chronological).
  final List<VolumeBar> volumeBars;

  Digest copyWith({
    String? headline,
    String? summary,
    String? summarizer,
    String? summarizerLabel,
  }) =>
      Digest(
        id: id,
        generatedAt: generatedAt,
        reportDate: reportDate,
        appName: appName,
        demoData: demoData,
        dataSource: dataSource,
        headline: headline ?? this.headline,
        summary: summary ?? this.summary,
        totalReviews: totalReviews,
        newReviews: newReviews,
        totalCrashEvents: totalCrashEvents,
        newCrashEvents: newCrashEvents,
        averageRating: averageRating,
        ratingTrend: ratingTrend,
        issues: issues,
        fixOrder: fixOrder,
        urgentFlags: urgentFlags,
        summarizer: summarizer ?? this.summarizer,
        summarizerLabel: summarizerLabel ?? this.summarizerLabel,
        ratingDistribution: ratingDistribution,
        trendPoints: trendPoints,
        volumeBars: volumeBars,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'generatedAt': generatedAt.toIso8601String(),
        'reportDate': reportDate.toIso8601String().substring(0, 10),
        'appName': appName,
        'demoData': demoData,
        'dataSource': dataSource.toJson(),
        'headline': headline,
        'summary': summary,
        'stats': {
          'totalReviews': totalReviews,
          'newReviews': newReviews,
          'totalCrashEvents': totalCrashEvents,
          'newCrashEvents': newCrashEvents,
          'averageRating': double.parse(averageRating.toStringAsFixed(2)),
          'ratingTrend': ratingTrend,
          'ratingDistribution': {
            for (var star = 1; star <= 5; star++)
              '$star': ratingDistribution[star] ?? 0,
          },
        },
        'trendPoints': trendPoints.map((t) => t.toJson()).toList(),
        'volumeBars': volumeBars.map((v) => v.toJson()).toList(),
        'issues': issues.map((i) => i.toJson()).toList(),
        'fixOrder': fixOrder,
        'urgentFlags': urgentFlags,
        'summarizer': summarizer,
        'summarizerLabel': summarizerLabel,
      };
}
