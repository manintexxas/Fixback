import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';

/// Presentation-only examples shared by Home and Maps until the API is connected.
/// A post appears on Maps only when it has explicit coordinates.
const homePreviewPosts = <HomePreviewPostData>[
  HomePreviewPostData(
    username: 'mayaputri',
    authorInitials: 'MP',
    freshnessLabel: '2h ago',
    locationLabel: 'North District · Sector 04',
    title: 'Damaged pedestrian walkway near the market',
    description:
        'Several paving blocks are loose and the path is difficult to use. '
        'Please take care when passing this area.',
    contributionLevel: 'Level 1',
    contextColorRole: FixbackSemanticColorRole.primary,
    freshnessAge: Duration(hours: 2),
    likeCount: 18,
    shareCount: 6,
    postCount: 18,
    locationCount: 6,
    markerIcon: Icons.directions_walk_outlined,
    categoryLabel: 'Pedestrian access',
    status: HomePostStatus.cycle,
    latitude: -6.1214,
    longitude: 106.8753,
  ),
  HomePreviewPostData(
    username: 'dimaspratama',
    authorInitials: 'DP',
    freshnessLabel: '4h ago',
    locationLabel: 'Central District · Sector 02',
    title: 'Streetlight outage near the school',
    description:
        'The streetlight along the pedestrian route is not working after '
        'sunset. The area becomes difficult to see.',
    contributionLevel: 'Level 2',
    contextColorRole: FixbackSemanticColorRole.warning,
    freshnessAge: Duration(hours: 4),
    likeCount: 32,
    shareCount: 9,
    postCount: 27,
    locationCount: 11,
    markerIcon: Icons.lightbulb_outline_rounded,
    categoryLabel: 'Public lighting',
    status: HomePostStatus.confirmed,
    latitude: -6.1754,
    longitude: 106.8272,
  ),
  HomePreviewPostData(
    username: 'alyanabila',
    authorInitials: 'AN',
    freshnessLabel: '6h ago',
    locationLabel: 'East District · Sector 07',
    title: 'Drainage blocked after heavy rainfall',
    description:
        'Water is collecting near the crossing because the drainage looks '
        'blocked. Pedestrians are moving into the road to pass.',
    contributionLevel: 'Level 1',
    contextColorRole: FixbackSemanticColorRole.secondary,
    freshnessAge: Duration(hours: 6),
    likeCount: 9,
    shareCount: 2,
    postCount: 8,
    locationCount: 3,
    markerIcon: Icons.water_drop_outlined,
    categoryLabel: 'Drainage',
    status: HomePostStatus.confirmed,
    latitude: -6.2251,
    longitude: 106.9004,
  ),
];
