import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/maps/presentation/data/map_issue_cluster_previews.dart';
import 'package:user/features/maps/presentation/models/map_issue_cluster.dart';

MapIssueCluster _clusterWithAge(
  Duration age, {
  int score = 0,
  List<String> confirmations = const [],
  List<String> proofs = const [],
  Duration? fixedAge,
}) {
  return MapIssueCluster(
    id: 'freshness-test',
    title: 'Freshness test report',
    categoryLabel: 'Road condition',
    categoryIcon: Icons.report_outlined,
    categoryColorRole: FixbackSemanticColorRole.primary,
    latitude: -6.2,
    longitude: 106.8,
    relatedPosts: [homePreviewPosts.first],
    lastObservedAge: age,
    cycleNumber: 1,
    resolutionScore: score,
    confirmationContributors: confirmations,
    proofContributors: proofs,
    fixedAge: fixedAge,
  );
}

void main() {
  group('Map issue freshness', () {
    test('bright is used below 12 hours', () {
      expect(
        _clusterWithAge(const Duration(hours: 11, minutes: 59)).freshness,
        MapIssueFreshness.bright,
      );
    });

    test('normal begins at 12 hours and ends before 24 hours', () {
      expect(
        _clusterWithAge(const Duration(hours: 12)).freshness,
        MapIssueFreshness.normal,
      );
      expect(
        _clusterWithAge(const Duration(hours: 23, minutes: 59)).freshness,
        MapIssueFreshness.normal,
      );
    });

    test('dim begins at 24 hours', () {
      expect(
        _clusterWithAge(const Duration(hours: 24)).freshness,
        MapIssueFreshness.dim,
      );
    });

    test('inactive cycle archives after five days', () {
      final cluster = _clusterWithAge(const Duration(days: 5));

      expect(cluster.freshness, MapIssueFreshness.dim);
      expect(cluster.effectiveLifecycle, MapIssueLifecycle.archived);
      expect(
        cluster.effectiveArchiveReason,
        MapIssueArchiveReason.inactive,
      );
    });
  });

  group('Two-phase repair confirmation', () {
    test('one unique confirmation adds one point', () {
      final active = _clusterWithAge(const Duration(hours: 2));

      final updated = active.recordCurrentUserConfirmation(
        username: 'user-01',
      );

      expect(updated.resolutionScore, 1);
      expect(
        updated.confirmationStage,
        MapIssueConfirmationStage.initialConfirmation,
      );
      expect(updated.effectiveLifecycle, MapIssueLifecycle.cycle);
      expect(updated.canCurrentUserConfirm, isTrue);
    });

    test('same user cannot contribute twice', () {
      final first = _clusterWithAge(
        const Duration(hours: 2),
      ).recordCurrentUserConfirmation(username: 'user-01');
      final duplicate = first.recordCurrentUserConfirmation(
        username: 'user-01',
      );

      expect(identical(duplicate, first), isTrue);
      expect(duplicate.resolutionScore, 1);
    });

    test('validated proof adds ten points and starts phase two', () {
      final active = _clusterWithAge(const Duration(hours: 2));

      final updated = active.recordValidRepairProof(
        username: 'proof-owner',
      );

      expect(updated.resolutionScore, 10);
      expect(updated.hasValidRepairProof, isTrue);
      expect(
        updated.confirmationStage,
        MapIssueConfirmationStage.independentVerification,
      );
      expect(updated.effectiveLifecycle, MapIssueLifecycle.confirmed);
      expect(updated.canCurrentUserUploadProof, isFalse);
    });

    test('proof contributor cannot also confirm the same cycle', () {
      final withProof = _clusterWithAge(
        const Duration(hours: 2),
      ).recordValidRepairProof(username: 'same-user');

      final duplicate = withProof.recordCurrentUserConfirmation(
        username: 'same-user',
      );

      expect(identical(duplicate, withProof), isTrue);
      expect(duplicate.resolutionScore, 10);
    });

    test('proof fills only the remaining points in phase one', () {
      var cluster = _clusterWithAge(const Duration(hours: 2));

      for (var index = 1; index <= 9; index++) {
        cluster = cluster.recordCurrentUserConfirmation(
          username: 'phase-one-$index',
        );
      }

      final withProof = cluster.recordValidRepairProof(
        username: 'proof-owner',
      );

      expect(cluster.resolutionScore, 9);
      expect(withProof.resolutionScore, 10);
      expect(
        withProof.confirmationStage,
        MapIssueConfirmationStage.independentVerification,
      );
      expect(withProof.effectiveLifecycle, MapIssueLifecycle.confirmed);
    });

    test('confirmation after proof adds one independent point', () {
      final withProof = _clusterWithAge(
        const Duration(hours: 2),
      ).recordValidRepairProof(username: 'proof-owner');

      final verified = withProof.recordCurrentUserConfirmation(
        username: 'verifier-01',
      );

      expect(verified.resolutionScore, 11);
      expect(
        verified.confirmationStage,
        MapIssueConfirmationStage.independentVerification,
      );
      expect(verified.canCurrentUserConfirm, isTrue);
    });

    test('twenty unique confirmations reach Fix', () {
      var cluster = _clusterWithAge(const Duration(hours: 2));

      for (var index = 1; index <= 20; index++) {
        cluster = cluster.recordCurrentUserConfirmation(
          username: 'user-$index',
        );
      }

      expect(cluster.resolutionScore, 20);
      expect(
        cluster.confirmationStage,
        MapIssueConfirmationStage.completed,
      );
      expect(cluster.effectiveLifecycle, MapIssueLifecycle.fixed);
      expect(cluster.canCurrentUserConfirm, isFalse);
      expect(cluster.fixedAge, Duration.zero);
    });

    test('one valid proof and ten unique verifiers reach Fix', () {
      var cluster = _clusterWithAge(
        const Duration(hours: 2),
      ).recordValidRepairProof(username: 'proof-owner');

      for (var index = 1; index <= 10; index++) {
        cluster = cluster.recordCurrentUserConfirmation(
          username: 'verifier-$index',
        );
      }

      expect(cluster.resolutionScore, 20);
      expect(cluster.effectiveLifecycle, MapIssueLifecycle.fixed);
      expect(cluster.confirmationContributors.length, 10);
      expect(cluster.proofContributors, ['proof-owner']);
    });

    test('fixed cycle moves to history after 24 hours', () {
      final fixed = _clusterWithAge(
        const Duration(hours: 2),
        score: 20,
        confirmations: const ['user-01'],
        proofs: const ['proof-owner'],
        fixedAge: const Duration(hours: 24),
      );

      expect(fixed.effectiveLifecycle, MapIssueLifecycle.archived);
      expect(
        fixed.effectiveArchiveReason,
        MapIssueArchiveReason.fixed,
      );
      expect(fixed.canCurrentUserConfirm, isFalse);
    });
  });

  test('recurrence creates a new cycle and preserves the previous record', () {
    final current = mapIssueClusterPreviews.firstWhere(
      (cluster) => cluster.id == 'walkway-cycle-2',
    );
    final previous = mapIssueClusterPreviews.firstWhere(
      (cluster) => cluster.id == 'walkway-cycle-1',
    );

    expect(current.previousCycleId, previous.id);
    expect(current.id, isNot(previous.id));
    expect(current.cycleNumber, 2);
    expect(current.latitude, previous.latitude);
    expect(current.longitude, previous.longitude);
    expect(current.isArchived, isFalse);
    expect(previous.isArchived, isTrue);
    expect(
      previous.effectiveArchiveReason,
      MapIssueArchiveReason.fixed,
    );
  });

  test('filter button cycles through semantic states', () {
    expect(MapIssueFilter.all.next, MapIssueFilter.cycle);
    expect(MapIssueFilter.cycle.next, MapIssueFilter.confirmed);
    expect(MapIssueFilter.confirmed.next, MapIssueFilter.fix);
    expect(MapIssueFilter.fix.next, MapIssueFilter.archive);
    expect(MapIssueFilter.archive.next, MapIssueFilter.all);
  });

  test('All excludes archived issues while Fix retains fixed history', () {
    final active = mapIssueClusterPreviews.firstWhere(
      (cluster) => cluster.id == 'walkway-cycle-2',
    );
    final fixedArchive = mapIssueClusterPreviews.firstWhere(
      (cluster) => cluster.id == 'walkway-cycle-1',
    );
    final expiredArchive = mapIssueClusterPreviews.firstWhere(
      (cluster) => cluster.id == 'streetlight-cycle-0',
    );

    expect(MapIssueFilter.all.includes(active), isTrue);
    expect(MapIssueFilter.all.includes(fixedArchive), isFalse);
    expect(MapIssueFilter.all.includes(expiredArchive), isFalse);
    expect(MapIssueFilter.fix.includes(fixedArchive), isFalse);
    expect(MapIssueFilter.fix.includes(expiredArchive), isFalse);
    expect(MapIssueFilter.archive.includes(fixedArchive), isTrue);
    expect(MapIssueFilter.archive.includes(expiredArchive), isTrue);
  });

  test('every preview cluster has post relationships', () {
    expect(mapIssueClusterPreviews, isNotEmpty);
    for (final cluster in mapIssueClusterPreviews) {
      expect(cluster.relatedPosts, isNotEmpty);
      expect(cluster.latitude, inInclusiveRange(-90, 90));
      expect(cluster.longitude, inInclusiveRange(-180, 180));
    }
  });
}
