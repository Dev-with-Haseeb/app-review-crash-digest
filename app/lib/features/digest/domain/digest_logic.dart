/// Pure helpers over [Digest]: issue filtering for the digest screen
/// and the plain-text report behind the copy action. Kept free of
/// Flutter imports so both are unit-testable without a widget tree.
library;

import 'digest.dart';

/// Severities in display order for the filter chips.
const severityOrder = ['critical', 'high', 'medium', 'low'];

String severityLabel(String severity) => switch (severity) {
      'critical' => 'Critical',
      'high' => 'High',
      'medium' => 'Medium',
      'low' => 'Low',
      _ => severity.isEmpty
          ? severity
          : '${severity[0].toUpperCase()}${severity.substring(1)}',
    };

String platformLabel(String platform) => switch (platform.toLowerCase()) {
      'ios' => 'iOS',
      'android' => 'Android',
      'web' => 'Web',
      'windows' => 'Windows',
      'macos' => 'macOS',
      _ => platform.isEmpty
          ? platform
          : '${platform[0].toUpperCase()}${platform.substring(1)}',
    };

/// Platforms present across [issues], sorted for stable chip order.
List<String> platformsPresent(List<IssueGroup> issues) {
  final platforms = <String>{
    for (final issue in issues)
      for (final p in issue.platforms) p.toLowerCase(),
  }.toList()
    ..sort();
  return platforms;
}

/// Client-side issue filtering. `'all'` (or empty) means no constraint
/// on that dimension. Platform matching is case-insensitive.
List<IssueGroup> filterIssues(
  List<IssueGroup> issues, {
  String severity = 'all',
  String platform = 'all',
}) {
  return issues.where((issue) {
    final severityOk =
        severity == 'all' || severity.isEmpty || issue.severity == severity;
    final platformOk = platform == 'all' ||
        platform.isEmpty ||
        issue.platforms.any((p) => p.toLowerCase() == platform.toLowerCase());
    return severityOk && platformOk;
  }).toList(growable: false);
}

/// Count of issues per severity, for the filter chip labels.
Map<String, int> severityCounts(List<IssueGroup> issues) => {
      for (final severity in severityOrder)
        severity: issues.where((i) => i.severity == severity).length,
    };

/// Count of issues touching each platform, for the filter chip labels.
Map<String, int> platformCounts(List<IssueGroup> issues) => {
      for (final platform in platformsPresent(issues))
        platform: issues
            .where((i) => i.platforms.any((p) => p.toLowerCase() == platform))
            .length,
    };

/// Plain-text report for the copy-to-clipboard action. Deliberately
/// ASCII-safe apart from dashes/bullets that paste cleanly everywhere,
/// and always carries the data-source + summarizer labels so a pasted
/// report can't be mistaken for something it isn't.
String buildPlainTextReport(Digest digest) {
  final source = digest.dataSource;
  final buffer = StringBuffer()
    ..writeln('App Review & Crash Digest — ${digest.appName}')
    ..writeln('Report date: ${digest.reportDate}')
    ..writeln('Data source: ${source.label} (${source.mode})')
    ..writeln('Summarizer: ${digest.summarizerLabel}')
    ..writeln()
    ..writeln(digest.headline)
    ..writeln()
    ..writeln(digest.summary)
    ..writeln()
    ..writeln(
      'Stats: ${digest.newReviews} new reviews, '
      '${digest.totalReviews} total reviews, '
      'average rating ${digest.averageRating.toStringAsFixed(1)}/5'
      '${source.hasCrashData ? ', ${digest.newCrashEvents} new crash events' : ''}, '
      '${digest.urgentFlags.length} urgent flags.',
    )
    ..writeln('Rating trend: ${digest.ratingTrend}');

  if (digest.urgentFlags.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Needs attention today:');
    for (final flag in digest.urgentFlags) {
      buffer.writeln('- $flag');
    }
  }

  if (digest.issues.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Top issues:');
    for (final (index, issue) in digest.issues.indexed) {
      buffer.writeln(
        '${index + 1}. [${issue.severity.toUpperCase()}] ${issue.title} — '
        '${issue.reviewCount} reviews'
        '${issue.crashEvents > 0 ? ', ${issue.crashEvents} crash events' : ''}'
        '${issue.platforms.isNotEmpty ? ' (${issue.platforms.map(platformLabel).join(' + ')})' : ''}',
      );
      if (issue.suggestedAction.isNotEmpty) {
        buffer.writeln('   Fix: ${issue.suggestedAction}');
      }
    }
  }

  if (digest.fixOrder.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Suggested fix order:');
    for (final (index, item) in digest.fixOrder.indexed) {
      buffer.writeln('${index + 1}. $item');
    }
  }

  return buffer.toString().trimRight();
}
