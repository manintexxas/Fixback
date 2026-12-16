import 'package:flutter/material.dart';

import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/maps/presentation/models/map_issue_cluster.dart';

final _walkwayFollowUp = HomePreviewPostData(
  username: 'rinasari',
  authorInitials: 'RS',
  freshnessLabel: '3h ago',
  locationLabel: 'North District · Sector 04',
  title: 'Loose paving blocks near the market entrance',
  description:
      'The walkway surface is still uneven near the same entrance. '
      'The loose blocks are affecting the same pedestrian route.',
  contributionLevel: 'Level 1',
  contextColor: const Color(0xFFE58A35),
  freshnessAge: const Duration(hours: 3),
  likeCount: 5,
  shareCount: 1,
  postCount: 7,
  locationCount: 3,
  markerIcon: Icons.directions_walk_outlined,
  latitude: -6.1218,
  longitude: 106.8754,
);

final _potholeReport = HomePreviewPostData(
  username: 'intanpermata',
  authorInitials: 'IP',
  freshnessLabel: '7h ago',
  locationLabel: 'Central District · Sector 05',
  title: 'Pothole near the bus stop',
  description:
      'A deep pothole was found close to the bus stop and makes the '
      'road edge difficult to cross.',
  contributionLevel: 'Level 2',
  contextColor: const Color(0xFFD6AE43),
  freshnessAge: const Duration(hours: 7),
  likeCount: 12,
  shareCount: 2,
  postCount: 14,
  locationCount: 5,
  markerIcon: Icons.directions_car_outlined,
  latitude: -6.1988,
  longitude: 106.8461,
);

final _potholeFollowUp = HomePreviewPostData(
  username: 'bayuardi',
  authorInitials: 'BA',
  freshnessLabel: '6h ago',
  locationLabel: 'Central District · Sector 05',
  title: 'Road damage at the same bus stop',
  description:
      'The damaged road surface is at the same crossing beside the bus stop.',
  contributionLevel: 'Level 1',
  contextColor: const Color(0xFFD6AE43),
  freshnessAge: const Duration(hours: 6),
  likeCount: 8,
  shareCount: 1,
  postCount: 9,
  locationCount: 4,
  markerIcon: Icons.directions_car_outlined,
  latitude: -6.1990,
  longitude: 106.8463,
);

final _previousWalkwayCycleReport = HomePreviewPostData(
  username: 'ilhamf',
  authorInitials: 'IF',
  freshnessLabel: '8d ago',
  locationLabel: 'North District · Sector 04',
  title: 'Previous walkway damage near the market',
  description:
      'An earlier report of damaged paving at this location. '
      'This belongs to the previous issue cycle.',
  contributionLevel: 'Level 1',
  contextColor: const Color(0xFFE58A35),
  freshnessAge: const Duration(days: 8),
  likeCount: 4,
  shareCount: 1,
  postCount: 6,
  locationCount: 2,
  markerIcon: Icons.directions_walk_outlined,
  latitude: -6.1215,
  longitude: 106.8752,
);

final _oldStreetlightReport = HomePreviewPostData(
  username: 'sarahk',
  authorInitials: 'SK',
  freshnessLabel: '6d ago',
  locationLabel: 'West District · Sector 03',
  title: 'Streetlight not working at the crossing',
  description:
      'An older report about a streetlight outage. No newer condition '
      'observation was received during its active cycle.',
  contributionLevel: 'Level 1',
  contextColor: const Color(0xFFD6AE43),
  freshnessAge: const Duration(days: 6),
  likeCount: 3,
  shareCount: 0,
  postCount: 4,
  locationCount: 1,
  markerIcon: Icons.lightbulb_outline_rounded,
  latitude: -6.1540,
  longitude: 106.8612,
);

/// Presentation-only issue cycles. No backend state is read or changed here.
final mapIssueClusterPreviews = <MapIssueCluster>[
  MapIssueCluster(
    id: 'walkway-cycle-2',
    title: 'Damaged pedestrian walkway',
    categoryLabel: 'Pedestrian access',
    categoryIcon: Icons.directions_walk_outlined,
    categoryColor: const Color(0xFFE58A35),
    latitude: -6.1216,
    longitude: 106.8753,
    relatedPosts: [
      homePreviewPosts.first,
      _walkwayFollowUp,
    ],
    lifecycle: MapIssueLifecycle.resolutionPending,
    lastObservedAge: const Duration(hours: 3),
    cycleNumber: 2,
    resolutionConfirmationCount: 1,
    confirmedByUsernames: const ['mayaputri'],
    previousCycleId: 'walkway-cycle-1',
  ),
  MapIssueCluster(
    id: 'streetlight-cycle-1',
    title: 'Streetlight outage near the school',
    categoryLabel: 'Public lighting',
    categoryIcon: Icons.lightbulb_outline_rounded,
    categoryColor: const Color(0xFFD6AE43),
    latitude: -6.1754,
    longitude: 106.8272,
    relatedPosts: [homePreviewPosts[1]],
    lifecycle: MapIssueLifecycle.active,
    lastObservedAge: const Duration(hours: 16),
    cycleNumber: 1,
  ),
  MapIssueCluster(
    id: 'drainage-cycle-1',
    title: 'Drainage blocked after rainfall',
    categoryLabel: 'Drainage',
    categoryIcon: Icons.water_drop_outlined,
    categoryColor: const Color(0xFF4B9BAD),
    latitude: -6.2251,
    longitude: 106.9004,
    relatedPosts: [homePreviewPosts[2]],
    lifecycle: MapIssueLifecycle.active,
    lastObservedAge: const Duration(hours: 36),
    cycleNumber: 1,
  ),
  MapIssueCluster(
    id: 'pothole-cycle-1',
    title: 'Road damage near the bus stop',
    categoryLabel: 'Road condition',
    categoryIcon: Icons.directions_car_outlined,
    categoryColor: const Color(0xFFD6AE43),
    latitude: -6.1989,
    longitude: 106.8462,
    relatedPosts: [
      _potholeReport,
      _potholeFollowUp,
    ],
    lifecycle: MapIssueLifecycle.communityConfirmed,
    lastObservedAge: const Duration(hours: 6),
    cycleNumber: 1,
    resolutionConfirmationCount: 2,
    confirmedByUsernames: const ['intanpermata', 'bayuardi'],
    confirmedAge: const Duration(hours: 6),
  ),
  MapIssueCluster(
    id: 'walkway-cycle-1',
    title: 'Damaged pedestrian walkway',
    categoryLabel: 'Pedestrian access',
    categoryIcon: Icons.directions_walk_outlined,
    categoryColor: const Color(0xFFE58A35),
    latitude: -6.1216,
    longitude: 106.8753,
    relatedPosts: [_previousWalkwayCycleReport],
    lifecycle: MapIssueLifecycle.archived,
    lastObservedAge: const Duration(days: 8),
    cycleNumber: 1,
    resolutionConfirmationCount: 2,
    confirmedByUsernames: const ['ilhamf', 'mayaputri'],
    confirmedAge: const Duration(days: 7),
    archiveReason: MapIssueArchiveReason.communityConfirmed,
  ),
  MapIssueCluster(
    id: 'streetlight-cycle-0',
    title: 'Old streetlight outage',
    categoryLabel: 'Public lighting',
    categoryIcon: Icons.lightbulb_outline_rounded,
    categoryColor: const Color(0xFFD6AE43),
    latitude: -6.1540,
    longitude: 106.8612,
    relatedPosts: [_oldStreetlightReport],
    lifecycle: MapIssueLifecycle.archived,
    lastObservedAge: const Duration(days: 6),
    cycleNumber: 1,
    archiveReason: MapIssueArchiveReason.inactive,
  ),
];
