import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/auth/data/auth_account.dart';

void main() {
  test('parses account identity and four statistics from current Profile API', () {
    final account = AuthAccount.fromApiResponse({
      'data': {
        'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'username': 'endruw',
        'location_label': 'Jakarta Timur',
        'location_cooldown': {
          'server_now': '2026-12-17T02:00:00Z',
          'last_changed_at': '2026-12-03T02:00:00Z',
          'next_available_at': '2026-12-17T02:00:00Z',
          'can_change': true,
        },
        'statistics': {
          'season_comparison_visible': true,
          'posts': {
            'display_count': 12,
            'season_actual': 12,
            'season_baseline': 10,
          },
          'contributions': {
            'display_count': 8,
            'season_actual': 8,
            'season_baseline': 9,
          },
          'connections': {
            'display_count': 17,
            'season_actual': 17,
            'season_baseline': 17,
          },
          'impact': {
            'display_count': 31,
            'season_actual': 31,
            'season_baseline': 25,
          },
        },
      },
    });

    expect(account.userID, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    expect(account.username, 'endruw');
    expect(account.locationLabel, 'Jakarta Timur');
    expect(account.locationCooldown.canChange, isTrue);
    expect(
      account.locationCooldown.nextAvailableAt,
      DateTime.utc(2026, 12, 17, 2),
    );
    expect(account.statistics.isSeasonComparisonVisible, isTrue);
    expect(account.statistics.posts.displayCount, 12);
    expect(account.statistics.posts.seasonActual, 12);
    expect(account.statistics.posts.seasonBaseline, 10);
    expect(account.statistics.contributions.displayCount, 8);
    expect(account.statistics.connections.displayCount, 17);
    expect(account.statistics.impact.displayCount, 31);
  });

  test('respects backend hiding Season comparison before day eight', () {
    final response = {
      'data': {
        'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'username': 'endruw',
        'statistics': {
          'season_comparison_visible': false,
          'posts': {'display_count': 12, 'season_actual': 1, 'season_baseline': 0},
          'contributions': {'display_count': 8, 'season_actual': 1, 'season_baseline': 0},
          'connections': {'display_count': 17, 'season_actual': 1, 'season_baseline': 0},
          'impact': {'display_count': 31, 'season_actual': 1, 'season_baseline': 0},
        },
      },
    };

    final account = AuthAccount.fromApiResponse(response);
    expect(account.statistics.isSeasonComparisonVisible, isFalse);
    expect(account.statistics.posts.displayCount, 12);
  });

  test('rejects a response without statistics', () {
    expect(
      () => AuthAccount.fromApiResponse({
        'data': {
          'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'username': 'endruw',
        },
      }),
      throwsException,
    );
  });

  test('rejects a response with malformed statistic values', () {
    expect(
      () => AuthAccount.fromApiResponse({
        'data': {
          'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'username': 'endruw',
          'statistics': {
            'posts': {'display_count': -1, 'season_actual': 0, 'season_baseline': null},
            'contributions': {'display_count': 0, 'season_actual': 0, 'season_baseline': null},
            'connections': {'display_count': 0, 'season_actual': 0, 'season_baseline': null},
            'impact': {'display_count': 0, 'season_actual': 0, 'season_baseline': null},
          },
        },
      }),
      throwsException,
    );
  });
}


