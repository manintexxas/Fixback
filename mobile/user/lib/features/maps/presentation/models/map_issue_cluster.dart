import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/home/presentation/models/home_preview_post.dart';

enum MapIssueLifecycle { cycle, confirmed, fixed, archived }
enum MapIssueFreshness { bright, normal, dim }
enum MapIssueArchiveReason { fixed, inactive }
enum MapIssueFilter { all, cycle, confirmed, fix, archive }

extension MapIssueFilterBehavior on MapIssueFilter {
  MapIssueFilter get next => switch (this) {
        MapIssueFilter.all => MapIssueFilter.cycle,
        MapIssueFilter.cycle => MapIssueFilter.confirmed,
        MapIssueFilter.confirmed => MapIssueFilter.fix,
        MapIssueFilter.fix => MapIssueFilter.archive,
        MapIssueFilter.archive => MapIssueFilter.all,
      };

  bool includes(MapIssueCluster cluster) {
    final lifecycle = cluster.effectiveLifecycle;
    return switch (this) {
      MapIssueFilter.all => !cluster.isArchived,
      MapIssueFilter.cycle => lifecycle == MapIssueLifecycle.cycle,
      MapIssueFilter.confirmed => lifecycle == MapIssueLifecycle.confirmed,
      MapIssueFilter.fix => lifecycle == MapIssueLifecycle.fixed,
      MapIssueFilter.archive => lifecycle == MapIssueLifecycle.archived,
    };
  }
}
enum MapIssueConfirmationStage {
  initialConfirmation,
  independentVerification,
  completed,
}

class MapIssueCluster {
  const MapIssueCluster({
    required this.id,
    required this.title,
    required this.categoryLabel,
    required this.categoryIcon,
    required this.categoryColorRole,
    required this.latitude,
    required this.longitude,
    required this.relatedPosts,
    required this.lastObservedAge,
    required this.cycleNumber,
    this.resolutionScore = 0,
    this.confirmationContributors = const [],
    this.proofContributors = const [],
    this.fixedAge,
    this.archiveReason,
    this.previousCycleId,
  }) : assert(relatedPosts.length > 0),
       assert(latitude >= -90 && latitude <= 90),
       assert(longitude >= -180 && longitude <= 180),
       assert(resolutionScore >= 0 && resolutionScore <= maximumResolutionScore),
       assert(cycleNumber > 0),
       assert(resolutionScore < maximumResolutionScore || fixedAge != null);

  static const maximumResolutionScore = 20;
  static const firstPhaseThreshold = 10;
  static const confirmationWeight = 1;
  static const validProofWeight = 10;
  static const fixedArchiveDuration = Duration(hours: 24);
  static const inactivityArchiveDuration = Duration(days: 5);
  static const brightFreshnessDuration = Duration(hours: 12);
  static const normalFreshnessDuration = Duration(hours: 24);

  final String id;
  final String title;
  final String categoryLabel;
  final IconData categoryIcon;
  final FixbackSemanticColorRole categoryColorRole;
  final double latitude;
  final double longitude;
  final List<HomePreviewPostData> relatedPosts;
  final Duration lastObservedAge;
  final int cycleNumber;
  final int resolutionScore;
  final List<String> confirmationContributors;
  final List<String> proofContributors;
  final Duration? fixedAge;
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

  MapIssueConfirmationStage get confirmationStage {
    if (resolutionScore >= maximumResolutionScore) {
      return MapIssueConfirmationStage.completed;
    }
    if (resolutionScore >= firstPhaseThreshold) {
      return MapIssueConfirmationStage.independentVerification;
    }
    return MapIssueConfirmationStage.initialConfirmation;
  }

  MapIssueLifecycle get effectiveLifecycle {
    if (archiveReason != null) return MapIssueLifecycle.archived;

    if (resolutionScore >= maximumResolutionScore) {
      if (fixedAge != null && fixedAge! >= fixedArchiveDuration) {
        return MapIssueLifecycle.archived;
      }
      return MapIssueLifecycle.fixed;
    }

    if (lastObservedAge >= inactivityArchiveDuration) {
      return MapIssueLifecycle.archived;
    }

    if (resolutionScore >= firstPhaseThreshold) {
      return MapIssueLifecycle.confirmed;
    }

    return MapIssueLifecycle.cycle;
  }

  MapIssueArchiveReason? get effectiveArchiveReason {
    if (archiveReason != null) return archiveReason;
    if (effectiveLifecycle != MapIssueLifecycle.archived) return null;

    if (resolutionScore >= maximumResolutionScore) {
      return MapIssueArchiveReason.fixed;
    }
    return MapIssueArchiveReason.inactive;
  }

  bool get isArchived => effectiveLifecycle == MapIssueLifecycle.archived;
  bool get hasValidRepairProof => proofContributors.isNotEmpty;

  bool get hasCurrentUserContributed =>
      confirmationContributors.contains('you') ||
      proofContributors.contains('you');

  bool get canCurrentUserConfirm =>
      !isArchived &&
      resolutionScore < maximumResolutionScore &&
      !hasCurrentUserContributed;

  bool get canCurrentUserUploadProof =>
      !isArchived &&
      resolutionScore < firstPhaseThreshold &&
      !hasValidRepairProof &&
      !hasCurrentUserContributed;

  Duration get timeUntilArchive {
    if (effectiveLifecycle == MapIssueLifecycle.fixed && fixedAge != null) {
      final remaining = fixedArchiveDuration - fixedAge!;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    if (effectiveLifecycle == MapIssueLifecycle.cycle ||
        effectiveLifecycle == MapIssueLifecycle.confirmed) {
      final remaining = inactivityArchiveDuration - lastObservedAge;
      return remaining.isNegative ? Duration.zero : remaining;
    }

    return Duration.zero;
  }

  MapIssueCluster recordCurrentUserConfirmation({String username = 'you'}) {
    if (!canCurrentUserConfirm || _hasContributed(username)) return this;

    final nextScore = (resolutionScore + confirmationWeight)
        .clamp(0, maximumResolutionScore)
        .toInt();
    return copyWith(
      resolutionScore: nextScore,
      confirmationContributors: List<String>.unmodifiable([
        ...confirmationContributors,
        username,
      ]),
      fixedAge: nextScore == maximumResolutionScore ? Duration.zero : null,
    );
  }

  /// Call only after submitted repair evidence has passed validation.
  MapIssueCluster recordValidRepairProof({String username = 'you'}) {
    if (!canCurrentUserUploadProof || _hasContributed(username)) return this;

    final nextScore = (resolutionScore + validProofWeight)
        .clamp(0, firstPhaseThreshold)
        .toInt();
    return copyWith(
      resolutionScore: nextScore,
      proofContributors: List<String>.unmodifiable([
        ...proofContributors,
        username,
      ]),
      fixedAge: nextScore == maximumResolutionScore ? Duration.zero : null,
    );
  }

  bool _hasContributed(String username) =>
      confirmationContributors.contains(username) ||
      proofContributors.contains(username);

  MapIssueCluster copyWith({
    int? resolutionScore,
    List<String>? confirmationContributors,
    List<String>? proofContributors,
    Duration? fixedAge,
  }) {
    return MapIssueCluster(
      id: id,
      title: title,
      categoryLabel: categoryLabel,
      categoryIcon: categoryIcon,
      categoryColorRole: categoryColorRole,
      latitude: latitude,
      longitude: longitude,
      relatedPosts: relatedPosts,
      lastObservedAge: lastObservedAge,
      cycleNumber: cycleNumber,
      resolutionScore: resolutionScore ?? this.resolutionScore,
      confirmationContributors:
          confirmationContributors ?? this.confirmationContributors,
      proofContributors: proofContributors ?? this.proofContributors,
      fixedAge: fixedAge ?? this.fixedAge,
      archiveReason: archiveReason,
      previousCycleId: previousCycleId,
    );
  }
}
