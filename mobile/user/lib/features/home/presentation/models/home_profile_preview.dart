import 'package:user/features/profile/presentation/models/profile_post.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';

class HomeProfileHistoryItem {
  const HomeProfileHistoryItem({
    required this.profilePost,
    required this.detailPost,
  });

  final ProfilePost profilePost;
  final HomePreviewPostData detailPost;
}

class HomeProfilePreviewData {
  const HomeProfilePreviewData({
    required this.username,
    required this.initials,
    required this.locationLabel,
    required this.levelLabel,
    required this.statistics,
    this.postHistory = const [],
  });

  final String username;
  final String initials;
  final String locationLabel;
  final String levelLabel;
  final ProfileStatistics statistics;
  final List<HomeProfileHistoryItem> postHistory;
}
