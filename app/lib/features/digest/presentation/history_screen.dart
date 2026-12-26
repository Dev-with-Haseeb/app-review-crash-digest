import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../domain/digest.dart';
import 'digest_controller.dart';
import 'widgets/digest_widgets.dart';

/// Past digests from GET /digest/history, newest first. Tapping one
/// loads it into the digest controller and returns to the digest
/// screen. When the backend is offline the repository returns an
/// empty list and this shows a graceful empty state.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(digestHistoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Digest history')),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => const _EmptyHistory(),
        data: (digests) => digests.isEmpty
            ? const _EmptyHistory()
            : PageListView(
                children: [
                  for (final digest in digests)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _HistoryCard(
                        digest: digest,
                        onTap: () {
                          ref
                              .read(digestControllerProvider.notifier)
                              .showDigest(digest);
                          Navigator.of(context).popUntil(
                            (route) =>
                                route.settings.name == '/' || route.isFirst,
                          );
                        },
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.digest, required this.onTap});

  final Digest digest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          digest.reportDate,
                          style: theme.textTheme.titleMedium,
                        ),
                        ModeChip(isReal: digest.isRealData),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(digest.appName, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Text(
                      digest.headline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.history, size: 48, color: brandBlue),
            const SizedBox(height: 14),
            Text('No past digests yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'History appears here once the backend is running and '
              'has generated digests. If the backend is offline, '
              'start it and reopen this screen.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
