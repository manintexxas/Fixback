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
      posts: ProfileStatisticSnapshot(displayCount: 18, seasonActual: 18, seasonBaseline: 16),
      contributions: ProfileStatisticSnapshot(
        displayCount: 24, seasonActual: 24,
        seasonBaseline: 21,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 17, seasonActual: 17,
        seasonBaseline: 17,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 31, seasonActual: 31, seasonBaseline: 25),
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
      posts: ProfileStatisticSnapshot(displayCount: 27, seasonActual: 27, seasonBaseline: 23),
      contributions: ProfileStatisticSnapshot(
        displayCount: 38, seasonActual: 38,
        seasonBaseline: 35,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 42, seasonActual: 42,
        seasonBaseline: 40,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 64, seasonActual: 64, seasonBaseline: 57),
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
      posts: ProfileStatisticSnapshot(displayCount: 8, seasonActual: 8, seasonBaseline: 7),
      contributions: ProfileStatisticSnapshot(
        displayCount: 11, seasonActual: 11,
        seasonBaseline: 9,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 19, seasonActual: 19,
        seasonBaseline: 18,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 24, seasonActual: 24, seasonBaseline: 20),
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
    isConnected: true,
    statistics: ProfileStatistics(
      posts: ProfileStatisticSnapshot(displayCount: 7, seasonActual: 7, seasonBaseline: 6),
      contributions: ProfileStatisticSnapshot(
        displayCount: 10, seasonActual: 10,
        seasonBaseline: 8,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 14, seasonActual: 14,
        seasonBaseline: 13,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 21, seasonActual: 21, seasonBaseline: 18),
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
      posts: ProfileStatisticSnapshot(displayCount: 5, seasonActual: 5, seasonBaseline: 4),
      contributions: ProfileStatisticSnapshot(
        displayCount: 7, seasonActual: 7,
        seasonBaseline: 6,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 9, seasonActual: 9,
        seasonBaseline: 9,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 12, seasonActual: 12, seasonBaseline: 10),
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
      posts: ProfileStatisticSnapshot(displayCount: 4, seasonActual: 4, seasonBaseline: 3),
      contributions: ProfileStatisticSnapshot(
        displayCount: 6, seasonActual: 6,
        seasonBaseline: 5,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 22, seasonActual: 22,
        seasonBaseline: 20,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 18, seasonActual: 18, seasonBaseline: 16),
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
      posts: ProfileStatisticSnapshot(displayCount: 3, seasonActual: 3, seasonBaseline: 3),
      contributions: ProfileStatisticSnapshot(
        displayCount: 4, seasonActual: 4,
        seasonBaseline: 4,
      ),
      connections: ProfileStatisticSnapshot(
        displayCount: 8, seasonActual: 8,
        seasonBaseline: 7,
      ),
      impact: ProfileStatisticSnapshot(displayCount: 9, seasonActual: 9, seasonBaseline: 8),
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
