import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../domain/digest.dart';
import '../domain/digest_logic.dart';
import 'widgets/digest_widgets.dart';

/// Route arguments for '/issue'. Carries the whole digest alongside the
/// issue so the detail screen can label data source / crash counts
/// honestly (demo vs real) without another fetch.
class IssueDetailArgs {
  const IssueDetailArgs({required this.issue, required this.digest});

  final IssueGroup issue;
  final Digest digest;
}

class IssueDetailScreen extends StatelessWidget {
  const IssueDetailScreen({super.key, required this.args});

  final IssueDetailArgs args;

  @override
  Widget build(BuildContext context) {
    final issue = args.issue;
    final digest = args.digest;
    final theme = Theme.of(context);
    final color = severityColor(issue.severity);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const Text('Issue detail'),
      ),
      body: PageListView(
        children: [
          // Title block with severity bar.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 5,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(issue.title, style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SeverityChip(severity: issue.severity),
                          ModeChip(isReal: digest.isRealData),
                          Text(
                            '${digest.appName} · ${digest.reportDate}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Counts.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _DetailStat('${issue.reviewCount}', 'reviews'),
                      if (digest.dataSource.hasCrashData)
                        _DetailStat('${issue.crashEvents}', 'crash events'),
                      _DetailStat(
                        issue.firstSeenVersion.isEmpty
                            ? '—'
                            : 'v${issue.firstSeenVersion}',
                        'first seen',
                      ),
                    ],
                  ),
                  if (issue.platforms.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text('Platforms', style: theme.textTheme.labelSmall),
                    const SizedBox(height: 6),
                    PlatformPills(platforms: issue.platforms),
                  ],
                  if (issue.reviewVersions.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text('Versions in reviews',
                        style: theme.textTheme.labelSmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final version in issue.reviewVersions)
                          LabelPill(label: 'v$version'),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),

          if (issue.suggestedAction.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.build_circle_outlined,
                            color: brandBlue, size: 20),
                        const SizedBox(width: 8),
                        Text('Suggested action',
                            style: theme.textTheme.titleMedium),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(issue.suggestedAction,
                        style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ],

          if (issue.exampleQuote.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Example quote', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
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
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 24),
          Text(
            'Reviews (${issue.reviews.length})',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          if (issue.reviews.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Individual reviews are not included in this digest. '
                  'Regenerate it with the current backend to see the '
                  'reviews behind this issue.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            )
          else
            for (final review in issue.reviews)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ReviewCard(review: review),
              ),
        ],
      ),
    );
  }
}

class _DetailStat extends StatelessWidget {
  const _DetailStat(this.value, this.label);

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
                fontSize: 20,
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

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review});

  final IssueReview review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = [
      if (review.author.isNotEmpty) review.author,
      if (review.date.isNotEmpty) review.date,
      if (review.platform.isNotEmpty) platformLabel(review.platform),
      if (review.appVersion.isNotEmpty) 'v${review.appVersion}',
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StarRating(rating: review.rating),
                const SizedBox(width: 8),
                Text(
                  review.rating > 0 ? '${review.rating}/5' : 'No rating',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            if (review.title.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(review.title, style: theme.textTheme.titleMedium),
            ],
            if (review.body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(review.body, style: theme.textTheme.bodyMedium),
            ],
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(meta, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
