import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../domain/digest.dart';
import '../domain/digest_logic.dart';
import 'digest_controller.dart';
import 'issue_detail_screen.dart';
import 'widgets/digest_widgets.dart';
import 'widgets/trend_charts.dart';

class DigestScreen extends ConsumerStatefulWidget {
  const DigestScreen({super.key});

  @override
  ConsumerState<DigestScreen> createState() => _DigestScreenState();
}

class _DigestScreenState extends ConsumerState<DigestScreen> {
  String _severityFilter = 'all';
  String _platformFilter = 'all';

  Future<void> _copyReport(Digest digest) async {
    await Clipboard.setData(
      ClipboardData(text: buildPlainTextReport(digest)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Report copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final digestAsync = ref.watch(digestControllerProvider);
    final digest = digestAsync.asData?.value;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        // Shorter title on narrow screens so four actions don't
        // truncate it to "App Review & Crash Dig...".
        title: Text(
          MediaQuery.sizeOf(context).width < 520
              ? 'App Digest'
              : 'App Review & Crash Digest',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Digest history',
            onPressed: () => Navigator.of(context).pushNamed('/history'),
          ),
          IconButton(
            icon: const Icon(Icons.content_copy_outlined),
            tooltip: 'Copy report',
            onPressed: digest == null ? null : () => _copyReport(digest),
          ),
          IconButton(
            icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode_outlined),
            tooltip: isDark ? 'Light mode' : 'Dark mode',
            onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Regenerate digest',
            onPressed: () =>
                ref.read(digestControllerProvider.notifier).regenerate(),
          ),
        ],
      ),
      body: digestAsync.when(
        loading: () => const _DigestSkeleton(),
        error: (error, _) => _ErrorView(
          message: '$error',
          onRetry: () => ref.invalidate(digestControllerProvider),
        ),
        data: (digest) => RefreshIndicator(
          onRefresh: () =>
              ref.read(digestControllerProvider.notifier).regenerate(),
          child: _DigestBody(
            digest: digest,
            severityFilter: _severityFilter,
            platformFilter: _platformFilter,
            onSeverityFilter: (value) =>
                setState(() => _severityFilter = value),
            onPlatformFilter: (value) =>
                setState(() => _platformFilter = value),
            onClearFilters: () => setState(() {
              _severityFilter = 'all';
              _platformFilter = 'all';
            }),
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: brandBlue),
              const SizedBox(height: 12),
              Text('Could not load the digest.\n$message',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      );
}

/// Shimmer-less skeleton: grey placeholder cards in the shape of the
/// real content while the first digest loads.
class _DigestSkeleton extends StatelessWidget {
  const _DigestSkeleton();

  @override
  Widget build(BuildContext context) {
    final placeholder = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget block(double height, {double? width}) => Container(
          height: height,
          width: width,
          decoration: BoxDecoration(
            color: placeholder.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
          ),
        );
    return Semantics(
      label: 'Loading digest',
      child: PageListView(
        children: [
          block(150),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  block(16),
                  const SizedBox(height: 10),
                  block(16),
                  const SizedBox(height: 10),
                  block(16, width: 220),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: block(64)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          block(22, width: 200),
          const SizedBox(height: 12),
          for (var i = 0; i < 3; i++) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(18, width: 280),
                    const SizedBox(height: 10),
                    block(14),
                    const SizedBox(height: 8),
                    block(14, width: 180),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _DigestBody extends StatelessWidget {
  const _DigestBody({
    required this.digest,
    required this.severityFilter,
    required this.platformFilter,
    required this.onSeverityFilter,
    required this.onPlatformFilter,
    required this.onClearFilters,
  });

  final Digest digest;
  final String severityFilter;
  final String platformFilter;
  final ValueChanged<String> onSeverityFilter;
  final ValueChanged<String> onPlatformFilter;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platforms = platformsPresent(digest.issues);
    // A platform filter from a previous digest may not exist here.
    final effectivePlatform =
        platforms.contains(platformFilter) ? platformFilter : 'all';
    final visibleIssues = filterIssues(
      digest.issues,
      severity: severityFilter,
      platform: effectivePlatform,
    );
    final hasTrends = digest.trendPoints.length >= 2 ||
        digest.volumeBars.length >= 2 ||
        digest.ratingDistribution.values.any((count) => count > 0);

    return PageListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        _Header(digest: digest),
        const SizedBox(height: 16),
        _DataSourceBanner(digest: digest),
        if (digest.fromBundledSample) const _OfflineBanner(),
        _SummaryCard(digest: digest),
        if (digest.urgentFlags.isNotEmpty) ...[
          const SizedBox(height: 16),
          _UrgentCard(flags: digest.urgentFlags),
        ],
        if (hasTrends) ...[
          const SizedBox(height: 16),
          _TrendsCard(digest: digest),
        ],
        const SizedBox(height: 24),
        Text('Top issues to fix first', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        _IssueFilters(
          issues: digest.issues,
          platforms: platforms,
          severityFilter: severityFilter,
          platformFilter: effectivePlatform,
          onSeverityFilter: onSeverityFilter,
          onPlatformFilter: onPlatformFilter,
        ),
        const SizedBox(height: 14),
        if (visibleIssues.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.filter_alt_off_outlined,
                    size: 36,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No issues match these filters.',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Try a different severity or platform.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton(
                    onPressed: onClearFilters,
                    child: const Text('Clear filters'),
                  ),
                ],
              ),
            ),
          )
        else
          for (final issue in visibleIssues)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _IssueCard(
                // Keep the issue's overall rank even when filtered.
                rank: digest.issues.indexOf(issue) + 1,
                issue: issue,
                onTap: () => Navigator.of(context).pushNamed(
                  '/issue',
                  arguments: IssueDetailArgs(issue: issue, digest: digest),
                ),
              ),
            ),
        if (digest.fixOrder.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Suggested fix order', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (index, item) in digest.fixOrder.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: brandBlue,
                            child: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child:
                                Text(item, style: theme.textTheme.bodyMedium),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'App Review & Crash Digest · custom Dart backend · '
          'built by Haseeb Ahmed with AI assistance',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.digest});
  final Digest digest;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [brandBlue, brandDeep]),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'DAILY APP DIGEST · ${digest.reportDate}',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            digest.appName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 27,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            digest.headline,
            style:
                const TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// Amber demo warning, or green/blue real-data provenance line built
/// from the dataSource fields. The demo/real distinction must never
/// be ambiguous.
class _DataSourceBanner extends StatelessWidget {
  const _DataSourceBanner({required this.digest});
  final Digest digest;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final source = digest.dataSource;

    if (source.isDemo) {
      return _Banner(
        background: isDark
            ? const Color(0xFFB54708).withValues(alpha: 0.18)
            : const Color(0xFFFFFAEB),
        border: isDark
            ? const Color(0xFFB54708).withValues(alpha: 0.55)
            : const Color(0xFFFEDF89),
        foreground: isDark ? const Color(0xFFFDBA74) : const Color(0xFF93370D),
        icon: Icons.science_outlined,
        text: 'Demo data: fictional app with invented reviews and crashes. '
            'A client version reads your real store reviews and crash reports.',
      );
    }

    final storePart = [
      if (source.store != null)
        source.country != null
            ? '${source.store} (${source.country!.toUpperCase()})'
            : source.store!,
      if (source.fetchedDate != null) 'fetched ${source.fetchedDate}',
    ].join(' · ');
    return _Banner(
      background: isDark
          ? const Color(0xFF027A48).withValues(alpha: 0.18)
          : const Color(0xFFECFDF3),
      border: isDark
          ? const Color(0xFF027A48).withValues(alpha: 0.55)
          : const Color(0xFFABEFC6),
      foreground: isDark ? const Color(0xFF6CE9A6) : const Color(0xFF05603A),
      icon: Icons.verified_outlined,
      text: 'Real public reviews'
          '${storePart.isEmpty ? '' : ' · $storePart'}'
          '${source.hasCrashData ? '' : ' · crash data not public — connect Crashlytics in client version'}',
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _Banner(
      background:
          isDark ? brandBlue.withValues(alpha: 0.2) : const Color(0xFFF0F6FD),
      border:
          isDark ? brandBlue.withValues(alpha: 0.55) : const Color(0xFFB9D6F2),
      foreground: isDark ? const Color(0xFF84CAFF) : brandDeep,
      icon: Icons.cloud_off_outlined,
      text: 'Backend not reachable — showing the bundled sample digest. '
          'Start the Dart backend and tap the refresh icon for live data.',
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.background,
    required this.border,
    required this.foreground,
    required this.icon,
    required this.text,
  });

  final Color background;
  final Color border;
  final Color foreground;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style:
                    TextStyle(fontSize: 12.5, height: 1.45, color: foreground),
              ),
            ),
          ],
        ),
      );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.digest});
  final Digest digest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Summary', style: theme.textTheme.titleMedium),
                const SizedBox(width: 10),
                LabelPill(
                  label: digest.summarizerLabel,
                  icon: digest.summarizerLabel.startsWith('AI')
                      ? Icons.auto_awesome_outlined
                      : Icons.rule_outlined,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(digest.summary, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            Row(
              children: [
                _Stat('${digest.newReviews}', 'new reviews'),
                // Real mode has no public crash data, so the tile
                // shows total reviews analysed instead.
                if (digest.isRealData)
                  _Stat('${digest.totalReviews}', 'total reviews')
                else
                  _Stat('${digest.newCrashEvents}', 'new crash events'),
                _Stat(
                  '${digest.averageRating.toStringAsFixed(1)}/5',
                  'average rating',
                ),
                _Stat('${digest.urgentFlags.length}', 'urgent flags'),
              ],
            ),
            if (digest.ratingTrend.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.trending_down,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Rating trend: ${digest.ratingTrend}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: brandBlue.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.22 : 0.08,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF84CAFF)
                    : brandBlue,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label.toUpperCase(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 0.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UrgentCard extends StatelessWidget {
  const _UrgentCard({required this.flags});
  final List<String> flags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    const red = Color(0xFFB42318);
    return Card(
      color: isDark ? red.withValues(alpha: 0.16) : const Color(0xFFFEF3F2),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber, color: red, size: 20),
                SizedBox(width: 8),
                Text(
                  'NEEDS ATTENTION TODAY',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: red,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
            for (final flag in flags)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  flag,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFFECDCA)
                        : const Color(0xFF7A271A),
                    height: 1.45,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rating trend + volume + distribution. Each chart hides itself when
/// the payload doesn't carry enough points (old bundled samples).
class _TrendsCard extends StatelessWidget {
  const _TrendsCard({required this.digest});
  final Digest digest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showTrend = digest.trendPoints.length >= 2;
    final showVolume = digest.volumeBars.length >= 2;
    final showDistribution =
        digest.ratingDistribution.values.any((count) => count > 0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Trends', style: theme.textTheme.titleMedium),
            if (showTrend) ...[
              const SizedBox(height: 14),
              Text('Average rating by day', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              RatingTrendChart(points: digest.trendPoints),
            ],
            if (showVolume) ...[
              const SizedBox(height: 18),
              Text('Daily volume', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              VolumeBarsChart(bars: digest.volumeBars),
            ],
            if (showDistribution) ...[
              const SizedBox(height: 18),
              Text('Rating distribution', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              RatingDistributionBars(
                distribution: digest.ratingDistribution,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IssueFilters extends StatelessWidget {
  const _IssueFilters({
    required this.issues,
    required this.platforms,
    required this.severityFilter,
    required this.platformFilter,
    required this.onSeverityFilter,
    required this.onPlatformFilter,
  });

  final List<IssueGroup> issues;
  final List<String> platforms;
  final String severityFilter;
  final String platformFilter;
  final ValueChanged<String> onSeverityFilter;
  final ValueChanged<String> onPlatformFilter;

  @override
  Widget build(BuildContext context) {
    final sevCounts = severityCounts(issues);
    final platCounts = platformCounts(issues);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip(
                label: 'All (${issues.length})',
                selected: severityFilter == 'all',
                onSelected: () => onSeverityFilter('all'),
              ),
              for (final severity in severityOrder)
                _filterChip(
                  label:
                      '${severityLabel(severity)} (${sevCounts[severity] ?? 0})',
                  selected: severityFilter == severity,
                  onSelected: () => onSeverityFilter(severity),
                ),
            ],
          ),
        ),
        if (platforms.isNotEmpty) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip(
                  label: 'All platforms',
                  selected: platformFilter == 'all',
                  onSelected: () => onPlatformFilter('all'),
                ),
                for (final platform in platforms)
                  _filterChip(
                    label:
                        '${platformLabel(platform)} (${platCounts[platform] ?? 0})',
                    selected: platformFilter == platform,
                    onSelected: () => onPlatformFilter(platform),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onSelected(),
        ),
      );
}

class _IssueCard extends StatelessWidget {
  const _IssueCard({
    required this.rank,
    required this.issue,
    required this.onTap,
  });

  final int rank;
  final IssueGroup issue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = severityColor(issue.severity);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Text(
                                  '$rank. ${issue.title}',
                                  style: theme.textTheme.titleMedium,
                                ),
                                SeverityChip(severity: issue.severity),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${issue.reviewCount} reviews'
                        '${issue.crashEvents > 0 ? ' · ${issue.crashEvents} crash events' : ''}'
                        '${issue.platforms.isNotEmpty ? ' · ${issue.platforms.map(platformLabel).join(' + ')}' : ''}'
                        '${issue.firstSeenVersion.isNotEmpty ? ' · since v${issue.firstSeenVersion}' : ''}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (issue.exampleQuote.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(12),
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.45),
                            border: const Border(
                              left: BorderSide(color: brandBlue, width: 3),
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            issue.exampleQuote,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontStyle: FontStyle.italic),
                          ),
                        ),
                      if (issue.suggestedAction.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            style: theme.textTheme.bodyMedium,
                            children: [
                              const TextSpan(
                                text: 'Fix: ',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              TextSpan(text: issue.suggestedAction),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
