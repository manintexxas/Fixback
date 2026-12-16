import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';
import 'package:user/features/experience/presentation/widgets/recent_experience_indicator.dart';
import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/profile/presentation/models/profile_post.dart';
import 'package:user/features/profile/presentation/widgets/current_account_avatar.dart';
import 'package:user/features/profile/presentation/widgets/profile_statistics_row.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.username,
    this.userID,
    this.photoCooldown,
    this.currentAccountPhotoChange,
    this.refreshProfilePhotoCooldown,
    this.onProfilePhotoCooldownChanged,
    this.isActive = false,
    this.levelLabel = 'Level —',
    this.locationLabel = 'Unset',
    this.statistics = const ProfileStatistics.unavailable(),
    this.experience,
    this.posts = const [],
    this.onSettingsTap,
    this.onCreatePostTap,
  });

  final String username;
  final String? userID;
  final ProfilePhotoCooldown? photoCooldown;
  final Future<ProfilePhotoChangeResult> Function()? currentAccountPhotoChange;
  final Future<ProfilePhotoCooldown> Function()? refreshProfilePhotoCooldown;
  final ValueChanged<ProfilePhotoCooldown>? onProfilePhotoCooldownChanged;
  final bool isActive;
  final String? levelLabel;
  final String locationLabel;
  final ProfileStatistics statistics;
  final ExperienceSnapshot? experience;
  final List<ProfilePost> posts;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onCreatePostTap;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);
    final normalizedUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    final resolvedLevelLabel = experience == null
        ? levelLabel
        : 'Level ${experience!.level}';
    final levelNumber = experience?.level ?? _levelFromLabel(resolvedLevelLabel);

    final Widget avatar;
    if (userID != null &&
        photoCooldown != null &&
        currentAccountPhotoChange != null &&
        refreshProfilePhotoCooldown != null) {
      avatar = CurrentAccountAvatar(
        userID: userID!,
        username: normalizedUsername,
        cooldown: photoCooldown!,
        refreshCooldown: refreshProfilePhotoCooldown!,
        changePhoto: currentAccountPhotoChange!,
        isActive: isActive,
        onCooldownChanged: onProfilePhotoCooldownChanged,
      );
    } else {
      avatar = AppUserAvatar(
        size: 76,
        backgroundColor: fixback.surfaceContainer,
        child: Text(
          _initialsFromUsername(normalizedUsername),
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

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
                  avatar: avatar,
                  username: username,
                  locationLabel: locationLabel,
                  levelLabel: resolvedLevelLabel,
                  levelNumber: levelNumber,
                  recentReward: experience?.recentReward,
                ),
                const SizedBox(height: FixbackSizes.space5),
                ProfileStatisticsRow(statistics: statistics),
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
    required this.avatar,
    required this.username,
    required this.locationLabel,
    required this.levelLabel,
    required this.levelNumber,
    required this.recentReward,
  });

  final Widget avatar;
  final String username;
  final String locationLabel;
  final String? levelLabel;
  final int levelNumber;
  final RecentExperienceReward? recentReward;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final normalizedUsername = username.trim().replaceFirst(RegExp(r'^@'), '');
    final badgeBackground = FixbackLevelBadgeTokens.backgroundColor(
      levelNumber,
      theme.brightness,
    );
    final badgeForeground = FixbackLevelBadgeTokens.foregroundColor(
      theme.brightness,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        avatar,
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
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: FixbackSizes.space2,
                  runSpacing: FixbackSizes.space1,
                  children: [
                    Container(
                      key: const ValueKey('profile-level-badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space3,
                        vertical: FixbackSizes.space1,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBackground,
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusPill,
                        ),
                      ),
                      child: Text(
                        levelLabel!,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: badgeForeground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (recentReward != null)
                      RecentExperienceIndicator(reward: recentReward!),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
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

int _levelFromLabel(String? label) {
  if (label == null) return 1;
  final match = RegExp(r'\d+').firstMatch(label);
  return int.tryParse(match?.group(0) ?? '') ?? 1;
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