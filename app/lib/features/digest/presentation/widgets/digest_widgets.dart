import 'package:flutter/material.dart';

import '../../../../core/theme.dart';
import '../../domain/digest_logic.dart';

/// Centred, max-width page column shared by the digest, issue-detail
/// and history screens so wide windows don't stretch cards edge to edge.
class PageListView extends StatelessWidget {
  const PageListView({
    super.key,
    required this.children,
    this.physics,
  });

  final List<Widget> children;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width > 760 ? (width - 720) / 2 : 16.0;
    return ListView(
      physics: physics,
      padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 32),
      children: children,
    );
  }
}

/// Coloured severity pill, e.g. CRITICAL in red.
class SeverityChip extends StatelessWidget {
  const SeverityChip({super.key, required this.severity});

  final String severity;

  @override
  Widget build(BuildContext context) {
    final color = severityColor(severity);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        severity.toUpperCase(),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          color: color,
        ),
      ),
    );
  }
}

/// Demo (amber) vs Real (green) data-source pill for history rows.
class ModeChip extends StatelessWidget {
  const ModeChip({super.key, required this.isReal});

  final bool isReal;

  @override
  Widget build(BuildContext context) {
    final color = isReal ? const Color(0xFF027A48) : const Color(0xFFB54708);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isReal ? 'REAL' : 'DEMO',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
          color: color,
        ),
      ),
    );
  }
}

/// Star rating as icons. Never use the star glyph character in text —
/// it renders as a broken/missing glyph in some fonts (the v1 bug).
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.rating, this.size = 16});

  final int rating; // 0..5
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: rating > 0 ? 'Rated $rating out of 5' : 'No rating',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var star = 1; star <= 5; star++)
            Icon(
              star <= rating ? Icons.star : Icons.star_border,
              size: size,
              color: const Color(0xFFF79009),
            ),
        ],
      ),
    );
  }
}

/// Small neutral pill used for platform/version/summarizer labels.
class LabelPill extends StatelessWidget {
  const LabelPill({super.key, required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: scheme.onSurfaceVariant),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Platform names as pills, e.g. Android / iOS.
class PlatformPills extends StatelessWidget {
  const PlatformPills({super.key, required this.platforms});

  final List<String> platforms;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final platform in platforms)
            LabelPill(label: platformLabel(platform)),
        ],
      );
}
