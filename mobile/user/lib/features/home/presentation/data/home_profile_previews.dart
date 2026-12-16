import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/profile/presentation/models/profile_post.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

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
        )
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
        )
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
        )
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
        )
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
        )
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
        )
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
        )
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
