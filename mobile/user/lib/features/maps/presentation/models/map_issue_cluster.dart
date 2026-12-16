import 'package:flutter/material.dart';

import 'package:user/features/home/presentation/models/home_preview_post.dart';

enum MapIssueLifecycle {
  active,
  resolutionPending,
  communityConfirmed,
  archived,
}

enum MapIssueFreshness {
  bright,
  normal,
  dim,
}

enum MapIssueArchiveReason {
  communityConfirmed,
  inactive,
}

class MapIssueCluster {
  const MapIssueCluster({
    required this.id,
    required this.title,
    required this.categoryLabel,
    required this.categoryIcon,
    required this.categoryColor,
    required this.latitude,
    required this.longitude,
    required this.relatedPosts,
    required this.lifecycle,
    required this.lastObservedAge,
    required this.cycleNumber,
    this.resolutionConfirmationCount = 0,
    this.confirmedByUsernames = const [],
    this.hasCurrentUserConfirmed = false,
    this.confirmedAge,
    this.archiveReason,
    this.previousCycleId,
  }) : assert(relatedPosts.length > 0),
       assert(latitude >= -90 && latitude <= 90),
       assert(longitude >= -180 && longitude <= 180),
       assert(
         resolutionConfirmationCount >= 0 &&
             resolutionConfirmationCount <= confirmationThreshold,
       ),
       assert(cycleNumber > 0),
       assert(
         lifecycle != MapIssueLifecycle.communityConfirmed ||
             confirmedAge != null,
       ),
       assert(
         lifecycle != MapIssueLifecycle.archived || archiveReason != null,
       );

  static const confirmationThreshold = 2;
  static const confirmationLockDuration = Duration(hours: 24);
  static const inactivityArchiveDuration = Duration(days: 5);
  static const brightFreshnessDuration = Duration(hours: 12);
  static const normalFreshnessDuration = Duration(hours: 24);

  final String id;
  final String title;
  final String categoryLabel;
  final IconData categoryIcon;
  final Color categoryColor;
  final double latitude;
  final double longitude;
  final List<HomePreviewPostData> relatedPosts;
  final MapIssueLifecycle lifecycle;
  final Duration lastObservedAge;
  final int cycleNumber;
  final int resolutionConfirmationCount;
  final List<String> confirmedByUsernames;
  final bool hasCurrentUserConfirmed;
  final Duration? confirmedAge;
  final MapIssueArchiveReason? archiveReason;
  final String? previousCycleId;

  MapIssueFreshness get freshness {
    if (lastObservedAge < brightFreshnessDuration) {
      return MapIssueFreshness.bright;
    }
    if (lastObservedAge < normalFreshnessDuration) {
      return MapIssueFreshness.normal;
    }
    return MapIssueFreshness.dim;
  }

  MapIssueLifecycle get effectiveLifecycle {
    if (lifecycle == MapIssueLifecycle.archived) {
      return MapIssueLifecycle.archived;
    }

    if (lifecycle == MapIssueLifecycle.communityConfirmed) {
      if (confirmedAge != null &&
          confirmedAge! >= confirmationLockDuration) {
        return MapIssueLifecycle.archived;
      }
      return MapIssueLifecycle.communityConfirmed;
    }

    if (lastObservedAge >= inactivityArchiveDuration) {
      return MapIssueLifecycle.archived;
    }

    return lifecycle;
  }

  MapIssueArchiveReason? get effectiveArchiveReason {
    if (lifecycle == MapIssueLifecycle.archived) return archiveReason;
    if (effectiveLifecycle != MapIssueLifecycle.archived) return null;

    if (lifecycle == MapIssueLifecycle.communityConfirmed) {
      return MapIssueArchiveReason.communityConfirmed;
    }
    return MapIssueArchiveReason.inactive;
  }

  bool get isArchived => effectiveLifecycle == MapIssueLifecycle.archived;

  bool get canCurrentUserConfirm =>
      !isArchived &&
      (lifecycle == MapIssueLifecycle.active ||
          lifecycle == MapIssueLifecycle.resolutionPending) &&
      !hasCurrentUserConfirmed &&
      resolutionConfirmationCount < confirmationThreshold;

  Duration get timeUntilArchive {
    if (effectiveLifecycle == MapIssueLifecycle.communityConfirmed &&
        confirmedAge != null) {
      final remaining = confirmationLockDuration - confirmedAge!;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    if (lifecycle == MapIssueLifecycle.active ||
        lifecycle == MapIssueLifecycle.resolutionPending) {
      final remaining = inactivityArchiveDuration - lastObservedAge;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    return Duration.zero;
  }

  MapIssueCluster recordCurrentUserConfirmation() {
    if (!canCurrentUserConfirm) return this;

    final nextCount = resolutionConfirmationCount + 1;
    final reachesThreshold = nextCount >= confirmationThreshold;
    final nextNames = List<String>.unmodifiable([
      ...confirmedByUsernames,
      'you',
    ]);

    return copyWith(
      lifecycle: reachesThreshold
          ? MapIssueLifecycle.communityConfirmed
          : MapIssueLifecycle.resolutionPending,
      resolutionConfirmationCount: nextCount,
      confirmedByUsernames: nextNames,
      hasCurrentUserConfirmed: true,
      confirmedAge: reachesThreshold ? Duration.zero : null,
    );
  }

  MapIssueCluster copyWith({
    MapIssueLifecycle? lifecycle,
    int? resolutionConfirmationCount,
    List<String>? confirmedByUsernames,
    bool? hasCurrentUserConfirmed,
    Duration? confirmedAge,
  }) {
    return MapIssueCluster(
      id: id,
      title: title,
      categoryLabel: categoryLabel,
      categoryIcon: categoryIcon,
      categoryColor: categoryColor,
      latitude: latitude,
      longitude: longitude,
      relatedPosts: relatedPosts,
      lifecycle: lifecycle ?? this.lifecycle,
      lastObservedAge: lastObservedAge,
      cycleNumber: cycleNumber,
      resolutionConfirmationCount:
          resolutionConfirmationCount ?? this.resolutionConfirmationCount,
      confirmedByUsernames:
          confirmedByUsernames ?? this.confirmedByUsernames,
      hasCurrentUserConfirmed:
          hasCurrentUserConfirmed ?? this.hasCurrentUserConfirmed,
      confirmedAge: confirmedAge ?? this.confirmedAge,
      archiveReason: archiveReason,
      previousCycleId: previousCycleId,
    );
  }
}
