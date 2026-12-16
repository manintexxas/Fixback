import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/profile/presentation/models/profile_post.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

const _rinasariPost = HomePreviewPostData(
  username: 'rinasari',
  authorInitials: 'RS',
  freshnessLabel: '3h ago',
  locationLabel: 'North District · Sector 04',
  title: 'Loose paving blocks near the market entrance',
  description:
      'The walkway surface is still uneven near the same entrance. '
      'The loose blocks are affecting the pedestrian route.',
  contributionLevel: 'Level 1',
  contextColorRole: FixbackSemanticColorRole.primary,
  freshnessAge: Duration(hours: 3),
  likeCount: 5,
  shareCount: 1,
  postCount: 7,
  locationCount: 3,
  markerIcon: Icons.directions_walk_outlined,
  categoryLabel: 'Pedestrian access',
  status: HomePostStatus.cycle,
  latitude: -6.1218,
  longitude: 106.8754,
);

const _johnmPost = HomePreviewPostData(
  username: 'johnm',
  authorInitials: 'JM',
  freshnessLabel: '1d ago',
  locationLabel: 'West District · Sector 03',
  title: 'Faded pedestrian crossing markings',
  description:
      'The crossing markings are difficult to see near the intersection, '
      'especially when traffic is busy.',
  contributionLevel: 'Level 1',
  contextColorRole: FixbackSemanticColorRole.primary,
  freshnessAge: Duration(hours: 18),
  likeCount: 6,
  shareCount: 1,
  postCount: 5,
  locationCount: 2,
  markerIcon: Icons.directions_walk_outlined,
  categoryLabel: 'Pedestrian access',
  status: HomePostStatus.confirmed,
);

const _sarahkPost = HomePreviewPostData(
  username: 'sarahk',
  authorInitials: 'SK',
  freshnessLabel: '6h ago',
  locationLabel: 'West District · Sector 03',
  title: 'Streetlight not working at the crossing',
  description:
      'The streetlight near the crossing is not working after sunset. '
      'Visibility is reduced for people walking through the area.',
  contributionLevel: 'Level 2',
  contextColorRole: FixbackSemanticColorRole.warning,
  freshnessAge: Duration(hours: 6),
  likeCount: 3,
  shareCount: 0,
  postCount: 4,
  locationCount: 1,
  markerIcon: Icons.lightbulb_outline_rounded,
  categoryLabel: 'Public lighting',
  status: HomePostStatus.confirmed,
);

const _kevinrPost = HomePreviewPostData(
  username: 'kevinr',
  authorInitials: 'KR',
  freshnessLabel: '2d ago',
  locationLabel: 'East District · Sector 07',
  title: 'Drain cover displaced near the junction',
  description:
      'A drain cover appears to be out of place near the junction. '
      'Please take care when passing this section.',
  contributionLevel: 'Level 1',
  contextColorRole: FixbackSemanticColorRole.secondary,
  freshnessAge: Duration(days: 2),
  likeCount: 2,
  shareCount: 0,
  postCount: 3,
  locationCount: 1,
  markerIcon: Icons.water_drop_outlined,
  categoryLabel: 'Drainage',
  status: HomePostStatus.cycle,
);

final homeProfilePreviewByUsername = <String, HomeProfilePreviewData>{
  'mayaputri': HomeProfilePreviewData(
    username: 'mayaputri',
    initials: 'MP',
    locationLabel: 'North District · Sector 04',
    levelLabel: 'Level 1',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 18, baselineCount: 16),
      contributions: ProfileStatisticSnapshot(
        totalCount: 24,
        baselineCount: 21,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 17,
        baselineCount: 17,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 31, baselineCount: 25),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Damaged pedestrian walkway near the market',
          description:
              'Several paving blocks are loose and the path is difficult '
              'to use. Please take care when passing this area.',
          dateLabel: '2h ago',
          locationLabel: 'North District · Sector 04',
          statusLabel: 'In progress',
        ),
        detailPost: homePreviewPosts[0],
      ),
    ],
  ),
  'dimaspratama': HomeProfilePreviewData(
    username: 'dimaspratama',
    initials: 'DP',
    locationLabel: 'Central District · Sector 02',
    levelLabel: 'Level 2',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 27, baselineCount: 23),
      contributions: ProfileStatisticSnapshot(
        totalCount: 38,
        baselineCount: 35,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 42,
        baselineCount: 40,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 64, baselineCount: 57),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Streetlight outage near the school',
          description:
              'The streetlight along the pedestrian route is not working '
              'after sunset. The area becomes difficult to see.',
          dateLabel: '4h ago',
          locationLabel: 'Central District · Sector 02',
          statusLabel: 'Confirmed',
        ),
        detailPost: homePreviewPosts[1],
      ),
    ],
  ),
  'alyanabila': HomeProfilePreviewData(
    username: 'alyanabila',
    initials: 'AN',
    locationLabel: 'East District · Sector 07',
    levelLabel: 'Level 1',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 8, baselineCount: 7),
      contributions: ProfileStatisticSnapshot(
        totalCount: 11,
        baselineCount: 9,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 19,
        baselineCount: 18,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 24, baselineCount: 20),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Drainage blocked after heavy rainfall',
          description:
              'Water is collecting near the crossing because the drainage '
              'looks blocked. Pedestrians are moving into the road to pass.',
          dateLabel: '6h ago',
          locationLabel: 'East District · Sector 07',
          statusLabel: 'Confirmed',
        ),
        detailPost: homePreviewPosts[2],
      ),
    ],
  ),
  'rinasari': HomeProfilePreviewData(
    username: 'rinasari',
    initials: 'RS',
    locationLabel: 'North District · Sector 04',
    levelLabel: 'Level 1',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 7, baselineCount: 6),
      contributions: ProfileStatisticSnapshot(
        totalCount: 10,
        baselineCount: 8,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 14,
        baselineCount: 13,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 21, baselineCount: 18),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Loose paving blocks near the market entrance',
          description:
              'The walkway surface is still uneven near the same entrance. '
              'The loose blocks are affecting the pedestrian route.',
          dateLabel: '3h ago',
          locationLabel: 'North District · Sector 04',
          statusLabel: 'In progress',
        ),
        detailPost: _rinasariPost,
      ),
    ],
  ),
  'johnm': HomeProfilePreviewData(
    username: 'johnm',
    initials: 'JM',
    locationLabel: 'West District · Sector 03',
    levelLabel: 'Level 1',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 5, baselineCount: 4),
      contributions: ProfileStatisticSnapshot(
        totalCount: 7,
        baselineCount: 6,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 9,
        baselineCount: 9,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 12, baselineCount: 10),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Faded pedestrian crossing markings',
          description:
              'The crossing markings are difficult to see near the '
              'intersection, especially when traffic is busy.',
          dateLabel: '1d ago',
          locationLabel: 'West District · Sector 03',
          statusLabel: 'Confirmed',
        ),
        detailPost: _johnmPost,
      ),
    ],
  ),
  'sarahk': HomeProfilePreviewData(
    username: 'sarahk',
    initials: 'SK',
    locationLabel: 'West District · Sector 03',
    levelLabel: 'Level 2',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 4, baselineCount: 3),
      contributions: ProfileStatisticSnapshot(
        totalCount: 6,
        baselineCount: 5,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 22,
        baselineCount: 20,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 18, baselineCount: 16),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Streetlight not working at the crossing',
          description:
              'The streetlight near the crossing is not working after sunset. '
              'Visibility is reduced for people walking through the area.',
          dateLabel: '6h ago',
          locationLabel: 'West District · Sector 03',
          statusLabel: 'Confirmed',
        ),
        detailPost: _sarahkPost,
      ),
    ],
  ),
  'kevinr': HomeProfilePreviewData(
    username: 'kevinr',
    initials: 'KR',
    locationLabel: 'East District · Sector 07',
    levelLabel: 'Level 1',
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(totalCount: 3, baselineCount: 3),
      contributions: ProfileStatisticSnapshot(
        totalCount: 4,
        baselineCount: 4,
      ),
      connections: ProfileStatisticSnapshot(
        totalCount: 8,
        baselineCount: 7,
      ),
      impact: ProfileStatisticSnapshot(totalCount: 9, baselineCount: 8),
    ),
    postHistory: [
      HomeProfileHistoryItem(
        profilePost: ProfilePost(
          title: 'Drain cover displaced near the junction',
          description:
              'A drain cover appears to be out of place near the junction. '
              'Please take care when passing this section.',
          dateLabel: '2d ago',
          locationLabel: 'East District · Sector 07',
          statusLabel: 'In progress',
        ),
        detailPost: _kevinrPost,
      ),
    ],
  ),
  'you': HomeProfilePreviewData(
    username: 'you',
    initials: 'YO',
    locationLabel: 'Location not set',
    levelLabel: 'Level —',
    statistics: ProfileStatistics.unavailable(),
  ),
};

HomeProfilePreviewData homeProfilePreviewForUsername(
  String username, {
  String fallbackInitials = '?',
}) {
  return homeProfilePreviewByUsername[username] ??
      HomeProfilePreviewData(
        username: username,
        initials: fallbackInitials,
        locationLabel: 'Location not set',
        levelLabel: 'Level —',
        statistics: const ProfileStatistics.unavailable(),
      );
}
