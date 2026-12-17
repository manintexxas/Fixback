import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:share_plus/share_plus.dart';

import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/home/presentation/widgets/home_profile_motion.dart';
import 'package:user/features/social/data/social_api.dart';
import 'package:user/features/social/data/social_models.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

typedef HomePostExpandCallback = void Function(
  HomePreviewPostData post, {
  bool focusComments,
  Rect? sourceRect,
});


class HomePreviewPostCard extends StatefulWidget {
  const HomePreviewPostCard({
    required this.post,
    this.onOpenProfile,
    this.socialApi,
    this.onExpandPost,
    this.cardContentOpacity = 1,
    super.key,
  }) : onBackDetail = null,
       onCloseDetail = null,
       focusCommentsOnOpen = false,
       animateContainerTransform = false,
       _isDetailRoute = false,
       _animateContainerTransform = false,
       _focusCommentsOnOpen = false;

  const HomePreviewPostCard.detail({
    required this.post,
    this.onOpenProfile,
    this.socialApi,
    this.onBackDetail,
    this.onCloseDetail,
    this.focusCommentsOnOpen = false,
    this.animateContainerTransform = false,
    super.key,
  }) : _isDetailRoute = true,
       _animateContainerTransform = animateContainerTransform,
       _focusCommentsOnOpen = focusCommentsOnOpen,
       cardContentOpacity = 1,
       onExpandPost = null;

  final HomePreviewPostData post;
  final ValueChanged<HomeProfilePreviewData>? onOpenProfile;
  final SocialApi? socialApi;
  final HomePostExpandCallback? onExpandPost;
  final VoidCallback? onBackDetail;
  final VoidCallback? onCloseDetail;
  final bool focusCommentsOnOpen;
  final bool animateContainerTransform;
  final double cardContentOpacity;
  final bool _isDetailRoute;
  final bool _animateContainerTransform;
  final bool _focusCommentsOnOpen;

  @override
  State<HomePreviewPostCard> createState() => _HomePreviewPostCardState();
}

class _HomePreviewPostCardState extends State<HomePreviewPostCard> {
  final _commentController = TextEditingController();
  final _commentFocusNode = FocusNode();
  final _commentsKey = GlobalKey();
  final _commentInputKey = GlobalKey();

  bool _isLiked = false;
  final bool _isCardContentHidden = false;
  final bool _isDetailContentHidden = false;
  bool _didFocusInitialComments = false;
  bool _isActionBusy = false;
  bool _isConnectionBusy = false;
  String _connectionState = 'NONE';
  late int _likeCount;
  late int _commentCount;
  late int _shareCount;

  final List<_PreviewComment> _comments = <_PreviewComment>[];

  @override
  void initState() {
    super.initState();
    _likeCount = widget.post.likeCount;
    _commentCount = widget.post.isLivePost ? 0 : _comments.length;
    _shareCount = widget.post.shareCount;
    if (widget.post.isLivePost && widget.socialApi != null) {
      _comments.clear();
      unawaited(_loadSocialInteractions());
      if (widget._isDetailRoute) unawaited(_loadSocialComments());
    }
  }

  Future<void> _loadSocialInteractions() async {
    final api = widget.socialApi;
    final postID = widget.post.id;
    if (api == null || postID == null || postID.isEmpty) return;
    try {
      final result = await api.loadInteractions(postID);
      if (!mounted) return;
      setState(() {
        _isLiked = result.liked;
        _likeCount = result.likeCount;
        _commentCount = result.commentCount;
        _shareCount = result.shareCount;
      });
    } catch (_) {
      if (!mounted) return;
      _showSocialError('Post interactions could not be loaded.');
    }
  }

  Future<void> _loadSocialComments() async {
    final api = widget.socialApi;
    final postID = widget.post.id;
    if (api == null || postID == null || postID.isEmpty) return;
    try {
      final result = await api.loadComments(postID);
      if (!mounted) return;
      setState(() {
        _comments
          ..clear()
          ..addAll(result.map(_toPreviewComment));
        _commentCount = result.length;
      });
    } catch (_) {
      if (!mounted) return;
      _showSocialError('Comments could not be loaded.');
    }
  }

  _PreviewComment _toPreviewComment(SocialComment comment) {
    return _PreviewComment(
      author: comment.authorUsername,
      initials: comment.authorInitials,
      message: comment.message,
      timeLabel: _relativeCommentTime(comment.createdAt),
    );
  }

  String _relativeCommentTime(DateTime createdAt) {
    final age = DateTime.now().difference(createdAt);
    if (age.inMinutes < 1) return 'Now';
    if (age.inHours < 1) return '${age.inMinutes}m ago';
    if (age.inDays < 1) return '${age.inHours}h ago';
    return '${age.inDays}d ago';
  }

  void _showSocialError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget._isDetailRoute ||
        !widget._focusCommentsOnOpen ||
        _didFocusInitialComments) {
      return;
    }
    _didFocusInitialComments = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusCommentInput();
    });
  }

  @override
  void dispose() {
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  Future<void> _toggleLike() async {
    final api = widget.socialApi;
    final postID = widget.post.id;
    if (api == null || postID == null || postID.isEmpty) {
      if (widget.post.isLivePost) {
        _showSocialError('Post interactions are not available in this feed mode.');
        return;
      }
      setState(() {
        _isLiked = !_isLiked;
        _likeCount += _isLiked ? 1 : -1;
      });
      return;
    }
    if (_isActionBusy) return;
    final nextLiked = !_isLiked;
    setState(() => _isActionBusy = true);
    try {
      final result = await api.setLiked(postID, nextLiked);
      if (!mounted) return;
      setState(() {
        _isLiked = result.liked;
        _likeCount = result.likeCount;
        _commentCount = result.commentCount;
        _shareCount = result.shareCount;
      });
    } catch (_) {
      _showSocialError('Like could not be updated. Please try again.');
    } finally {
      if (mounted) setState(() => _isActionBusy = false);
    }
  }

  String get _containerTransformTag => widget.post.transitionTag;

  Future<void> _openPostDetail({bool focusComments = false}) async {
    _commentFocusNode.unfocus();
    final onExpandPost = widget.onExpandPost;

    if (onExpandPost != null && !widget._isDetailRoute) {
      final renderObject = context.findRenderObject();
      final sourceRect = renderObject is RenderBox && renderObject.hasSize
          ? renderObject.localToGlobal(Offset.zero) & renderObject.size
          : null;
      onExpandPost(
        widget.post,
        focusComments: focusComments,
        sourceRect: sourceRect,
      );
      return;
    }

    await Navigator.of(context, rootNavigator: true).push<void>(
      HomePostContainerTransformRoute<void>(
        settings: RouteSettings(
          name: '/home/post/${widget.post.username}',
        ),
        builder: (_) => HomePreviewPostCard.detail(
          post: widget.post,
          animateContainerTransform: true,
          focusCommentsOnOpen: focusComments,
        ),
      ),
    );

    if (mounted) _commentFocusNode.unfocus();
  }

  Future<void> _openProfile(HomeProfilePreviewData profile) async {
    final callback = widget.onOpenProfile;
    if (callback != null) {
      callback(profile);
      return;
    }
    await showHomeUserProfileBottomSheet(context: context, profile: profile);
  }

  Future<void> _openProfileByUsername(String username, String fallbackInitials) async {
    if (username.trim().isEmpty || username == 'you') return;

    var profile = HomeProfilePreviewData(
      username: username,
      initials: fallbackInitials,
      locationLabel: 'Location not set',
      levelLabel: 'Level —',
      statistics: const ProfileStatistics.unavailable(),
    );
    final api = widget.socialApi;
    if (api != null) {
      try {
        profile = (await api.loadProfile(username)).toHomeProfilePreview(
          fallbackInitials: fallbackInitials,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Profile information is unavailable.')),
          );
        }
      }
    }
    if (!mounted) return;
    await _openProfile(profile);
  }

  void _showAuthorProfile() {
    unawaited(_openProfileByUsername(
      widget.post.username,
      widget.post.authorInitials,
    ));
  }

  void _showCommentProfile(_PreviewComment comment) {
    unawaited(_openProfileByUsername(comment.author, comment.initials));
  }

  void _handleDetailBack() {
    final callback = widget.onBackDetail;
    if (callback != null) {
      callback();
    } else {
      Navigator.of(context, rootNavigator: true).maybePop();
    }
  }

  void _handleDetailClose() {
    final callback = widget.onCloseDetail;
    if (callback != null) {
      callback();
    } else {
      Navigator.of(context, rootNavigator: true).maybePop();
    }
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
    final routeAnimation = ModalRoute.of(detailContext)?.animation;
    final Animation<double> detailContentOpacity;

    if (widget._animateContainerTransform && routeAnimation != null) {
      detailContentOpacity = CurvedAnimation(
        parent: routeAnimation,
        curve: const Interval(0.72, 1, curve: Curves.easeOutCubic),
        reverseCurve: const Interval(0.72, 1, curve: Curves.easeInCubic),
      );
    } else {
      detailContentOpacity = const AlwaysStoppedAnimation<double>(1);
    }

    Widget page = AnimatedOpacity(
      opacity: _isDetailContentHidden ? 0 : 1,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInCubic,
      child: Scaffold(
        key: ValueKey<String>(
          'home-post-detail-screen-${widget.post.username}',
        ),
        backgroundColor: Colors.transparent,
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
                      onPressed: _handleDetailClose,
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
      ),
    );

    if (widget._animateContainerTransform) {
      page = ContainerTransformSurface(
        key: ValueKey<String>(
          'home-post-detail-screen-${widget.post.username}',
        ),
        tag: _containerTransformTag,
        expanded: true,
        child: FadeTransition(
          opacity: detailContentOpacity,
          child: page,
        ),
      );
    }

    if (widget.onBackDetail == null) {
      page = PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _handleDetailBack();
        },
        child: page,
      );
    }

    return page;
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
        const SizedBox(height: FixbackSizes.space3),
        _buildPostHeadline(theme),
        const SizedBox(height: FixbackSizes.space3),
        _buildPhoto(context, theme, fixback),
        const SizedBox(height: FixbackSizes.space3),
        _buildPostSummary(theme, fixback),
        const SizedBox(height: FixbackSizes.space3),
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

  Future<void> _addComment(String message) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty || _isActionBusy) return;
    final api = widget.socialApi;
    final postID = widget.post.id;
    if (widget.post.isLivePost && api == null) {
      _showSocialError('Comments are not available in this feed mode.');
      return;
    }
    if (api != null && postID != null && postID.isNotEmpty) {
      setState(() => _isActionBusy = true);
      try {
        final created = await api.addComment(postID, trimmed);
        if (!mounted) return;
        setState(() {
          _comments.insert(0, _toPreviewComment(created));
          _commentCount += 1;
          _commentController.clear();
        });
      } catch (_) {
        _showSocialError('Comment could not be sent. Please try again.');
      } finally {
        if (mounted) setState(() => _isActionBusy = false);
      }
    } else {
      final comment = _PreviewComment(
        author: 'you',
        initials: 'YO',
        message: trimmed,
        timeLabel: 'Now',
      );
      setState(() {
        _comments.insert(0, comment);
        _commentCount = _comments.length;
        _commentController.clear();
      });
    }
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
              if (widget.socialApi != null && widget.post.isLivePost) {
                unawaited(_addComment(comment.message));
              } else {
                setState(() {
                  _comments.insert(0, comment);
                  _commentCount = _comments.length;
                });
              }
            },
            onOpenProfile: (username) => unawaited(
              _openProfileByUsername(username, '?'),
            ),
          ),
        );
      },
    );
  }

  Future<void> _sharePost() async {
    final renderObject = context.findRenderObject();
    final box = renderObject is RenderBox ? renderObject : null;

    try {
      final shareResult = await SharePlus.instance.share(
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
      final api = widget.socialApi;
      final postID = widget.post.id;
      if (shareResult.status == ShareResultStatus.success &&
          api != null && postID != null && postID.isNotEmpty) {
        final result = await api.recordShare(postID);
        if (!mounted) return;
        setState(() => _shareCount = result.shareCount);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to complete the share action.')),
      );
    }
  }

  Future<void> _connectPostAuthor() async {
    final api = widget.socialApi;
    if (api == null) {
      _showSocialError('Connections are not available in this feed mode.');
      return;
    }
    if (_isConnectionBusy || _connectionState == 'SELF' ||
        _connectionState == 'OUTGOING_PENDING') return;
    setState(() => _isConnectionBusy = true);
    try {
      final state = await api.requestConnection(widget.post.username);
      if (!mounted) return;
      setState(() => _connectionState = state);
      _showSocialError('Connection request sent.');
    } catch (_) {
      _showSocialError('Connection request could not be sent.');
    } finally {
      if (mounted) setState(() => _isConnectionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget._isDetailRoute) {
      return _buildPostDetailPage(context);
    }

    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 390),
      child: ContainerTransformSurface(
        key: ValueKey<String>('home-post-card-${widget.post.username}'),
        tag: _containerTransformTag,
        expanded: false,
        child: Opacity(
          opacity: widget.cardContentOpacity,
          child: AnimatedOpacity(
            opacity: _isCardContentHidden ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInCubic,
            child: Padding(
              padding: const EdgeInsets.all(FixbackSizes.cardPadding),
              child: _buildPostBody(
                context,
                theme,
                fixback,
                isDetail: false,
              ),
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
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        InkWell(
          onTap: _showAuthorProfile,
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          ),
          child: AppUserAvatar(
            size: 36,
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
                        onPressed: widget.socialApi == null || _isConnectionBusy ||
                            _connectionState == 'SELF' ||
                            _connectionState == 'OUTGOING_PENDING'
                            ? null
                            : () => unawaited(_connectPostAuthor()),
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
                          _connectionState == 'SELF' ? 'You' : (_connectionState == 'OUTGOING_PENDING' ? 'Requested' : 'Connect'),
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
        _PostContextColorField(post: widget.post),
      ],
    );
  }

  Widget _buildPhoto(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return ClipRRect(
      key: ValueKey<String>(
        'home-post-image-${widget.post.id ?? widget.post.username}',
      ),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fixback.surfaceContainer,
            border: Border.all(color: fixback.borderSubtle),
          ),
          child: widget.post.imageBytes == null
              ? Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                      border: Border.all(color: fixback.borderSubtle),
                    ),
                    child: Icon(
                      Icons.photo_outlined,
                      size: 26,
                      color: fixback.textSecondary.withValues(alpha: 0.8),
                    ),
                  ),
                )
              : Image.memory(
                  widget.post.imageBytes!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stackTrace) => ColoredBox(
                    color: fixback.surfaceContainer,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: fixback.textSecondary,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildPostHeadline(ThemeData theme) {
    return Text(
      widget.post.title,
      style: theme.textTheme.titleMedium?.copyWith(
        fontSize: 17,
        height: 1.2,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildPostSummary(ThemeData theme, FixbackColors fixback) {
    return Text(
      widget.post.description,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: fixback.textSecondary,
        height: 1.45,
      ),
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
      count: widget.post.isLivePost ? _commentCount : _comments.length,
      icon: Icons.mode_comment_outlined,
      onTap: widget.post.isLivePost && widget.socialApi == null
          ? () => _showSocialError('Comments are not available in this feed mode.')
          : isDetail
              ? _focusCommentInput
              : () => _openPostDetail(focusComments: true),
    );
    final shareAction = _PostIconAction(
      key: ValueKey<String>('home-post-share-button-${widget.post.username}'),
      tooltip: 'Share',
      count: _shareCount,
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
    if (widget.post.isLivePost && widget.socialApi == null) return const SizedBox.shrink();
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
          onSend: () => unawaited(_addComment(_commentController.text)),
        ),
        const SizedBox(height: FixbackSizes.space3),
        if (_comments.isEmpty)
          const Text(
            'No comments yet',
            key: ValueKey<String>('home-post-comments-empty'),
            textAlign: TextAlign.center,
          )
        else
        for (final comment in previewComments) ...[
          _CommentCard(
            comment: comment,
            onProfileTap: () => _showCommentProfile(comment),
          ),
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


Future<void> openHomePreviewPostDetail(
  BuildContext context,
  HomePreviewPostData post,
) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => HomePreviewPostCard.detail(post: post),
    ),
  );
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
  const _CommentCard({
    required this.comment,
    this.onProfileTap,
  });

  final _PreviewComment comment;
  final VoidCallback? onProfileTap;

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
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey<String>('home-comment-avatar-${comment.author}'),
              onTap: onProfileTap,
              borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              child: AppUserAvatar(
                size: 32,
                backgroundColor: fixback.surfaceContainer,
                child: Text(
                  comment.initials,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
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
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          key: ValueKey<String>(
                            'home-comment-username-${comment.author}',
                          ),
                          onTap: onProfileTap,
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusSmall,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1,
                              vertical: 2,
                            ),
                            child: Text(
                              comment.author,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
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
  const _PostContextColorField({required this.post});

  final HomePreviewPostData post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final categoryColor = post.contextColorRole.resolve(
      theme.colorScheme,
      fixback,
    );
    final baseHsl = HSLColor.fromColor(categoryColor);
    final iconColor = baseHsl
        .withSaturation(baseHsl.saturation * post.freshnessSaturation)
        .toColor();
    final isFixed = post.status == HomePostStatus.fixed;
    final isConfirmed = post.status == HomePostStatus.confirmed;
    final borderColor = isFixed
        ? fixback.success
        : isConfirmed
        ? fixback.warning
        : fixback.borderSubtle;
    final statusLabel = post.status.label;

    return Tooltip(
      message: '${post.categoryLabel} · $statusLabel',
      child: Semantics(
        label: '${post.categoryLabel}, $statusLabel',
        child: SizedBox(
          key: ValueKey<String>(
            'home-post-context-indicator-${post.username}',
          ),
          width: 38,
          height: 38,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Material(
                  color: categoryColor.withValues(
                    alpha: 0.10 * post.freshnessSaturation + 0.03,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusMedium,
                    ),
                    side: BorderSide(
                      color: borderColor,
                      width: isFixed || isConfirmed ? 1.6 : 1,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      post.markerIcon,
                      size: 21,
                      color: post.status == HomePostStatus.archived
                          ? fixback.textSecondary
                          : iconColor,
                    ),
                  ),
                ),
              ),
              if (isFixed)
                Positioned(
                  top: -3,
                  right: -3,
                  child: Container(
                    width: 15,
                    height: 15,
                    decoration: BoxDecoration(
                      color: fixback.success,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: theme.colorScheme.surface,
                        width: 1.2,
                      ),
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 10,
                      color: theme.colorScheme.surface,
                    ),
                  ),
                ),
              if (isConfirmed)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: fixback.warning,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.colorScheme.surface,
                        width: 1,
                      ),
                    ),
                  ),
                ),
              if (post.status == HomePostStatus.cycle)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.colorScheme.surface,
                        width: 1,
                      ),
                    ),
                  ),
                ),
              if (post.status == HomePostStatus.archived)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Icon(
                    Icons.archive_rounded,
                    size: 11,
                    color: fixback.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommentsViewerSheet extends StatefulWidget {
  const _CommentsViewerSheet({
    required this.initialComments,
    required this.postTitle,
    required this.onCommentAdded,
    required this.onOpenProfile,
  });

  final List<_PreviewComment> initialComments;
  final String postTitle;
  final ValueChanged<_PreviewComment> onCommentAdded;
  final ValueChanged<String> onOpenProfile;

  @override
  State<_CommentsViewerSheet> createState() => _CommentsViewerSheetState();
}

class _CommentsViewerSheetState extends State<_CommentsViewerSheet> {
  static const int _pageSize = 20;

  late final ScrollController _scrollController;
  late final TextEditingController _commentController;
  late final FocusNode _commentFocusNode;
  late final List<_PreviewComment> _comments;

  int _visibleCount = 0;
  bool _isLoadingMore = false;

  @override
  void initState() {
    super.initState();
    _comments = List<_PreviewComment>.of(widget.initialComments);
    _visibleCount = _comments.length < _pageSize ? _comments.length : _pageSize;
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

  void _openCommentProfile(_PreviewComment comment) {
    final username = comment.author;
    Navigator.of(context).pop();
    if (username == 'you' || username.isEmpty) return;
    Future<void>.delayed(
      const Duration(milliseconds: 320),
      () => widget.onOpenProfile(username),
    );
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
            child: _comments.isEmpty
                ? Center(
                    child: Text(
                      'No comments yet',
                      key: const ValueKey('home-comments-empty-state'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  )
                : ListView.builder(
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
                  child: _CommentCard(
                    comment: _comments[index],
                    onProfileTap: () => _openCommentProfile(_comments[index]),
                  ),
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
