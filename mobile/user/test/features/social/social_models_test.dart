import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/social/data/social_models.dart';

void main() {
  test('interaction snapshot parses counts and liked state', () {
    final result = SocialInteractions.fromJson({
      'liked': true,
      'like_count': 8,
      'comment_count': 3,
      'share_count': 2,
    });

    expect(result.liked, isTrue);
    expect(result.likeCount, 8);
    expect(result.commentCount, 3);
    expect(result.shareCount, 2);
  });

  test('public profile keeps cumulative counts and hides Season comparison', () {
    final result = SocialPublicProfile.fromJson({
      'username': 'mayaputri',
      'location_label': 'North District',
      'connection_state': 'OUTGOING_PENDING',
      'statistics': {
        'posts_count': 18,
        'contributions_count': 24,
        'connections_count': 17,
        'impact_count': 31,
      },
    });

    final profile = result.toHomeProfilePreview();

    expect(profile.username, 'mayaputri');
    expect(profile.isConnectionPending, isTrue);
    expect(profile.isConnected, isFalse);
    expect(profile.statistics.posts.displayCount, 18);
    expect(profile.statistics.posts.seasonActual, isNull);
    expect(profile.statistics.posts.seasonBaseline, isNull);
    expect(profile.statistics.isSeasonComparisonVisible, isFalse);
  });

  test('self profile cannot be connected to itself', () {
    final result = SocialPublicProfile.fromJson({
      'username': 'endruw',
      'location_label': '',
      'connection_state': 'SELF',
      'statistics': {
        'posts_count': 0,
        'contributions_count': 0,
        'connections_count': 0,
        'impact_count': 0,
      },
    });

    final profile = result.toHomeProfilePreview();

    expect(profile.isOwner, isTrue);
    expect(profile.isConnected, isFalse);
    expect(profile.isConnectionPending, isFalse);
    expect(profile.locationLabel, 'Location not set');
  });
}
