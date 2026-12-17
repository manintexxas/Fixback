import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

enum HomePostStatus {
  cycle,
  confirmed,
  fixed,
  archived,
}

extension HomePostStatusLabel on HomePostStatus {
  String get label => switch (this) {
    HomePostStatus.cycle => 'In progress',
    HomePostStatus.confirmed => 'Confirmed',
    HomePostStatus.fixed => 'Fixed',
    HomePostStatus.archived => 'Archived',
  };
}

class HomePreviewPostData {
  const HomePreviewPostData({
    required this.username,
    required this.authorInitials,
    required this.freshnessLabel,
    required this.locationLabel,
    required this.title,
    required this.description,
    required this.contributionLevel,
    required this.contextColorRole,
    required this.freshnessAge,
    required this.likeCount,
    required this.shareCount,
    required this.postCount,
    required this.locationCount,
    required this.markerIcon,
    this.categoryLabel = 'Civic issue',
    this.status = HomePostStatus.cycle,
    this.latitude,
    this.longitude,
    this.id,
    this.imageBytes,
    this.isLivePost = false,
  }) : assert((latitude == null) == (longitude == null)),
       assert(latitude == null || (latitude >= -90 && latitude <= 90)),
       assert(longitude == null || (longitude >= -180 && longitude <= 180));

  final String username;
  final String authorInitials;
  final String freshnessLabel;
  final String locationLabel;
  final String title;
  final String description;
  final String contributionLevel;
  final FixbackSemanticColorRole contextColorRole;
  final Duration freshnessAge;
  final int likeCount;
  final int shareCount;
  final int postCount;
  final int locationCount;
  final IconData markerIcon;
  final String categoryLabel;
  final HomePostStatus status;
  final double? latitude;
  final double? longitude;
  final String? id;
  final Uint8List? imageBytes;
  final bool isLivePost;

  bool get hasLocation => latitude != null && longitude != null;

  String get transitionTag => id == null || id!.isEmpty
      ? 'home-post-container-$username-${title.hashCode}'
      : 'home-post-container-$id';

  double get freshnessStrength {
    final ageFraction = freshnessAge.inMinutes / (12 * 60);
    return (1 - ageFraction).clamp(0.2, 1.0).toDouble();
  }

  /// Mirrors the Map marker's bright / normal / dim category saturation.
  double get freshnessSaturation {
    if (freshnessAge < const Duration(hours: 12)) return 1;
    if (freshnessAge < const Duration(hours: 24)) return 0.62;
    return 0.24;
  }
}
