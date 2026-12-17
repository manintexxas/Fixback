import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/activity/data/notification_models.dart';

enum ActivityFilter { all, actions, posts }

enum ActivityKind {
  connectionAccepted,
  connectionRequest,
  messageReceived,
  postLike,
  postComment,
  postShare,
  postUploaded,
  postUploadFailed,
  mention,
  usernameChanged,
  usernameChangeAvailable,
  passwordChanged,
  profileUpdated,
  profilePhotoUpdated,
  profileLocationUpdated,
  expRewarded,
}

extension ActivityKindPresentation on ActivityKind {
  bool get isPostUpdate =>
      this == ActivityKind.postUploaded ||
      this == ActivityKind.postUploadFailed ||
      this == ActivityKind.postLike ||
      this == ActivityKind.postComment ||
      this == ActivityKind.postShare ||
      this == ActivityKind.mention;

  bool get isSystemEvent =>
      this == ActivityKind.postUploaded ||
      this == ActivityKind.postUploadFailed ||
      this == ActivityKind.usernameChanged ||
      this == ActivityKind.usernameChangeAvailable ||
      this == ActivityKind.passwordChanged ||
      this == ActivityKind.profileUpdated ||
      this == ActivityKind.profilePhotoUpdated ||
      this == ActivityKind.profileLocationUpdated ||
      this == ActivityKind.expRewarded;

  String get actionText {
    switch (this) {
      case ActivityKind.connectionAccepted:
        return ' accepted your connection request.';
      case ActivityKind.connectionRequest:
        return ' sent you a connection request.';
      case ActivityKind.messageReceived:
        return ' sent you a message.';
      case ActivityKind.postLike:
        return ' liked your post.';
      case ActivityKind.postComment:
        return ' commented on your post.';
      case ActivityKind.postShare:
        return ' shared your post.';
      case ActivityKind.postUploaded:
        return 'Your post was uploaded successfully.';
      case ActivityKind.postUploadFailed:
        return "Your post couldn't be uploaded.";
      case ActivityKind.mention:
        return ' mentioned you in a comment.';
      case ActivityKind.usernameChanged:
        return 'Your username was changed successfully.';
      case ActivityKind.usernameChangeAvailable:
        return 'Your username is available to change again.';
      case ActivityKind.passwordChanged:
        return 'Your password was changed successfully.';
      case ActivityKind.profileUpdated:
        return 'Your profile was updated successfully.';
      case ActivityKind.profilePhotoUpdated:
        return 'Your profile photo was updated successfully.';
      case ActivityKind.profileLocationUpdated:
        return 'Your profile location was updated successfully.';
      case ActivityKind.expRewarded:
        return 'You received an EXP reward.';
    }
  }

  IconData get systemIcon {
    switch (this) {
      case ActivityKind.postUploaded:
        return Icons.check_circle_outline_rounded;
      case ActivityKind.postUploadFailed:
        return Icons.error_outline_rounded;
      case ActivityKind.usernameChanged:
        return Icons.manage_accounts_outlined;
      case ActivityKind.usernameChangeAvailable:
        return Icons.schedule_rounded;
      case ActivityKind.passwordChanged:
        return Icons.lock_outline_rounded;
      case ActivityKind.profileUpdated:
      case ActivityKind.profilePhotoUpdated:
        return Icons.account_circle_outlined;
      case ActivityKind.profileLocationUpdated:
        return Icons.location_on_outlined;
      case ActivityKind.expRewarded:
        return Icons.stars_rounded;
      default:
        return Icons.notifications_none_rounded;
    }
  }
}

class ActivityNotification {
  const ActivityNotification({
    required this.id,
    required this.kind,
    required this.username,
    required this.initials,
    required this.timeLabel,
    required this.groupLabel,
    this.contextText,
    this.resourceType,
    this.resourceId,
    this.isUnread = false,
  });

  final String id;
  final ActivityKind kind;
  final String username;
  final String initials;
  final String timeLabel;
  final String groupLabel;
  final String? contextText;
  final String? resourceType;
  final String? resourceId;
  final bool isUnread;

  bool get isPostUpdate => kind.isPostUpdate;

  factory ActivityNotification.fromRecord(UserNotification record) {
    final kind = switch (record.eventType) {
      'CONNECTION_ACCEPTED' => ActivityKind.connectionAccepted,
      'CONNECTION_REQUESTED' => ActivityKind.connectionRequest,
      'MESSAGE_RECEIVED' => ActivityKind.messageReceived,
      'POST_LIKED' => ActivityKind.postLike,
      'POST_COMMENTED' => ActivityKind.postComment,
      'POST_SHARED' => ActivityKind.postShare,
      'MENTIONED' => ActivityKind.mention,
      'POST_PUBLISHED' => ActivityKind.postUploaded,
      'POST_UPLOAD_FAILED' => ActivityKind.postUploadFailed,
      'USERNAME_CHANGED' => ActivityKind.usernameChanged,
      'USERNAME_CHANGE_AVAILABLE' => ActivityKind.usernameChangeAvailable,
      'PASSWORD_CHANGED' => ActivityKind.passwordChanged,
      'PROFILE_UPDATED' => ActivityKind.profileUpdated,
      'PROFILE_PHOTO_UPDATED' => ActivityKind.profilePhotoUpdated,
      'PROFILE_LOCATION_UPDATED' => ActivityKind.profileLocationUpdated,
      'EXP_REWARDED' => ActivityKind.expRewarded,
      _ => ActivityKind.profileUpdated,
    };
    final username = record.actorUsername ?? '';
    final initials = username.isEmpty
        ? ''
        : String.fromCharCode(username.runes.first).toUpperCase();
    final now = DateTime.now();
    final created = record.createdAt.toLocal();
    final yesterdayDate = now.subtract(const Duration(days: 1));
    final today = created.year == now.year &&
        created.month == now.month &&
        created.day == now.day;
    final yesterday = created.year == yesterdayDate.year &&
        created.month == yesterdayDate.month &&
        created.day == yesterdayDate.day;

    final contextText = switch (record.eventType) {
      'USERNAME_CHANGED' =>
        _payloadString(record.payload, 'new_username') == null
            ? null
            : 'Username baru: @${_payloadString(record.payload, 'new_username')}',
      'USERNAME_CHANGE_AVAILABLE' => 'Masa tunggu 14 hari telah selesai.',
      'PROFILE_LOCATION_UPDATED' =>
        _payloadString(record.payload, 'location_label'),
      'EXP_REWARDED' =>
        '+${_payloadInt(record.payload, 'reward_exp') ?? 0} EXP',
      'POST_PUBLISHED' ||
      'POST_LIKED' ||
      'POST_SHARED' =>
        _payloadString(record.payload, 'post_title'),
      'POST_COMMENTED' ||
      'MENTIONED' =>
        _payloadString(record.payload, 'comment_preview'),
      'POST_UPLOAD_FAILED' =>
        _payloadString(record.payload, 'failure_message'),
      _ => null,
    };

    return ActivityNotification(
      id: record.id,
      kind: kind,
      username: username,
      initials: initials,
      timeLabel: _relativeTime(created),
      groupLabel: today ? 'Today' : yesterday ? 'Yesterday' : 'Earlier',
      contextText: contextText,
      resourceType: record.resourceType,
      resourceId: record.resourceId,
      isUnread: record.isUnread,
    );
  }
}

String? _payloadString(Map<String, dynamic> payload, String key) {
  final value = payload[key];
  return value is String && value.isNotEmpty ? value : null;
}

int? _payloadInt(Map<String, dynamic> payload, String key) {
  final value = payload[key];
  return value is num ? value.toInt() : null;
}

String _relativeTime(DateTime createdAt) {
  final difference = DateTime.now().difference(createdAt);
  if (difference.isNegative || difference.inSeconds < 60) return 'Just now';
  if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
  if (difference.inHours < 24) return '${difference.inHours}h ago';
  if (difference.inDays < 7) return '${difference.inDays}d ago';
  return '${createdAt.day.toString().padLeft(2, '0')}/'
      '${createdAt.month.toString().padLeft(2, '0')}/'
      '${createdAt.year}';
}

typedef ActivityConnectionHandler =
    Future<bool> Function(ActivityNotification notification);

/// Static presentation fixtures for the Activity screen.
///
/// These examples keep the screen usable while notification APIs are not
/// connected. They are not persisted or presented as live account activity.
const List<ActivityNotification> activityPreviewNotifications = [
  ActivityNotification(
    id: 'connection-accepted-01',
    kind: ActivityKind.connectionAccepted,
    username: 'nadia.putri',
    initials: 'NP',
    timeLabel: '2m ago',
    groupLabel: 'Today',
    isUnread: true,
  ),
  ActivityNotification(
    id: 'post-like-01',
    kind: ActivityKind.postLike,
    username: 'rinasari',
    initials: 'RS',
    timeLabel: '14m ago',
    groupLabel: 'Today',
    contextText: 'Road damage near the east entrance',
    isUnread: true,
  ),
  ActivityNotification(
    id: 'post-comment-01',
    kind: ActivityKind.postComment,
    username: 'dimaspratama',
    initials: 'DP',
    timeLabel: '38m ago',
    groupLabel: 'Today',
    contextText: '“The damaged section is spreading toward the sidewalk.”',
    isUnread: true,
  ),
  ActivityNotification(
    id: 'connection-request-01',
    kind: ActivityKind.connectionRequest,
    username: 'kevinr',
    initials: 'KR',
    timeLabel: '1h ago',
    groupLabel: 'Today',
    isUnread: true,
  ),
  ActivityNotification(
    id: 'post-share-01',
    kind: ActivityKind.postShare,
    username: 'sarahk',
    initials: 'SK',
    timeLabel: '4h ago',
    groupLabel: 'Today',
    contextText: 'Blocked drainage on Merdeka Street',
  ),
  ActivityNotification(
    id: 'post-uploaded-01',
    kind: ActivityKind.postUploaded,
    username: '',
    initials: '',
    timeLabel: '5h ago',
    groupLabel: 'Today',
    contextText: 'Your report is now available in the feed.',
  ),
  ActivityNotification(
    id: 'post-upload-failed-01',
    kind: ActivityKind.postUploadFailed,
    username: '',
    initials: '',
    timeLabel: 'Yesterday',
    groupLabel: 'Yesterday',
    contextText: 'The connection was interrupted during upload.',
    isUnread: true,
  ),
  ActivityNotification(
    id: 'mention-01',
    kind: ActivityKind.mention,
    username: 'alyanabila',
    initials: 'AN',
    timeLabel: '2d ago',
    groupLabel: 'Earlier',
    contextText: '“Can you confirm this location?”',
  ),
];

class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    this.notifications = activityPreviewNotifications,
    this.onNotificationTap,
    this.onAcceptConnection,
    this.onDeclineConnection,
    this.onUnreadChanged,
    this.unreadCount,
    this.isLoading = false,
    this.loadError = false,
    this.onRetry,
    this.onMarkRead,
    this.onMarkAllRead,
  });

  final List<ActivityNotification> notifications;
  final ValueChanged<ActivityNotification>? onNotificationTap;
  final ValueChanged<bool>? onUnreadChanged;
  final int? unreadCount;
  final ActivityConnectionHandler? onAcceptConnection;
  final ActivityConnectionHandler? onDeclineConnection;
  final bool isLoading;
  final bool loadError;
  final VoidCallback? onRetry;
  final Future<void> Function(String notificationID)? onMarkRead;
  final Future<void> Function()? onMarkAllRead;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  final ScrollController _notificationScrollController = ScrollController();
  ActivityFilter _selectedFilter = ActivityFilter.all;
  final Set<String> _readNotificationIds = <String>{};
  final Map<String, String> _processingConnectionActions = <String, String>{};
  final Map<String, String> _connectionDecisions = <String, String>{};

  @override
  void dispose() {
    _notificationScrollController.dispose();
    super.dispose();
  }

  int get _unreadCount {
    final unreadOnPage = widget.notifications.where((notification) {
      return notification.isUnread &&
          !_readNotificationIds.contains(notification.id) &&
          !_connectionDecisions.containsKey(notification.id);
    }).length;
    final serverUnread = widget.unreadCount;
    if (serverUnread == null) return unreadOnPage;

    final locallyRead = widget.notifications.where((notification) {
      return notification.isUnread &&
          _readNotificationIds.contains(notification.id);
    }).length;
    final remaining = serverUnread - locallyRead;
    return remaining > 0 ? remaining : 0;
  }

  List<ActivityNotification> get _visibleNotifications {
    switch (_selectedFilter) {
      case ActivityFilter.all:
        return widget.notifications;
      case ActivityFilter.actions:
        return widget.notifications
            .where((notification) => !notification.isPostUpdate)
            .toList();
      case ActivityFilter.posts:
        return widget.notifications
            .where((notification) => notification.isPostUpdate)
            .toList();
    }
  }

  List<Object> _buildGroupedEntries(
    List<ActivityNotification> notifications,
  ) {
    final groups = <String, List<ActivityNotification>>{};

    for (final notification in notifications) {
      groups
          .putIfAbsent(notification.groupLabel, () => <ActivityNotification>[])
          .add(notification);
    }

    final entries = <Object>[];
    for (final group in groups.entries) {
      entries
        ..add(group.key)
        ..addAll(group.value);
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final entries = _buildGroupedEntries(_visibleNotifications);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme, fixback),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.pagePadding,
            FixbackSizes.space3,
            FixbackSizes.pagePadding,
            FixbackSizes.space3,
          ),
          child: _ActivityFilterSelector(
            selectedFilter: _selectedFilter,
            onSelected: (filter) {
              if (filter != _selectedFilter) {
                setState(() => _selectedFilter = filter);
              }
            },
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              0,
              FixbackSizes.pagePadding,
              FixbackSizes.space8 +
                  FixbackSizes.space6 +
                  FixbackSizes.space7 +
                  MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Container(
              key: const ValueKey('activity-notification-scroll-field'),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
                border: Border.all(color: fixback.borderSubtle),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
                child: widget.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : widget.loadError
                        ? _ActivityLoadError(onRetry: widget.onRetry)
                        : entries.isEmpty
                            ? const _EmptyActivityState()
                            : Scrollbar(
                        controller: _notificationScrollController,
                        child: ListView.builder(
                          key: const ValueKey('activity-notification-list'),
                          controller: _notificationScrollController,
                          padding: const EdgeInsets.symmetric(
                            vertical: FixbackSizes.space2,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            if (entry is String) {
                              return _ActivitySectionHeader(label: entry);
                            }

                            final notification = entry as ActivityNotification;
                            final hasNextNotification =
                                index + 1 < entries.length &&
                                entries[index + 1] is ActivityNotification;

                            return Column(
                              children: [
                                _ActivityNotificationRow(
                                  key: ValueKey(
                                    'activity-notification-${notification.id}',
                                  ),
                                  notification: notification,
                                  isUnread: notification.isUnread &&
                                      !_readNotificationIds.contains(
                                        notification.id,
                                      ),
                                  processingAction: _processingConnectionActions[notification.id],
                                  connectionDecision:
                                      _connectionDecisions[notification.id],
                                  onTap: () => _openNotification(notification),
                                  onAccept: () => _handleConnectionDecision(
                                    notification,
                                    accept: true,
                                  ),
                                  onDecline: () => _handleConnectionDecision(
                                    notification,
                                    accept: false,
                                  ),
                                ),
                                if (hasNextNotification)
                                  Divider(
                                    height: 1,
                                    indent: 68,
                                    color: fixback.borderSubtle,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(ThemeData theme, FixbackColors fixback) {
    return AppMenuHeader(
      key: const ValueKey('activity-header'),
      showBottomBorder: true,
      child: Row(
        children: [
          Text(
            'Activity',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (_unreadCount > 0) ...[
            const Spacer(),
            if (widget.onMarkAllRead != null)
              IconButton(
                key: const ValueKey('activity-mark-all-read'),
                tooltip: 'Mark all as read',
                visualDensity: VisualDensity.compact,
                onPressed: _markAllRead,
                icon: const Icon(Icons.done_all_rounded),
              ),
            const SizedBox(width: FixbackSizes.space2),
            Container(
              constraints: const BoxConstraints(
                minWidth: 24,
                minHeight: 24,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Text(
                _unreadCount > 99 ? '99+' : _unreadCount.toString(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openNotification(ActivityNotification notification) {
    if (notification.isUnread &&
        !_readNotificationIds.contains(notification.id)) {
      setState(() => _readNotificationIds.add(notification.id));
      _notifyUnreadChanged();
      final markRead = widget.onMarkRead;
      if (markRead != null) {
        unawaited(markRead(notification.id).catchError((_) {
          if (mounted) _showFeedback('Unable to mark notification as read.');
        }));
      }
    }

    if (widget.onNotificationTap != null) {
      widget.onNotificationTap!(notification);
      return;
    }

    _showFeedback('Activity details are not connected yet.');
  }

  Future<void> _markAllRead() async {
    final unreadIDs = widget.notifications
        .where((item) => item.isUnread)
        .map((item) => item.id);
    setState(() => _readNotificationIds.addAll(unreadIDs));
    _notifyUnreadChanged();
    try {
      await widget.onMarkAllRead?.call();
    } catch (_) {
      if (mounted) _showFeedback('Unable to mark notifications as read.');
    }
  }

  Future<void> _handleConnectionDecision(
    ActivityNotification notification, {
    required bool accept,
  }) async {
    if (_processingConnectionActions.containsKey(notification.id) ||
        _connectionDecisions.containsKey(notification.id)) {
      return;
    }

    final handler = accept
        ? widget.onAcceptConnection
        : widget.onDeclineConnection;

    if (handler == null) {
      _showFeedback('Connection requests are not connected yet.');
      return;
    }

    setState(() => _processingConnectionActions[notification.id] =
        accept ? 'accept' : 'decline');

    try {
      final succeeded = await handler(notification);
      if (!mounted) return;

      if (succeeded) {
        setState(() {
          _connectionDecisions[notification.id] =
              accept ? 'Accepted' : 'Declined';
          _readNotificationIds.add(notification.id);
        });
        _notifyUnreadChanged();
      } else {
        _showFeedback('Unable to update the connection request. Try again.');
      }
    } catch (_) {
      if (mounted) {
        _showFeedback('Unable to update the connection request. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _processingConnectionActions.remove(notification.id));
      }
    }
  }

  void _notifyUnreadChanged() {
    widget.onUnreadChanged?.call(_unreadCount > 0);
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _ActivityFilterSelector extends StatelessWidget {
  const _ActivityFilterSelector({
    required this.selectedFilter,
    required this.onSelected,
  });

  final ActivityFilter selectedFilter;
  final ValueChanged<ActivityFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final selectedIndex = ActivityFilter.values.indexOf(selectedFilter);

    return Container(
      key: const ValueKey('activity-filter-field'),
      height: 48,
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth =
              constraints.maxWidth / ActivityFilter.values.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeInOutCubic,
                left: segmentWidth * selectedIndex,
                top: 3,
                bottom: 3,
                width: segmentWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                      border: Border.all(
                        color: theme.colorScheme.primary.withValues(alpha: 0.22),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: fixback.shadow.withValues(alpha: 0.12),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final filter in ActivityFilter.values)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: selectedFilter == filter,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: ValueKey('activity-filter-${filter.name}'),
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusMedium,
                            ),
                            onTap: () => onSelected(filter),
                            child: Center(
                              child: Text(
                                switch (filter) {
                                  ActivityFilter.all => 'All',
                                  ActivityFilter.actions => 'Actions',
                                  ActivityFilter.posts => 'Posts',
                                },
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: selectedFilter == filter
                                      ? theme.colorScheme.onSurface
                                      : fixback.textSecondary,
                                  fontWeight: selectedFilter == filter
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ActivitySectionHeader extends StatelessWidget {
  const _ActivitySectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FixbackSizes.space3,
        FixbackSizes.space3,
        FixbackSizes.space3,
        FixbackSizes.space2,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: fixback.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ActivityNotificationRow extends StatelessWidget {
  const _ActivityNotificationRow({
    required this.notification,
    required this.isUnread,
    required this.processingAction,
    required this.connectionDecision,
    required this.onTap,
    required this.onAccept,
    required this.onDecline,
    super.key,
  });

  final ActivityNotification notification;
  final bool isUnread;
  final String? processingAction;
  final String? connectionDecision;
  final VoidCallback onTap;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Material(
      color: isUnread
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space3,
            vertical: FixbackSizes.space3,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildLeading(theme, fixback),
              const SizedBox(width: FixbackSizes.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildPrimaryText(theme)),
                        if (isUnread) ...[
                          const SizedBox(width: FixbackSizes.space2),
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(top: 5),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (notification.contextText != null) ...[
                      const SizedBox(height: FixbackSizes.space1),
                      Text(
                        notification.contextText!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: fixback.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: FixbackSizes.space2),
                    if (notification.kind == ActivityKind.connectionRequest)
                      if (connectionDecision == null)
                        _buildConnectionActions(radius, fixback)
                      else
                        Text(
                          connectionDecision!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fixback.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      notification.timeLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeading(ThemeData theme, FixbackColors fixback) {
    if (notification.kind.isSystemEvent) {
      final isFailure = notification.kind == ActivityKind.postUploadFailed;
      return Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isFailure
              ? theme.colorScheme.error.withValues(alpha: 0.09)
              : fixback.success.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
          border: Border.all(color: fixback.borderSubtle),
        ),
        child: Icon(
          notification.kind.systemIcon,
          size: 23,
          color: isFailure ? theme.colorScheme.error : fixback.success,
        ),
      );
    }

    return AppUserAvatar(
      size: 44,
      backgroundColor: fixback.surfaceContainer,
      foregroundColor: theme.colorScheme.onSurface,
      child: Text(
        notification.initials,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildPrimaryText(ThemeData theme) {
    final baseStyle = theme.textTheme.bodyMedium;
    if (notification.kind.isSystemEvent) {
      return Text(
        notification.kind.actionText,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle?.copyWith(fontWeight: FontWeight.w600),
      );
    }

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: notification.username,
            style: baseStyle?.copyWith(fontWeight: FontWeight.w700),
          ),
          TextSpan(
            text: notification.kind.actionText,
            style: baseStyle?.copyWith(fontWeight: FontWeight.w400),
          ),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildConnectionActions(
    BorderRadius radius,
    FixbackColors fixback,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 88,
          height: 36,
          child: FilledButton(
            key: ValueKey('activity-accept-${notification.id}'),
            onPressed: processingAction == null ? onAccept : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size(88, 36),
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(borderRadius: radius),
            ),
            child: processingAction == 'accept'
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Accept'),
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        SizedBox(
          width: 88,
          height: 36,
          child: OutlinedButton(
            key: ValueKey('activity-decline-${notification.id}'),
            onPressed: processingAction == null ? onDecline : null,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(88, 36),
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              backgroundColor: fixback.surfaceContainer,
              side: BorderSide(color: fixback.borderSubtle, width: 1.2),
              shape: RoundedRectangleBorder(borderRadius: radius),
            ),
            child: processingAction == 'decline'
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Decline'),
          ),
        ),
      ],
    );
  }
}

class _ActivityLoadError extends StatelessWidget {
  const _ActivityLoadError({required this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 36, color: colors.textSecondary),
            const SizedBox(height: FixbackSizes.space2),
            Text(
              'Activity is unavailable',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'Check your connection and try again.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: FixbackSizes.space3),
              TextButton(onPressed: onRetry, child: const Text('TRY AGAIN')),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyActivityState extends StatelessWidget {
  const _EmptyActivityState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_none_rounded,
              size: 38,
              color: fixback.textSecondary.withValues(alpha: 0.72),
            ),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              'No notifications here yet',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'New activity will appear in this space.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
