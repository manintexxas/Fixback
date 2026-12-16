import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/models/profile_statistics.dart';

/// Shared visual source for Profile statistics on both Profile and Home.
/// Compact mode changes density only, not the icon, color, or trend semantics.
class ProfileStatisticsRow extends StatelessWidget {
  const ProfileStatisticsRow({
    required this.statistics,
    this.compact = false,
    this.listKey,
    super.key,
  });

  final ProfileStatistics statistics;
  final bool compact;
  final Key? listKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final items = <_ProfileStatisticDefinition>[
      _ProfileStatisticDefinition(
        icon: Icons.article_outlined,
        label: 'Posts',
        color: theme.colorScheme.primary,
        snapshot: statistics.posts,
        showTrend: statistics.isSeasonComparisonVisible &&
            statistics.posts.seasonBaseline != null,
      ),
      _ProfileStatisticDefinition(
        icon: Icons.volunteer_activism_outlined,
        label: 'Contrib.',
        color: fixback.success,
        snapshot: statistics.contributions,
        showTrend: statistics.isSeasonComparisonVisible &&
            statistics.contributions.seasonBaseline != null,
      ),
      _ProfileStatisticDefinition(
        icon: Icons.groups_rounded,
        label: 'Connections',
        color: theme.colorScheme.primary,
        snapshot: statistics.connections,
        showTrend: statistics.isSeasonComparisonVisible &&
            statistics.connections.seasonBaseline != null,
      ),
      _ProfileStatisticDefinition(
        icon: Icons.verified_outlined,
        label: 'Impact',
        color: fixback.info,
        snapshot: statistics.impact,
        showTrend: statistics.isSeasonComparisonVisible &&
            statistics.impact.seasonBaseline != null,
      ),
    ];

    return SizedBox(
      key: listKey ?? const ValueKey('profile-statistics-list'),
      height: compact ? 88 : 112,
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++) ...[
            Expanded(
              child: _ProfileStatisticCard(
                definition: items[index],
                compact: compact,
              ),
            ),
            if (index < items.length - 1)
              const SizedBox(width: FixbackSizes.space1),
          ],
        ],
      ),
    );
  }
}

class _ProfileStatisticDefinition {
  const _ProfileStatisticDefinition({
    required this.icon,
    required this.label,
    required this.color,
    required this.snapshot,
    required this.showTrend,
  });

  final IconData icon;
  final String label;
  final Color color;
  final ProfileStatisticSnapshot snapshot;
  final bool showTrend;
}

class _ProfileStatisticCard extends StatelessWidget {
  const _ProfileStatisticCard({
    required this.definition,
    required this.compact,
  });

  final _ProfileStatisticDefinition definition;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final trend = definition.snapshot.trend;
    final trendColor = switch (trend) {
      ProfileStatisticTrend.up => fixback.success,
      ProfileStatisticTrend.down => fixback.warning,
      ProfileStatisticTrend.neutral => fixback.textSecondary,
      ProfileStatisticTrend.newActivity => theme.colorScheme.primary,
      ProfileStatisticTrend.unavailable => fixback.textSecondary,
    };
    final trendIcon = switch (trend) {
      ProfileStatisticTrend.up => Icons.trending_up_rounded,
      ProfileStatisticTrend.down => Icons.trending_down_rounded,
      ProfileStatisticTrend.neutral => Icons.trending_flat_rounded,
      ProfileStatisticTrend.newActivity => Icons.fiber_new_rounded,
      ProfileStatisticTrend.unavailable => Icons.remove_rounded,
    };
    final iconBoxSize = compact ? 18.0 : 24.0;
    final statisticIconSize = compact ? 14.0 : 17.0;
    final labelFontSize = compact ? 8.0 : 9.0;

    return Container(
      key: ValueKey<String>(
        'profile-stat-${definition.label.toLowerCase()}',
      ),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? FixbackSizes.space1 : FixbackSizes.space2,
        vertical: FixbackSizes.space2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: iconBoxSize,
                height: iconBoxSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: definition.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
                ),
                child: Icon(
                  definition.icon,
                  size: statisticIconSize,
                  color: definition.color,
                ),
              ),
              const SizedBox(width: FixbackSizes.space1),
              if (definition.showTrend)
                Flexible(
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          trendIcon,
                          size: compact ? 9 : 11,
                          color: trendColor,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          definition.snapshot.indicatorLabel,
                          maxLines: 1,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: trendColor,
                            fontSize: compact ? 7 : 8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const Spacer(),
          Text(
            definition.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.start,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
              fontSize: labelFontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            definition.snapshot.displayCount?.toString() ?? '—',
            maxLines: 1,
            textAlign: TextAlign.start,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: compact ? 14 : null,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}
