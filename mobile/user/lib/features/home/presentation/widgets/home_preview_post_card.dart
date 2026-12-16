import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:share_plus/share_plus.dart';

class HomePreviewPostData {
  const HomePreviewPostData({
    required this.username,
    required this.authorInitials,
    required this.freshnessLabel,
    required this.locationLabel,
    required this.title,
    required this.description,
    required this.contributionLevel,
    required this.contextColor,
    required this.freshnessAge,
    required this.likeCount,
    required this.shareCount,
    required this.postCount,
    required this.locationCount,
  });

  final String username;
  final String authorInitials;
  final String freshnessLabel;
  final String locationLabel;
  final String title;
  final String description;
  final String contributionLevel;
  final Color contextColor;
  final Duration freshnessAge;
  final int likeCount;
  final int shareCount;

  double get freshnessStrength {
    final ageFraction = freshnessAge.inMinutes / (12 * 60);
    return (1 - ageFraction).clamp(0.2, 1.0).toDouble();
  }
  final int postCount;
  final int locationCount;
}

class HomePreviewPostCard extends StatefulWidget {
  const HomePreviewPostCard({
    required this.post,
    super.key,
  });

  final HomePreviewPostData post;

  @override
  State<HomePreviewPostCard> createState() => _HomePreviewPostCardState();
}

class _HomePreviewPostCardState extends State<HomePreviewPostCard> {
  final _commentController = TextEditingController();
  final _commentFocusNode = FocusNode();
  final _commentsKey = GlobalKey();
  final _commentInputKey = GlobalKey();

  bool _isLiked = false;
  late int _likeCount;

  final List<_PreviewComment> _comments = List<_PreviewComment>.generate(
    24,
    (index) {
      const authors = [
        ('rinasari', 'RS'),
        ('dimaspratama', 'DP'),
        ('alyanabila', 'AN'),
        ('johnm', 'JM'),
        ('sarahk', 'SK'),
        ('kevinr', 'KR'),
      ];
      const messages = [
        'Thanks for sharing this. I have noticed the same issue.',
        'This area needs attention, especially during busy hours.',
        'I passed by earlier today. The condition looks similar.',
        'Hope this can be reviewed soon. It affects pedestrians.',
        'Appreciate the clear location information.',
        'Please be careful when passing through this section.',
      ];
      final author = authors[index % authors.length];
      return _PreviewComment(
        author: author.$1,
        initials: author.$2,
        message: messages[index % messages.length],
        timeLabel: '${index + 1}m ago',
      );
    },
  );

  @override
  void initState() {
    super.initState();
    _likeCount = widget.post.likeCount;
  }

  @override
  void dispose() {
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  void _toggleLike() {
    setState(() {
      _isLiked = !_isLiked;
      _likeCount += _isLiked ? 1 : -1;
    });
  }

  Future<void> _openPostDetail({bool focusComments = false}) async {
    _commentFocusNode.unfocus();

    if (focusComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusCommentInput();
      });
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: _buildPostDetailPage,
      ),
    );

    if (mounted) _commentFocusNode.unfocus();
  }

  void _focusCommentInput() {
    final targetContext = _commentInputKey.currentContext;
    if (targetContext == null) return;

    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.25,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
    ).then((_) {
      if (mounted) _commentFocusNode.requestFocus();
    });
  }

  Widget _buildPostDetailPage(BuildContext detailContext) {
    final theme = Theme.of(detailContext);
    final fixback = FixbackColors.of(detailContext);

    return Scaffold(
      key: ValueKey<String>(
        'home-post-detail-screen-${widget.post.username}',
      ),
      backgroundColor: theme.colorScheme.surface,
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
                    'POST DETAIL',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  AppIconActionButton(
                    key: ValueKey<String>(
                      'home-post-detail-close-${widget.post.username}',
                    ),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close post detail',
                    onPressed: () => Navigator.of(detailContext).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey<String>(
                  'home-post-detail-scroll-${widget.post.username}',
                ),
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space2,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space8,
                ),
                child: _buildPostBody(
                  detailContext,
                  theme,
                  fixback,
                  isDetail: true,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostBody(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback, {
    required bool isDetail,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildAuthorHeader(context, theme, fixback),
        const SizedBox(height: FixbackSizes.space4),
        _buildPhoto(context, theme, fixback, isDetail: isDetail),
        const SizedBox(height: FixbackSizes.space4),
        _buildPostCopy(context, theme, fixback),
        const SizedBox(height: FixbackSizes.space4),
        Divider(color: fixback.borderSubtle, height: 1),
        const SizedBox(height: FixbackSizes.space3),
        _buildActions(isDetail: isDetail),
        if (isDetail) ...[
          const SizedBox(height: FixbackSizes.space4),
          Divider(color: fixback.borderSubtle, height: 1),
          const SizedBox(height: FixbackSizes.space4),
          _buildComments(context, theme, fixback),
        ],
      ],
    );
  }

  void _addComment(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;

    final comment = _PreviewComment(
      author: 'you',
      initials: 'YO',
      message: trimmed,
      timeLabel: 'Now',
    );

    setState(() {
      _comments.insert(0, comment);
      _commentController.clear();
    });
    _commentFocusNode.unfocus();

  }

  void _openCommentsViewer() {
    _commentFocusNode.unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(FixbackSizes.radiusXLarge),
        ),
      ),
      builder: (sheetContext) {
        return FractionallySizedBox(
          heightFactor: 0.86,
          child: _CommentsViewerSheet(
            initialComments: List<_PreviewComment>.of(_comments),
            postTitle: widget.post.title,
            onCommentAdded: (comment) {
              if (!mounted) return;
              setState(() => _comments.insert(0, comment));
            },
          ),
        );
      },
    );
  }

  Future<void> _sharePost() async {
    final renderObject = context.findRenderObject();
    final box = renderObject is RenderBox ? renderObject : null;

    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'FIXBACK: ${widget.post.title}',
          text:
              '${widget.post.title}\n\n'
              '${widget.post.description}\n\n'
              '${widget.post.locationLabel}\n\n'
              'Preview content from FIXBACK.',
          sharePositionOrigin: box != null && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open the share sheet.')),
      );
    }
  }

  void _showConnectFeedback() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connections are not available yet.'),
      ),
    );
  }

  void _showAuthorProfile() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(FixbackSizes.radiusXLarge),
        ),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final fixback = FixbackColors.of(sheetContext);

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space2,
              FixbackSizes.pagePadding,
              FixbackSizes.space5,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: AppIconActionButton(
                    key: ValueKey<String>(
                      'home-profile-close-${widget.post.username}',
                    ),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close profile preview',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ),
                const SizedBox(height: FixbackSizes.space2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AppUserAvatar(
                      size: 60,
                      backgroundColor: fixback.surfaceContainer,
                      child: Text(
                        widget.post.authorInitials,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.post.username,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: FixbackSizes.space2),
                          SizedBox(
                            height: 36,
                            child: OutlinedButton(
                              key: const ValueKey('home-profile-connect'),
                              onPressed: () {
                                Navigator.of(sheetContext).pop();
                                _showConnectFeedback();
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: FixbackSizes.space3,
                                ),
                                side: BorderSide(color: fixback.borderSubtle),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    FixbackSizes.radiusMedium,
                                  ),
                                ),
                                textStyle: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              child: const Text('Connect'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space2),
                    _ContributionLevelCard(
                      level: widget.post.contributionLevel,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space4),
                Row(
                  children: [
                    Expanded(
                      child: _ProfileContributionCard(
                        label: 'Posts',
                        count: widget.post.postCount.toString(),
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space3),
                    Expanded(
                      child: _ProfileContributionCard(
                        label: 'Locations',
                        count: widget.post.locationCount.toString(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space4),
                SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Full profile viewing is not connected yet.',
                          ),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusMedium,
                        ),
                      ),
                    ),
                    child: const Text('See Profile'),
                  ),
                ),
                const SizedBox(height: FixbackSizes.space2),
                Center(
                  child: Text(
                    'Preview profile data',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      key: ValueKey<String>('home-post-card-${widget.post.username}'),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.cardPadding),
        child: _buildPostBody(
          context,
          theme,
          fixback,
          isDetail: false,
        ),
      ),
    );
  }

  Widget _buildAuthorHeader(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        InkWell(
          onTap: _showAuthorProfile,
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          ),
          child: AppUserAvatar(
            size: 46,
            backgroundColor: fixback.surfaceContainer,
            child: Text(
              widget.post.authorInitials,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space3),
        Expanded(
          child: InkWell(
            onTap: _showAuthorProfile,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: FixbackSizes.space1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          widget.post.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: FixbackSizes.space1),
                      Text(
                        '·',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: fixback.textSecondary,
                        ),
                      ),
                      TextButton(
                        key: ValueKey<String>(
                          'home-post-connect-${widget.post.username}',
                        ),
                        onPressed: _showConnectFeedback,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(
                            horizontal: FixbackSizes.space1,
                            vertical: 0,
                          ),
                        ),
                        child: Text(
                          'Connect',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${widget.post.freshnessLabel} · ${widget.post.locationLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        _PostContextColorField(
          postUsername: widget.post.username,
          color: widget.post.contextColor,
          freshness: widget.post.freshnessStrength,
        ),
      ],
    );
  }

  Widget _buildPhoto(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback, {
    required bool isDetail,
  }) {
    return ClipRRect(
      key: ValueKey<String>('home-post-image-${widget.post.username}'),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: AspectRatio(
        aspectRatio: isDetail ? 16 / 9 : 4 / 3,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                theme.colorScheme.primary.withValues(alpha: 0.10),
                fixback.surfaceContainer,
                theme.colorScheme.primary.withValues(alpha: 0.05),
              ],
            ),
          ),
          child: Center(
            child: Icon(
              Icons.photo_outlined,
              size: 46,
              color: fixback.textSecondary.withValues(alpha: 0.75),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPostCopy(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.post.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: FixbackSizes.space2),
        Text(
          widget.post.description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  Widget _buildActions({required bool isDetail}) {
    final likeAction = _LikeIconAction(
      key: ValueKey<String>('home-post-like-button-${widget.post.username}'),
      postUsername: widget.post.username,
      isLiked: _isLiked,
      count: _likeCount,
      onTap: _toggleLike,
    );
    final commentAction = _PostIconAction(
      key: ValueKey<String>('home-post-comment-button-${widget.post.username}'),
      tooltip: 'Comment',
      count: _comments.length,
      icon: Icons.mode_comment_outlined,
      onTap: isDetail
          ? _focusCommentInput
          : () => _openPostDetail(focusComments: true),
    );
    final shareAction = _PostIconAction(
      key: ValueKey<String>('home-post-share-button-${widget.post.username}'),
      tooltip: 'Share',
      count: widget.post.shareCount,
      icon: Icons.ios_share_outlined,
      onTap: _sharePost,
    );

    if (isDetail) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [likeAction, commentAction, shareAction],
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 7,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [likeAction, commentAction, shareAction],
          ),
        ),
        Expanded(
          flex: 3,
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey<String>(
                'home-post-expand-button-${widget.post.username}',
              ),
              onPressed: () => _openPostDetail(),
              icon: const Icon(Icons.open_in_full_rounded, size: 16),
              label: const Text('Expand'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space2,
                  vertical: FixbackSizes.space2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildComments(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    final previewComments = _comments.take(3).toList();

    return Column(
      key: _commentsKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Comments',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: FixbackSizes.space3),
        _CommentComposer(
          key: _commentInputKey,
          inputKey: ValueKey<String>('home-post-comment-input-${widget.post.username}'),
          sendButtonKey: ValueKey<String>('home-post-send-comment-${widget.post.username}'),
          controller: _commentController,
          focusNode: _commentFocusNode,
          onSend: () => _addComment(_commentController.text),
        ),
        const SizedBox(height: FixbackSizes.space3),
        for (final comment in previewComments) ...[
          _CommentCard(comment: comment),
          const SizedBox(height: FixbackSizes.space2),
        ],
        if (_comments.length > 3)
          Align(
            alignment: Alignment.center,
            child: TextButton(
              key: ValueKey<String>('home-see-all-comments-${widget.post.username}'),
              onPressed: _openCommentsViewer,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
              ),
              child: const Text('See all comments'),
            ),
          ),
      ],
    );
  }
}

class _ContributionLevelCard extends StatelessWidget {
  const _ContributionLevelCard({
    required this.level,
    this.compact = false,
  });

  final String level;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      constraints: BoxConstraints(
        minWidth: compact ? 88 : 70,
        minHeight: compact ? 68 : 34,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: FixbackSizes.space2,
      ),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (compact)
            Text(
              'CONTRIBUTION',
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 8,
                color: fixback.textSecondary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          if (compact) const SizedBox(height: 2),
          Text(
            level,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _PostIconAction extends StatelessWidget {
  const _PostIconAction({
    super.key,
    required this.tooltip,
    required this.count,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final int count;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: '$tooltip, $count',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 19,
                    color: fixback.textSecondary,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Text(
                    count.toString(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LikeIconAction extends StatelessWidget {
  const _LikeIconAction({
    super.key,
    required this.postUsername,
    required this.isLiked,
    required this.count,
    required this.onTap,
  });

  final String postUsername;
  final bool isLiked;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final foreground = isLiked
        ? theme.colorScheme.primary
        : fixback.textSecondary;

    return Tooltip(
      message: isLiked ? 'Unlike' : 'Like',
      child: InkWell(
        key: ValueKey<String>('home-post-like-hit-target-$postUsername'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isLiked ? Icons.favorite_rounded : Icons.favorite_border,
                  size: 20,
                  color: foreground,
                ),
                const SizedBox(width: FixbackSizes.space1),
                Text(
                  count.toString(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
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

class _CommentComposer extends StatelessWidget {
  const _CommentComposer({
    super.key,
    this.inputKey,
    this.sendButtonKey,
    required this.controller,
    required this.focusNode,
    required this.onSend,
  });

  final Key? inputKey;
  final Key? sendButtonKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);
    final fieldBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: fixback.borderSubtle, width: 1.2),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: TextField(
              key: inputKey,
              controller: controller,
              focusNode: focusNode,
              minLines: 1,
              maxLines: 1,
              textAlignVertical: TextAlignVertical.center,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: 'Write a comment...',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: fixback.textSecondary,
                ),
                filled: true,
                fillColor: fixback.surfaceContainer,
                constraints: const BoxConstraints(minHeight: 48, maxHeight: 48),
                isDense: false,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space3,
                  vertical: FixbackSizes.space2,
                ),
                border: fieldBorder,
                enabledBorder: fieldBorder,
                focusedBorder: fieldBorder.copyWith(
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        SizedBox(
          width: 72,
          height: 48,
          child: FilledButton(
            key: sendButtonKey,
            onPressed: onSend,
            style: FilledButton.styleFrom(
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(borderRadius: radius),
            ),
            child: const Text('Send'),
          ),
        ),
      ],
    );
  }
}

class _CommentCard extends StatelessWidget {
  const _CommentCard({required this.comment});

  final _PreviewComment comment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.space3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppUserAvatar(
            size: 32,
            backgroundColor: fixback.surfaceContainer,
            child: Text(
              comment.initials,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: FixbackSizes.space2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        comment.author,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      comment.timeLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  comment.message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: fixback.textSecondary,
                    height: 1.35,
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

class _PostContextColorField extends StatelessWidget {
  const _PostContextColorField({
    required this.postUsername,
    required this.color,
    required this.freshness,
  });

  final String postUsername;
  final Color color;
  final double freshness;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);
    final visibleColor = Color.lerp(
      fixback.surfaceContainer,
      color,
      freshness,
    )!;

    return Semantics(
      label: 'Post context and freshness indicator',
      child: Container(
        key: ValueKey<String>(
          'home-post-context-indicator-${postUsername}',
        ),
        width: 52,
        height: 32,
        decoration: BoxDecoration(
          color: visibleColor,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          border: Border.all(
            color: visibleColor.withValues(alpha: 0.34),
          ),
        ),
      ),
    );
  }
}

class _ProfileContributionCard extends StatelessWidget {
  const _ProfileContributionCard({
    required this.label,
    required this.count,
  });

  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      padding: const EdgeInsets.all(FixbackSizes.space3),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            count,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentsViewerSheet extends StatefulWidget {
  const _CommentsViewerSheet({
    required this.initialComments,
    required this.postTitle,
    required this.onCommentAdded,
  });

  final List<_PreviewComment> initialComments;
  final String postTitle;
  final ValueChanged<_PreviewComment> onCommentAdded;

  @override
  State<_CommentsViewerSheet> createState() => _CommentsViewerSheetState();
}

class _CommentsViewerSheetState extends State<_CommentsViewerSheet> {
  static const int _pageSize = 20;

  late final ScrollController _scrollController;
  late final TextEditingController _commentController;
  late final FocusNode _commentFocusNode;
  late final List<_PreviewComment> _comments;

  int _visibleCount = _pageSize;
  bool _isLoadingMore = false;

  @override
  void initState() {
    super.initState();
    _comments = List<_PreviewComment>.of(widget.initialComments);
    _commentController = TextEditingController();
    _commentFocusNode = FocusNode();
    _scrollController = ScrollController()..addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || _isLoadingMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 120) {
      _loadNextPage();
    }
  }

  Future<void> _loadNextPage() async {
    if (_isLoadingMore || _visibleCount >= _comments.length) return;
    setState(() => _isLoadingMore = true);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() {
      final requestedCount = _visibleCount + _pageSize;
      _visibleCount = requestedCount > _comments.length
          ? _comments.length
          : requestedCount;
      _isLoadingMore = false;
    });
  }

  void _sendComment() {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;

    final comment = _PreviewComment(
      author: 'you',
      initials: 'YO',
      message: text,
      timeLabel: 'Now',
    );

    setState(() {
      _comments.insert(0, comment);
      _visibleCount += 1;
      _commentController.clear();
    });
    widget.onCommentAdded(comment);
    _commentFocusNode.unfocus();

  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        FixbackSizes.pagePadding,
        FixbackSizes.space2,
        FixbackSizes.pagePadding,
        FixbackSizes.space3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Comments',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              AppIconActionButton(
                key: const ValueKey('home-comments-close'),
                icon: Icons.close_rounded,
                tooltip: 'Close',
                semanticLabel: 'Close comments',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          Text(
            widget.postTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
          const SizedBox(height: FixbackSizes.space3),
          Divider(color: fixback.borderSubtle, height: 1),
          const SizedBox(height: FixbackSizes.space3),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('home-comments-list'),
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: _visibleCount + (_isLoadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _visibleCount) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: FixbackSizes.space4,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(
                    bottom: FixbackSizes.space2,
                  ),
                  child: _CommentCard(comment: _comments[index]),
                );
              },
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          _CommentComposer(
            inputKey: const ValueKey('home-comments-input'),
            controller: _commentController,
            focusNode: _commentFocusNode,
            onSend: _sendComment,
          ),
        ],
      ),
    );
  }
}

class _PreviewComment {
  const _PreviewComment({
    required this.author,
    required this.initials,
    required this.message,
    required this.timeLabel,
  });

  final String author;
  final String initials;
  final String message;
  final String timeLabel;
}
