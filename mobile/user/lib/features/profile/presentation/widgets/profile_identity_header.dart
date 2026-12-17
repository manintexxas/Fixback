import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/experience/data/experience_snapshot.dart';

/// Short identity titles are shared by each ten-level progression tier.
const List<String> _profileLevelTitles = [
  'Newcomer',
  'The Rookie',
  'Explorer',
  'Pathfinder',
  'Contributor',
  'Advocate',
  'Guardian',
  'Vanguard',
  'Trailblazer',
  'Icon',
];

String _profileTitleForLevel(int level) {
  final normalizedLevel = FixbackLevelBadgeTokens.normalizeLevel(level);
  final tier = FixbackLevelBadgeTokens.tierForLevel(normalizedLevel);
  return _profileLevelTitles[tier - 1];
}

/// Shared Bento identity header for the account Profile and Profile Seen.
/// The avatar remains outside the outer identity border. Only the owner's
/// Profile receives private EXP progress; other-user previews show Level only.
class ProfileIdentityHeader extends StatelessWidget {
  const ProfileIdentityHeader({
    required this.avatar,
    required this.username,
    required this.locationLabel,
    required this.isOwner,
    this.level,
    this.levelLabel,
    this.experience,
    super.key,
  });

  final Widget avatar;
  final String username;
  final String locationLabel;
  final bool isOwner;
  final int? level;
  final String? levelLabel;
  final ExperienceSnapshot? experience;

  int? get _resolvedLevel {
    if (level != null) return level!.clamp(1, 100).toInt();
    final match = RegExp(r'\d+').firstMatch(levelLabel ?? '');
    final parsed = int.tryParse(match?.group(0) ?? '');
    return parsed == null ? null : parsed.clamp(1, 100).toInt();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final normalizedUsername =
        username.trim().replaceFirst(RegExp(r'^@'), '');
    final canUseHandle = normalizedUsername.isNotEmpty &&
        !normalizedUsername.contains(RegExp(r'\s'));

    final outerSurface = Color.lerp(
      theme.colorScheme.surface,
      colors.surfaceContainer,
      theme.brightness == Brightness.dark ? 0.42 : 0.30,
    )!;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        avatar,
        const SizedBox(width: FixbackSizes.space3),
        Expanded(
          child: Container(
            key: const ValueKey('profile-identity-outer-border'),
            constraints: isOwner
                ? null
                : const BoxConstraints(minHeight: 84),
            padding: EdgeInsets.all(
              isOwner ? FixbackSizes.space3 : FixbackSizes.space2,
            ),
            decoration: BoxDecoration(
              color: outerSurface,
              borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
              border: Border.all(
                color: colors.borderSubtle.withValues(
                  alpha: isOwner ? 1 : 0.72,
                ),
                width: isOwner ? 1 : 0.8,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            if (canUseHandle)
                              TextSpan(
                                text: '@',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: Color.lerp(
                                    colors.textSecondary,
                                    theme.colorScheme.primary,
                                    0.52,
                                  ),
                                  fontSize: isOwner ? 14 : 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            TextSpan(
                              text: normalizedUsername.isEmpty
                                  ? 'Username'
                                  : normalizedUsername,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontSize: isOwner ? 14 : 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const TextSpan(text: '  ·  '),
                            TextSpan(
                              text: _resolvedLevel == null
                                  ? 'Level unavailable'
                                  : _profileTitleForLevel(_resolvedLevel!),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: _resolvedLevel == null
                                    ? colors.textSecondary
                                    : FixbackLevelBadgeTokens.accentColor(
                                        _resolvedLevel!,
                                        theme.brightness,
                                      ),
                                fontSize: isOwner ? 10 : 9,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                        key: const ValueKey('profile-identity-username'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(
                        height: isOwner
                            ? FixbackSizes.space2
                            : FixbackSizes.space1,
                      ),
                      Container(
                        height: isOwner ? 34 : 30,
                        padding: const EdgeInsets.symmetric(
                          horizontal: FixbackSizes.space2,
                        ),
                        decoration: BoxDecoration(
                          color: Color.lerp(
                            theme.colorScheme.surface,
                            colors.surfaceContainer,
                            theme.brightness == Brightness.dark ? 0.46 : 0.62,
                          ),
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusMedium,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(width: FixbackSizes.space1),
                            Expanded(
                              child: Text(
                                locationLabel.trim().isEmpty
                                    ? 'Unset'
                                    : locationLabel,
                                key: const ValueKey('profile-identity-location'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.textSecondary,
                                  fontSize: isOwner ? 11 : 10,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: isOwner
                      ? FixbackSizes.space2
                      : FixbackSizes.space1,
                ),
                ProfileLevelPanel(
                  level: _resolvedLevel ?? 1,
                  isAvailable: _resolvedLevel != null,
                  compact: !isOwner,
                  showProgress: isOwner && experience != null && _resolvedLevel != null,
                  totalEXP: experience?.totalExp ?? 0,
                  progressEXP: experience?.progressExp ?? 0,
                  requiredEXP: experience?.requiredExp ?? 10,
                  nextLevelTotalEXP: experience?.nextLevelTotalExp ?? 10,
                  recentReward: experience?.recentReward,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Tier-coloured inner Bento module. Public Profile Seen uses the compact
/// Level-only state, while the account owner sees EXP and the reward segment.
class ProfileLevelPanel extends StatefulWidget {
  const ProfileLevelPanel({
    required this.level,
    this.isAvailable = true,
    required this.compact,
    required this.showProgress,
    this.totalEXP = 0,
    this.progressEXP = 0,
    this.requiredEXP = 10,
    this.nextLevelTotalEXP = 10,
    this.recentReward,
    super.key,
  });

  final int level;
  final bool isAvailable;
  final bool compact;
  final bool showProgress;
  final int totalEXP;
  final int progressEXP;
  final int requiredEXP;
  final int nextLevelTotalEXP;
  final RecentExperienceReward? recentReward;

  @override
  State<ProfileLevelPanel> createState() => _ProfileLevelPanelState();
}

class _ProfileLevelPanelState extends State<ProfileLevelPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rewardController;
  double _rewardBaseProgress = 0;
  double _rewardSegment = 0;

  @override
  void initState() {
    super.initState();
    _rewardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    )..value = 1;
  }

  @override
  void didUpdateWidget(covariant ProfileLevelPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.showProgress ||
        !oldWidget.showProgress ||
        oldWidget.totalEXP == widget.totalEXP ||
        widget.totalEXP <= oldWidget.totalEXP) {
      return;
    }

    final previousRewardAt = oldWidget.recentReward?.createdAt;
    final latestRewardAt = widget.recentReward?.createdAt;
    final receivedNewReward = latestRewardAt != null &&
        (previousRewardAt == null || latestRewardAt.isAfter(previousRewardAt));

    if (receivedNewReward && widget.nextLevelTotalEXP > 0) {
      // The visible bar follows the cumulative ratio shown below it:
      // total EXP / total EXP required for the next Level.
      final totalGain = math.max(
        0,
        widget.totalEXP - oldWidget.totalEXP,
      );
      final rewardAmount = math.min(
        totalGain,
        widget.recentReward!.rewardExp,
      );
      _rewardBaseProgress = oldWidget.totalEXP.toDouble();
      _rewardSegment = rewardAmount.toDouble();

      if (_rewardSegment > 0) {
        if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
          _rewardController.value = 1;
        } else {
          _rewardController.forward(from: 0);
        }
        return;
      }
    }

    _rewardSegment = 0;
    _rewardController.value = 1;
  }

  @override
  void dispose() {
    _rewardController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = widget.level.clamp(1, 100).toInt();
    final levelFill = widget.isAvailable
        ? FixbackLevelBadgeTokens.backgroundColor(level, theme.brightness)
        : colors.surfaceContainer;
    final levelAccent = widget.isAvailable
        ? FixbackLevelBadgeTokens.accentColor(level, theme.brightness)
        : colors.textSecondary;
    final levelForeground = FixbackLevelBadgeTokens.foregroundColor(
      theme.brightness,
    );
    final colors = FixbackColors.of(context);
    // Keep the panel surface subdued. Tier identity comes from the accent
    // outline, text, and progress fill rather than a saturated panel fill.
    final panelSurface = Color.lerp(
      theme.colorScheme.surface,
      levelFill,
      theme.brightness == Brightness.dark ? 0.18 : 0.12,
    )!;

    return Container(
      key: const ValueKey('profile-level-inner-border'),
      width: widget.compact ? 56 : 92,
      height: widget.compact ? 64 : null,
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact
            ? FixbackSizes.space1
            : FixbackSizes.space2,
        vertical: FixbackSizes.space1,
      ),
      decoration: BoxDecoration(
        color: panelSurface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: levelAccent, width: 0.9),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'LEVEL',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: levelAccent,
              fontSize: widget.compact ? 7.5 : 8,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            widget.isAvailable ? level.toString() : '—',
            key: const ValueKey('profile-level-number'),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: levelAccent,
              fontWeight: FontWeight.w700,
              fontSize: widget.showProgress ? 19 : 17,
              height: 1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (widget.showProgress) ...[
            const SizedBox(height: FixbackSizes.space1),
            _buildProgressBar(
              context,
              // Use the approved tier background token for the filled
              // progress. Reward uses a restrained foreground blend from
              // the same token family, matching the light/dark palette.
              baseColor: levelFill,
              rewardColor: Color.lerp(levelFill, levelForeground, 0.16)!,
              emptyColor: colors.borderSubtle.withValues(alpha: 0.56),
            ),
            const SizedBox(height: FixbackSizes.space1),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${widget.totalEXP} EXP / ${widget.nextLevelTotalEXP}',
                key: const ValueKey('profile-level-exp-total'),
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: levelAccent.withValues(alpha: 0.9),
                  fontSize: 7.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProgressBar(
    BuildContext context, {
    required Color baseColor,
    required Color rewardColor,
    required Color emptyColor,
  }) {
    final nextLevelTarget =
        math.max(1, widget.nextLevelTotalEXP).toDouble();
    final totalProgress =
        widget.totalEXP.clamp(0, widget.nextLevelTotalEXP).toDouble();

    return AnimatedBuilder(
      animation: _rewardController,
      builder: (context, child) {
        final rewardIsActive =
            _rewardSegment > 0 && _rewardController.value < 1;
        final baseProgress =
            rewardIsActive ? _rewardBaseProgress : totalProgress;
        final rewardProgress = rewardIsActive
            ? _rewardSegment *
                Curves.easeOutCubic.transform(_rewardController.value)
            : 0.0;
        final baseFraction =
            (baseProgress / nextLevelTarget).clamp(0.0, 1.0).toDouble();
        final rewardFraction = (rewardProgress / nextLevelTarget)
            .clamp(0.0, 1.0 - baseFraction)
            .toDouble();

        return Semantics(
          label:
              'Level ${widget.level} progress, ${widget.totalEXP} of ${widget.nextLevelTotalEXP} total EXP',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
            child: SizedBox(
              key: const ValueKey('profile-level-progress-bar'),
              height: 6,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        key: const ValueKey('profile-level-progress-track'),
                        color: emptyColor,
                      ),
                      if (baseFraction > 0)
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: width * baseFraction,
                          child: ColoredBox(
                            key: const ValueKey('profile-level-progress-base-segment'),
                            color: baseColor,
                          ),
                        ),
                      if (rewardFraction > 0)
                        Positioned(
                          left: width * baseFraction,
                          top: 0,
                          bottom: 0,
                          width: width * rewardFraction,
                          child: ColoredBox(
                            key: const ValueKey('profile-level-progress-reward-segment'),
                            color: rewardColor,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
