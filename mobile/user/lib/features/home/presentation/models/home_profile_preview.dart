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
    this.postHistory = const [],
  });

  final String username;
  final String initials;
  final String locationLabel;
  final String levelLabel;
  final ProfileStatistics statistics;
  final bool isConnected;
  final List<HomeProfileHistoryItem> postHistory;
}
