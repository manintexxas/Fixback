import 'package:user/features/profile/presentation/models/profile_post.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

class HomeProfileHistoryItem {
  const HomeProfileHistoryItem({required this.profilePost});

  final ProfilePost profilePost;
}

class HomeProfilePreviewData {
  const HomeProfilePreviewData({
    required this.username,
    required this.initials,
    required this.locationLabel,
    required this.levelLabel,
    required this.statistics,
    this.isConnected = false,
    this.isConnectionPending = false,
    this.isOwner = false,
    this.postHistory = const [],
  });

  final String username;
  final String initials;
  final String locationLabel;
  final String levelLabel;
  final ProfileStatistics statistics;
  final bool isConnected;
  final bool isConnectionPending;
  final bool isOwner;
  final List<HomeProfileHistoryItem> postHistory;

  HomeProfilePreviewData copyWith({
    String? username,
    String? initials,
    String? locationLabel,
    String? levelLabel,
    ProfileStatistics? statistics,
    bool? isConnected,
    bool? isConnectionPending,
    bool? isOwner,
    List<HomeProfileHistoryItem>? postHistory,
  }) {
    return HomeProfilePreviewData(
      username: username ?? this.username,
      initials: initials ?? this.initials,
      locationLabel: locationLabel ?? this.locationLabel,
      levelLabel: levelLabel ?? this.levelLabel,
      statistics: statistics ?? this.statistics,
      isConnected: isConnected ?? this.isConnected,
      isConnectionPending: isConnectionPending ?? this.isConnectionPending,
      isOwner: isOwner ?? this.isOwner,
      postHistory: postHistory ?? this.postHistory,
    );
  }
}
