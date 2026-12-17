import 'package:user/features/activity/presentation/pages/activity_page.dart';

/// Test-only Activity fixtures.
///
/// These examples keep the screen usable while notification APIs are not
/// connected. They are not persisted or presented as live account activity.
const List<ActivityNotification> activityTestNotifications = [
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

