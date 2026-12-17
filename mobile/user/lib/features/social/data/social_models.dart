import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

class SocialInteractions {
  const SocialInteractions({
    required this.liked,
    required this.likeCount,
    required this.commentCount,
    required this.shareCount,
  });

  final bool liked;
  final int likeCount;
  final int commentCount;
  final int shareCount;

  factory SocialInteractions.fromJson(Map<String, dynamic> json) {
    int readCount(String key) {
      final value = json[key];
      if (value is! num || value < 0) {
        throw const FormatException('Invalid social interaction count.');
      }
      return value.toInt();
    }

    return SocialInteractions(
      liked: json['liked'] == true,
      likeCount: readCount('like_count'),
      commentCount: readCount('comment_count'),
      shareCount: readCount('share_count'),
    );
  }
}

class SocialComment {
  const SocialComment({
    required this.id,
    required this.authorUsername,
    required this.authorInitials,
    required this.message,
    required this.createdAt,
  });

  final String id;
  final String authorUsername;
  final String authorInitials;
  final String message;
  final DateTime createdAt;

  factory SocialComment.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.tryParse(json['created_at'] as String? ?? '');
    if (createdAt == null) {
      throw const FormatException('Invalid social comment timestamp.');
    }
    return SocialComment(
      id: json['id'] as String? ?? '',
      authorUsername: json['author_username'] as String? ?? 'user',
      authorInitials: json['author_initials'] as String? ?? '?',
      message: json['message'] as String? ?? '',
      createdAt: createdAt.toLocal(),
    );
  }
}

class SocialPublicProfile {
  const SocialPublicProfile({
    required this.username,
    required this.locationLabel,
    required this.connectionState,
    required this.postsCount,
    required this.contributionsCount,
    required this.connectionsCount,
    required this.impactCount,
  });

  final String username;
  final String locationLabel;
  final String connectionState;
  final int postsCount;
  final int contributionsCount;
  final int connectionsCount;
  final int impactCount;

  bool get isSelf => connectionState == 'SELF';
  bool get isConnected => connectionState == 'CONNECTED';
  bool get isConnectionPending =>
      connectionState == 'OUTGOING_PENDING' ||
      connectionState == 'INCOMING_PENDING';

  HomeProfilePreviewData toHomeProfilePreview({String fallbackInitials = '?'}) {
    return HomeProfilePreviewData(
      username: username,
      initials: _initials(username, fallbackInitials),
      locationLabel: locationLabel.isEmpty ? 'Location not set' : locationLabel,
      levelLabel: 'Level —',
      statistics: ProfileStatistics(
        posts: _publicSnapshot(postsCount),
        contributions: _publicSnapshot(contributionsCount),
        connections: _publicSnapshot(connectionsCount),
        impact: _publicSnapshot(impactCount),
        isSeasonComparisonVisible: false,
      ),
      isConnected: isConnected,
      isConnectionPending: isConnectionPending,
      isOwner: isSelf,
    );
  }

  factory SocialPublicProfile.fromJson(Map<String, dynamic> json) {
    final statisticsRaw = json['statistics'];
    final statistics = statisticsRaw is Map
        ? Map<String, dynamic>.from(statisticsRaw)
        : const <String, dynamic>{};
    int count(String key) {
      final value = statistics[key];
      if (value is! num || value < 0) {
        throw const FormatException('Invalid public profile statistic.');
      }
      return value.toInt();
    }

    return SocialPublicProfile(
      username: json['username'] as String? ?? '',
      locationLabel: json['location_label'] as String? ?? '',
      connectionState: json['connection_state'] as String? ?? 'NONE',
      postsCount: count('posts_count'),
      contributionsCount: count('contributions_count'),
      connectionsCount: count('connections_count'),
      impactCount: count('impact_count'),
    );
  }
}

ProfileStatisticSnapshot _publicSnapshot(int count) => ProfileStatisticSnapshot(
  displayCount: count,
  seasonActual: null,
  seasonBaseline: null,
);

String _initials(String username, String fallback) {
  final parts = username
      .split(RegExp(r'[._\s-]+'))
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.length > 1) {
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
  if (username.length > 1) return username.substring(0, 2).toUpperCase();
  return fallback;
}
