import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    this.username = 'username',
    this.levelLabel = 'Level —',
    this.locationLabel = 'Unset',
    this.statistics = const ProfileStatistics.preview(),
    this.posts = const [],
    this.onSettingsTap,
    this.onCreatePostTap,
  });

  final String username;
  final String? levelLabel;
  final String locationLabel;
  final ProfileStatistics statistics;
  final List<ProfilePost> posts;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onCreatePostTap;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);

    return Column(
      children: [
        AppMenuHeader(
          key: const ValueKey('profile-header'),
          showBottomBorder: true,
          child: Row(
            children: [
              Text(
                'Profile',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('profile-settings-button'),
                tooltip: 'Settings',
                onPressed: onSettingsTap,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('profile-scroll-view'),
            padding: EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space3,
              FixbackSizes.pagePadding,
              FixbackSizes.space8 +
                  FixbackSizes.space6 +
                  FixbackSizes.space7 +
                  MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ProfileIdentity(
                  username: username,
                  locationLabel: locationLabel,
                  levelLabel: levelLabel,
                ),
                const SizedBox(height: FixbackSizes.space5),
                _ProfileStatisticsRow(statistics: statistics),
                const SizedBox(height: FixbackSizes.space5),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Post History',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      posts.isEmpty ? '' : posts.length.toString(),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space3),
                if (posts.isEmpty)
                  _EmptyPostHistory(onCreatePostTap: onCreatePostTap)
                else
                  ...posts.map(
                    (post) => Padding(
                      padding: const EdgeInsets.only(
                        bottom: FixbackSizes.space3,
                      ),
                      child: _ProfilePostCard(post: post),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileIdentity extends StatelessWidget {
  const _ProfileIdentity({
    required this.username,
    required this.locationLabel,
    required this.levelLabel,
  });

  final String username;
  final String locationLabel;
  final String? levelLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final normalizedUsername = username.trim().replaceFirst(RegExp(r'^@'), '');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AppUserAvatar(
          size: 76,
          backgroundColor: fixback.surfaceContainer,
          child: Text(
            _initialsFromUsername(normalizedUsername),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                normalizedUsername.isEmpty ? 'Username' : normalizedUsername,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: FixbackSizes.space1),
              Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    size: 14,
                    color: fixback.textSecondary,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Expanded(
                    child: Text(
                      locationLabel.trim().isEmpty ? 'Unset' : locationLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              if (levelLabel != null && levelLabel!.trim().isNotEmpty) ...[
                const SizedBox(height: FixbackSizes.space2),
                Container(
                  key: const ValueKey('profile-level-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space1,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusPill,
                    ),
                  ),
                  child: Text(
                    levelLabel!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileStatisticsRow extends StatelessWidget {
  const _ProfileStatisticsRow({required this.statistics});

  final ProfileStatistics statistics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    final items = <_StatisticDefinition>[
      _StatisticDefinition(
        icon: Icons.article_outlined,
        label: 'Posts',
        color: theme.colorScheme.primary,
        snapshot: statistics.posts,
      ),
      _StatisticDefinition(
        icon: Icons.volunteer_activism_outlined,
        label: 'Contrib.',
        color: fixback.success,
        snapshot: statistics.contributions,
      ),
      _StatisticDefinition(
        icon: Icons.groups_rounded,
        label: 'Connections',
        color: theme.colorScheme.primary,
        snapshot: statistics.connections,
      ),
      _StatisticDefinition(
        icon: Icons.verified_outlined,
        label: 'Impact',
        color: fixback.info,
        snapshot: statistics.impact,
      ),
    ];

    return SizedBox(
      key: const ValueKey('profile-statistics-list'),
      height: 112,
      child: Row(
        children: [
          for (var index = 0; index < items.length; index++) ...[
            Expanded(
              child: _ProfileStatisticCard(definition: items[index]),
            ),
            if (index < items.length - 1)
              const SizedBox(width: FixbackSizes.space1),
          ],
        ],
      ),
    );
  }
}

class _StatisticDefinition {
  const _StatisticDefinition({
    required this.icon,
    required this.label,
    required this.color,
    required this.snapshot,
  });

  final IconData icon;
  final String label;
  final Color color;
  final ProfileStatisticSnapshot snapshot;
}

class _ProfileStatisticCard extends StatelessWidget {
  const _ProfileStatisticCard({required this.definition});

  final _StatisticDefinition definition;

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

    return Container(
      key: ValueKey<String>(
        'profile-stat-' + definition.label.toLowerCase(),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space1,
        vertical: FixbackSizes.space2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 25,
                height: 25,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: definition.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusSmall,
                  ),
                ),
                child: Icon(
                  definition.icon,
                  size: 18,
                  color: definition.color,
                ),
              ),
              const SizedBox(width: FixbackSizes.space1),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(trendIcon, size: 11, color: trendColor),
                      const SizedBox(width: 1),
                      Text(
                        definition.snapshot.indicatorLabel,
                        maxLines: 1,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: trendColor,
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              definition.snapshot.totalCount?.toString() ?? '—',
              maxLines: 1,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                definition.label,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fixback.textSecondary,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPostHistory extends StatelessWidget {
  const _EmptyPostHistory({required this.onCreatePostTap});

  final VoidCallback? onCreatePostTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      key: const ValueKey('profile-empty-post-history'),
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 224),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space5,
        vertical: FixbackSizes.space5,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: fixback.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
            ),
            child: Icon(
              Icons.photo_library_outlined,
              size: 28,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: FixbackSizes.space3),
          Text(
            'No posts yet',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            'Your posts will appear here once you share your first update.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
          const SizedBox(height: FixbackSizes.space4),
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              key: const ValueKey('profile-create-post-button'),
              onPressed: onCreatePostTap,
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('Share your first post'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space4,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ProfilePost {
  const ProfilePost({
    required this.title,
    required this.description,
    required this.dateLabel,
    this.locationLabel,
    this.statusLabel,
  });

  final String title;
  final String description;
  final String dateLabel;
  final String? locationLabel;
  final String? statusLabel;
}

class _ProfilePostCard extends StatelessWidget {
  const _ProfilePostCard({required this.post});

  final ProfilePost post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      padding: const EdgeInsets.all(FixbackSizes.cardPadding),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: fixback.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  post.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (post.statusLabel != null && post.statusLabel!.isNotEmpty)
                Text(
                  post.statusLabel!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
            ],
          ),
          if (post.description.isNotEmpty) ...[
            const SizedBox(height: FixbackSizes.space2),
            Text(
              post.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: FixbackSizes.space3),
          Wrap(
            spacing: FixbackSizes.space3,
            runSpacing: FixbackSizes.space2,
            children: [
              if (post.locationLabel != null && post.locationLabel!.isNotEmpty)
                _PostMetadata(
                  icon: Icons.location_on_outlined,
                  label: post.locationLabel!,
                ),
              _PostMetadata(
                icon: Icons.schedule_outlined,
                label: post.dateLabel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostMetadata extends StatelessWidget {
  const _PostMetadata({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: fixback.textSecondary),
        const SizedBox(width: FixbackSizes.space1),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      ],
    );
  }
}

String _initialsFromUsername(String username) {
  final normalized = username.trim().replaceFirst(RegExp(r'^@'), '');
  if (normalized.isEmpty) return '?';
  final parts = normalized.split(RegExp(r'[._\s-]+'));
  final first = parts.first;
  if (parts.length > 1 && parts[1].isNotEmpty) {
    return '${first[0]}${parts[1][0]}'.toUpperCase();
  }
  return first[0].toUpperCase();
}
