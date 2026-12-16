import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:share_plus/share_plus.dart';

class HomePreviewPostCard extends StatefulWidget {
  const HomePreviewPostCard({super.key});

  @override
  State<HomePreviewPostCard> createState() => _HomePreviewPostCardState();
}

class _HomePreviewPostCardState extends State<HomePreviewPostCard> {
  final _commentController = TextEditingController();
  final _commentFocusNode = FocusNode();
  final _commentsKey = GlobalKey();

  bool _isExpanded = false;
  bool _isLiked = false;
  int _likeCount = 18;

  final List<_PreviewComment> _comments = [
    const _PreviewComment(
      author: 'Rina S.',
      message: 'Thanks for sharing this. I have noticed the same issue.',
      timeLabel: '1h ago',
      initials: 'RS',
    ),
  ];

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

  void _expandPost({bool focusComments = false}) {
    if (!_isExpanded) setState(() => _isExpanded = true);

    if (focusComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final targetContext = _commentsKey.currentContext;
        if (!mounted || targetContext == null) return;
        Scrollable.ensureVisible(
          targetContext,
          alignment: 0.12,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeInOut,
        );
        _commentFocusNode.requestFocus();
      });
    }
  }

  void _closePost() {
    _commentFocusNode.unfocus();
    setState(() => _isExpanded = false);
  }

  void _sendComment() {
    final message = _commentController.text.trim();
    if (message.isEmpty) return;

    setState(() {
      _comments.add(
        _PreviewComment(
          author: 'You',
          message: message,
          timeLabel: 'Now',
          initials: 'YO',
        ),
      );
      _commentController.clear();
    });
    _commentFocusNode.unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Preview only. This comment has not been saved.'),
      ),
    );
  }

  Future<void> _sharePost() async {
    final renderObject = context.findRenderObject();
    final box = renderObject is RenderBox ? renderObject : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'FIXBACK community post',
          text:
              'Damaged pedestrian walkway near the market\n\n'
              'Several paving blocks are loose and the path is difficult '
              'to use. Please take care when passing this area.\n\n'
              'North District · Sector 04\n\n'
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
                Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: fixback.surfaceContainer,
                      child: Text(
                        'MP',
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
                            'Maya Putri',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: FixbackSizes.space1),
                          Text(
                            '@mayaputri',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: fixback.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const _TrustLevelBadge(),
                  ],
                ),
                const SizedBox(height: FixbackSizes.space4),
                Row(
                  children: [
                    const Expanded(
                      child: _ProfileContributionPreview(
                        label: 'Posts',
                        count: '18',
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space3),
                    const Expanded(
                      child: _ProfileContributionPreview(
                        label: 'Locations',
                        count: '6',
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

    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: () => _expandPost(),
        child: Container(
          key: const ValueKey('home-post-card'),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
            border: Border.all(color: fixback.borderSubtle),
          ),
          child: Padding(
            padding: const EdgeInsets.all(FixbackSizes.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isExpanded) ...[
                  Row(
                    children: [
                      Text(
                        'POST DETAIL',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: fixback.textSecondary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const ValueKey('home-post-close-button'),
                        onPressed: _closePost,
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                ],
                _buildAuthorHeader(context, theme, fixback),
                const SizedBox(height: FixbackSizes.space3),
                _buildPhoto(context, theme, fixback),
                const SizedBox(height: FixbackSizes.space3),
                _buildPostCopy(context, theme, fixback),
                const SizedBox(height: FixbackSizes.space3),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space2),
                _buildActions(),
                if (_isExpanded) ...[
                  const SizedBox(height: FixbackSizes.space3),
                  Divider(color: fixback.borderSubtle, height: 1),
                  const SizedBox(height: FixbackSizes.space3),
                  _buildComments(context, theme, fixback),
                ],
              ],
            ),
          ),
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
      children: [
        InkWell(
          onTap: _showAuthorProfile,
          customBorder: const CircleBorder(),
          child: CircleAvatar(
            radius: 23,
            backgroundColor: fixback.surfaceContainer,
            child: Text(
              'MP',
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
              padding: const EdgeInsets.symmetric(vertical: FixbackSizes.space1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Maya Putri',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '@mayaputri',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '2h ago · North District · Sector 04',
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
        const _TrustLevelBadge(),
      ],
    );
  }

  Widget _buildPhoto(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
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
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.photo_outlined,
                    size: 54,
                    color: fixback.textSecondary.withValues(alpha: 0.75),
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  Text(
                    'Sample image preview',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space3,
                  vertical: FixbackSizes.space3,
                ),
                color: theme.colorScheme.scrim.withValues(alpha: 0.68),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: FixbackSizes.iconSmall,
                      color: theme.colorScheme.onPrimary,
                    ),
                    const SizedBox(width: FixbackSizes.space1),
                    Expanded(
                      child: Text(
                        'North District · Sector 04',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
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
          'Damaged pedestrian walkway near the market',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: FixbackSizes.space2),
        Text(
          'Several paving blocks are loose and the path is difficult to use. '
          'Please take care when passing this area.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
            height: 1.45,
          ),
        ),
        if (_isExpanded) ...[
          const SizedBox(height: FixbackSizes.space2),
          Text(
            'Preview content',
            style: theme.textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActions() {
    final actions = <Widget>[
      _PostActionButton(
        key: const ValueKey('home-post-like-button'),
        icon: _isLiked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
        label: _isLiked ? 'Unlike' : 'Like',
        count: _likeCount,
        active: _isLiked,
        onTap: _toggleLike,
      ),
      _PostActionButton(
        key: const ValueKey('home-post-comment-button'),
        icon: Icons.mode_comment_outlined,
        label: 'Comment',
        onTap: () => _expandPost(focusComments: true),
      ),
      _PostActionButton(
        key: const ValueKey('home-post-share-button'),
        icon: Icons.ios_share_outlined,
        label: 'Share',
        onTap: _sharePost,
      ),
    ];

    if (!_isExpanded) {
      actions.add(
        _PostActionButton(
          key: const ValueKey('home-post-expand-button'),
          icon: Icons.open_in_full_rounded,
          label: 'Expand',
          onTap: () => _expandPost(),
        ),
      );
    }

    return Row(
      children: [
        for (final action in actions) Expanded(child: action),
      ],
    );
  }

  Widget _buildComments(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return Column(
      key: _commentsKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Comments (' + _comments.length.toString() + ')',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: FixbackSizes.space3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('home-post-comment-input'),
                controller: _commentController,
                focusNode: _commentFocusNode,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendComment(),
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: 'Write a comment...',
                  hintStyle: theme.textTheme.bodySmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                  filled: true,
                  fillColor: fixback.surfaceContainer,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space3,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                    borderSide: BorderSide(color: theme.colorScheme.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: FixbackSizes.space2),
            SizedBox(
              height: 44,
              child: FilledButton(
                key: const ValueKey('home-post-send-comment'),
                onPressed: _sendComment,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space3),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                  ),
                ),
                child: const Text('Send'),
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space3),
        for (final comment in _comments) ...[
          _CommentRow(comment: comment),
          const SizedBox(height: FixbackSizes.space3),
        ],
        Text(
          'Preview only. Likes and comments are not saved.',
          style: theme.textTheme.labelSmall?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _TrustLevelBadge extends StatelessWidget {
  const _TrustLevelBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: FixbackSizes.space1,
      ),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Text(
        'Default',
        style: theme.textTheme.labelSmall?.copyWith(
          color: fixback.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PostActionButton extends StatelessWidget {
  const _PostActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int? count;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final foreground = active ? theme.colorScheme.primary : fixback.textSecondary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space1,
            vertical: FixbackSizes.space2,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: foreground),
                const SizedBox(width: FixbackSizes.space1),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: FixbackSizes.space1),
                  Text(
                    count.toString(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.comment});
  final _PreviewComment comment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: fixback.surfaceContainer,
          child: Text(
            comment.initials,
            style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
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
                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    comment.timeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(color: fixback.textSecondary),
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
    );
  }
}

class _ProfileContributionPreview extends StatelessWidget {
  const _ProfileContributionPreview({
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
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: fixback.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _PreviewComment {
  const _PreviewComment({
    required this.author,
    required this.message,
    required this.timeLabel,
    required this.initials,
  });

  final String author;
  final String message;
  final String timeLabel;
  final String initials;
}
