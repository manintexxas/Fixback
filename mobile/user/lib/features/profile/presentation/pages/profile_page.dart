import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';

/// Profile tab content displayed inside the existing AppShell.
///
/// This page intentionally does not create its own Scaffold or bottom
/// navigation. Profile values are injectable so the UI can later be connected
/// to the authenticated profile API without changing the layout.
class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    this.displayName = 'Nama Pengguna',
    this.username = '@username',
    this.levelLabel = 'Level —',
    this.postCount,
    this.locationCount,
    this.posts = const [],
    this.onSettingsTap,
    this.onLogoutTap,
    this.isLoggingOut = false,
  });

  final String displayName;
  final String username;
  final String? levelLabel;
  final int? postCount;
  final int? locationCount;
  final List<ProfilePost> posts;
  final VoidCallback? onSettingsTap;
  final VoidCallback? onLogoutTap;
  final bool isLoggingOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Column(
      children: [
        AppMenuHeader(
          key: const ValueKey('profile-header'),
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.pagePadding,
            0,
            FixbackSizes.space2,
            0,
          ),
          showBottomBorder: false,
          child: Row(
            children: [
              const Spacer(),
              IconButton(
                tooltip: 'Settings',
                onPressed:
                    onSettingsTap ??
                    () => _showNotConnected(context, 'Settings'),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space2,
              FixbackSizes.pagePadding,
              FixbackSizes.space8 +
                  FixbackSizes.space6 +
                  FixbackSizes.space7 +
                  MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildIdentity(context, theme, fixback),
                const SizedBox(height: FixbackSizes.space5),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space4),
                Row(
                  children: [
                    Expanded(
                      child: _ContributionCard(
                        icon: Icons.article_outlined,
                        label: 'Postingan',
                        value: postCount?.toString() ?? '—',
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space3),
                    Expanded(
                      child: _ContributionCard(
                        icon: Icons.location_on_outlined,
                        label: 'Lokasi',
                        value: locationCount?.toString() ?? '—',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space5),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space4),
                if (posts.isEmpty)
                  const _EmptyPostHistory()
                else
                  ...posts.map(
                    (post) => Padding(
                      padding: const EdgeInsets.only(
                        bottom: FixbackSizes.space3,
                      ),
                      child: _ProfilePostCard(post: post),
                    ),
                  ),
                const SizedBox(height: FixbackSizes.space5),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space4),
                _buildLogoutAction(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLogoutAction(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const ValueKey('profile-logout-button'),
        onPressed: isLoggingOut ? null : onLogoutTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          foregroundColor: theme.colorScheme.error,
          side: BorderSide(color: colors.borderSubtle),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          ),
          textStyle: FixbackTypography.labelLargeStyle.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.45,
          ),
        ),
        icon: isLoggingOut
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.logout_outlined),
        label: Text(isLoggingOut ? 'LOGGING OUT' : 'LOG OUT'),
      ),
    );
  }

  // Displays identity details without inventing verification or location data.
  Widget _buildIdentity(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    final initials = _initialsFromName(displayName);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AppUserAvatar(
          size: 84,
          backgroundColor: fixback.surfaceContainer,
          child: Text(
            initials,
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
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: FixbackSizes.space1),
              Text(
                username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
              if (levelLabel != null && levelLabel!.trim().isNotEmpty) ...[
                const SizedBox(height: FixbackSizes.space2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space1,
                  ),
                  key: const ValueKey('profile-level-badge'),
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

  // Gives unavailable actions visible feedback without pretending they work.
  void _showNotConnected(BuildContext context, String featureName) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$featureName belum tersedia.')));
  }
}

/// Minimal data model for a post preview on the Profile page.
/// Replace the preview values with the canonical Post feature data later.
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

class _ContributionCard extends StatelessWidget {
  const _ContributionCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(FixbackSizes.cardPadding),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      ),
      child: Row(
        children: [
          Icon(icon, size: 30, color: theme.colorScheme.primary),
          const SizedBox(width: FixbackSizes.space3),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPostHistory extends StatelessWidget {
  const _EmptyPostHistory();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 270),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space5,
        vertical: FixbackSizes.space7,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: fixback.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.post_add_outlined, size: 58, color: fixback.textSecondary),
          const SizedBox(height: FixbackSizes.space4),
          Text(
            'Kamu belum punya postingan',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            'Postingan yang kamu buat akan muncul di sini.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: fixback.textSecondary,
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
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: fixback.textSecondary),
        ),
      ],
    );
  }
}

// Creates a short avatar fallback without requiring an uploaded profile photo.
String _initialsFromName(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty);
  if (parts.isEmpty) return '?';

  final selected = parts
      .take(2)
      .map((part) => String.fromCharCode(part.runes.first));
  return selected.join().toUpperCase();
}
