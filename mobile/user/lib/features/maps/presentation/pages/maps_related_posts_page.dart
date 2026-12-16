import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';

class MapRelatedPostsPage extends StatelessWidget {
  const MapRelatedPostsPage({
    required this.posts,
    super.key,
  });

  final List<HomePreviewPostData> posts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: fixback.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                FixbackSizes.pagePadding,
                FixbackSizes.space2,
                FixbackSizes.pagePadding,
                FixbackSizes.space2,
              ),
              child: Row(
                children: [
                  Text(
                    'RELATED POSTS',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  AppIconActionButton(
                    key: const ValueKey('maps-related-posts-close'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close related posts',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                key: const ValueKey('maps-related-posts-list'),
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space2,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space8,
                ),
                itemCount: posts.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: FixbackSizes.space3),
                itemBuilder: (context, index) {
                  return MapRelatedPostCard(
                    key: ValueKey<String>(
                      'maps-related-post-card-${posts[index].username}',
                    ),
                    post: posts[index],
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

/// A compact report card that expands to reveal the report description
/// and media preview. This intentionally does not reuse the social feed card.
class MapRelatedPostCard extends StatefulWidget {
  const MapRelatedPostCard({
    required this.post,
    super.key,
  });

  final HomePreviewPostData post;

  @override
  State<MapRelatedPostCard> createState() => _MapRelatedPostCardState();
}

class _MapRelatedPostCardState extends State<MapRelatedPostCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final post = widget.post;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      child: InkWell(
        key: ValueKey<String>('maps-related-post-expand-${post.username}'),
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        onTap: () => setState(() => _isExpanded = !_isExpanded),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
            border: Border.all(color: fixback.borderSubtle),
          ),
          padding: const EdgeInsets.all(FixbackSizes.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AppUserAvatar(
                    size: 38,
                    backgroundColor: fixback.surfaceContainer,
                    child: Text(
                      post.authorInitials,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          post.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: FixbackSizes.space1),
                        Text(
                          post.title,
                          maxLines: _isExpanded ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.expand_more_rounded,
                      color: fixback.textSecondary,
                    ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: _isExpanded
                    ? Padding(
                        padding: const EdgeInsets.only(
                          top: FixbackSizes.space3,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              post.description,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: fixback.textSecondary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: FixbackSizes.space3),
                            _RelatedPostImagePreview(post: post),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RelatedPostImagePreview extends StatelessWidget {
  const _RelatedPostImagePreview({required this.post});

  final HomePreviewPostData post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                post.contextColor.withValues(alpha: 0.14),
                fixback.surfaceContainer,
                theme.colorScheme.primary.withValues(alpha: 0.06),
              ],
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.photo_outlined,
                  size: 30,
                  color: fixback.textSecondary.withValues(alpha: 0.8),
                ),
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  'Photo preview unavailable',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
