import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/maps/presentation/data/map_issue_cluster_previews.dart';
import 'package:user/features/maps/presentation/models/map_issue_cluster.dart';

MapIssueCluster _clusterWithAge(Duration age) {
  return MapIssueCluster(
    id: 'freshness-test',
    title: 'Freshness test report',
    categoryLabel: 'Road condition',
    categoryIcon: Icons.report_outlined,
    categoryColor: const Color(0xFF78909C),
    latitude: -6.2,
    longitude: 106.8,
    relatedPosts: [homePreviewPosts.first],
    lifecycle: MapIssueLifecycle.active,
    lastObservedAge: age,
    cycleNumber: 1,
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

    test('inactive active-cycle marker archives after five days', () {
      final cluster = _clusterWithAge(const Duration(days: 5));

      expect(cluster.freshness, MapIssueFreshness.dim);
      expect(cluster.effectiveLifecycle, MapIssueLifecycle.archived);
      expect(
        cluster.effectiveArchiveReason,
        MapIssueArchiveReason.inactive,
      );
    });
  });

  group('Community resolution confirmation', () {
    test('first distinct confirmation creates resolution pending', () {
      final active = mapIssueClusterPreviews.firstWhere(
        (cluster) => cluster.id == 'streetlight-cycle-1',
      );

      final updated = active.recordCurrentUserConfirmation();

      expect(updated.lifecycle, MapIssueLifecycle.resolutionPending);
      expect(updated.resolutionConfirmationCount, 1);
      expect(updated.hasCurrentUserConfirmed, isTrue);
      expect(updated.canCurrentUserConfirm, isFalse);
    });

    test('second distinct confirmation confirms and locks the cycle', () {
      final pending = mapIssueClusterPreviews.firstWhere(
        (cluster) => cluster.id == 'walkway-cycle-2',
      );

      final confirmed = pending.recordCurrentUserConfirmation();

      expect(confirmed.lifecycle, MapIssueLifecycle.communityConfirmed);
      expect(confirmed.effectiveLifecycle, MapIssueLifecycle.communityConfirmed);
      expect(confirmed.resolutionConfirmationCount, 2);
      expect(confirmed.hasCurrentUserConfirmed, isTrue);
      expect(confirmed.confirmedAge, Duration.zero);
      expect(confirmed.canCurrentUserConfirm, isFalse);
    });

    test('confirmed cycle rejects further confirmations', () {
      final confirmed = mapIssueClusterPreviews.firstWhere(
        (cluster) => cluster.id == 'pothole-cycle-1',
      );

      final updated = confirmed.recordCurrentUserConfirmation();

      expect(identical(updated, confirmed), isTrue);
      expect(updated.resolutionConfirmationCount, 2);
    });

    test('confirmed cycle archives after 24 hours', () {
      final confirmed = mapIssueClusterPreviews.firstWhere(
        (cluster) => cluster.id == 'pothole-cycle-1',
      );
      final expired = confirmed.copyWith(
        confirmedAge: const Duration(hours: 24),
      );

      expect(expired.effectiveLifecycle, MapIssueLifecycle.archived);
      expect(
        expired.effectiveArchiveReason,
        MapIssueArchiveReason.communityConfirmed,
      );
      expect(expired.canCurrentUserConfirm, isFalse);
    });
  });

  test('recurrence uses a new marker and keeps the previous cycle archived', () {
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
