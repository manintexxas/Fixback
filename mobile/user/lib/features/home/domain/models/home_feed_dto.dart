import '../../domain/models/home_models.dart';
import 'json_reader.dart';

class HomeFeedDto {
  const HomeFeedDto({required this.generatedAt, required this.tickets});

  final DateTime generatedAt;
  final List<HomeTicketDto> tickets;

  factory HomeFeedDto.fromJson(Map<String, dynamic> envelope) {
    final data = JsonReader.object(envelope['data'], 'data');

    final tickets = JsonReader.list(data['tickets'], 'data.tickets');

    return HomeFeedDto(
      generatedAt: JsonReader.dateTime(
        data['generated_at'],
        'data.generated_at',
      ),
      tickets: tickets.map((item) {
        return HomeTicketDto.fromJson(
          JsonReader.object(item, 'data.tickets[]'),
        );
      }).toList(),
    );
  }

  HomeFeed toDomain() {
    return HomeFeed(
      generatedAt: generatedAt,
      tickets: tickets.map((ticket) => ticket.toDomain()).toList(),
    );
  }
}

class HomeTicketDto {
  const HomeTicketDto({
    required this.id,
    required this.title,
    required this.description,
    required this.areaLabel,
    required this.createdAt,
    required this.updatedAt,
    required this.status,
    required this.contributorCount,
    required this.contributionCount,
    required this.commentCount,
    required this.contributors,
    required this.allowedActions,
    this.imageUrl,
  });

  final String id;
  final String title;
  final String description;
  final String? imageUrl;
  final String areaLabel;

  final DateTime createdAt;
  final DateTime updatedAt;

  final TicketStatus status;

  final int contributorCount;
  final int contributionCount;
  final int commentCount;

  final List<HomeContributorDto> contributors;
  final HomeTicketActionsDto allowedActions;

  factory HomeTicketDto.fromJson(Map<String, dynamic> json) {
    final contributorsJson = JsonReader.list(
      json['contributors'] ?? [],
      'contributors',
    );

    final contributors = contributorsJson.map((item) {
      return HomeContributorDto.fromJson(
        JsonReader.object(item, 'contributors[]'),
      );
    }).toList();

    final contributorCount = json['contributor_count'] == null
        ? contributors.length
        : JsonReader.integer(json['contributor_count'], 'contributor_count');

    final actionsJson = json['allowed_actions'] == null
        ? <String, dynamic>{}
        : JsonReader.object(json['allowed_actions'], 'allowed_actions');

    return HomeTicketDto(
      id: JsonReader.string(json['id'], 'id'),
      title: JsonReader.string(json['title'], 'title'),
      description: JsonReader.string(json['description'], 'description'),
      imageUrl: JsonReader.optionalString(json['image_url'], 'image_url'),
      areaLabel: JsonReader.string(json['area_label'], 'area_label'),
      createdAt: JsonReader.dateTime(json['created_at'], 'created_at'),
      updatedAt: JsonReader.dateTime(json['updated_at'], 'updated_at'),
      status: _parseStatus(JsonReader.string(json['status'], 'status')),
      contributorCount: contributorCount,
      contributionCount: JsonReader.integer(
        json['contribution_count'] ?? 0,
        'contribution_count',
      ),
      commentCount: JsonReader.integer(
        json['comment_count'] ?? 0,
        'comment_count',
      ),
      contributors: contributors,
      allowedActions: HomeTicketActionsDto.fromJson(actionsJson),
    );
  }

  HomeTicket toDomain() {
    return HomeTicket(
      id: id,
      title: title,
      description: description,
      imageUrl: imageUrl,
      areaLabel: areaLabel,
      createdAt: createdAt,
      updatedAt: updatedAt,
      status: status,
      contributorCount: contributorCount,
      contributionCount: contributionCount,
      commentCount: commentCount,
      contributors: contributors.map((item) => item.toDomain()).toList(),
      allowedActions: allowedActions.toDomain(),
    );
  }

  static TicketStatus _parseStatus(String value) {
    switch (value.toUpperCase()) {
      case 'PROCESSING':
        return TicketStatus.processing;
      case 'UNDER_REPAIR':
        return TicketStatus.underRepair;
      case 'RESOLVED':
        return TicketStatus.resolved;
      default:
        throw FormatException('Unsupported ticket status: $value');
    }
  }
}

class HomeContributorDto {
  const HomeContributorDto({
    required this.id,
    required this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;

  factory HomeContributorDto.fromJson(Map<String, dynamic> json) {
    return HomeContributorDto(
      id: JsonReader.string(json['id'], 'contributor.id'),
      displayName: JsonReader.string(
        json['display_name'],
        'contributor.display_name',
      ),
      avatarUrl: JsonReader.optionalString(
        json['avatar_url'],
        'contributor.avatar_url',
      ),
    );
  }

  HomeContributor toDomain() {
    return HomeContributor(
      id: id,
      displayName: displayName,
      avatarUrl: avatarUrl,
    );
  }
}

class HomeTicketActionsDto {
  const HomeTicketActionsDto({
    required this.contribute,
    required this.comment,
    required this.share,
  });

  final bool contribute;
  final bool comment;
  final bool share;

  factory HomeTicketActionsDto.fromJson(Map<String, dynamic> json) {
    return HomeTicketActionsDto(
      contribute: JsonReader.booleanOrFalse(
        json['contribute'],
        'allowed_actions.contribute',
      ),
      comment: JsonReader.booleanOrFalse(
        json['comment'],
        'allowed_actions.comment',
      ),
      share: JsonReader.booleanOrFalse(json['share'], 'allowed_actions.share'),
    );
  }

  HomeTicketActions toDomain() {
    return HomeTicketActions(
      canContribute: contribute,
      canComment: comment,
      canShare: share,
    );
  }
}
