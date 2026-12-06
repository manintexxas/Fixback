enum TicketStatus { processing, underRepair, resolved }

enum TicketStatusFilter { all, processing, underRepair, resolved }

enum TicketSortOrder { latest, popular, longestWaiting }

enum LocationPresence { inRange, nearby, outOfRange, unknown }

class HomeLocation {
  const HomeLocation({
    required this.id,
    required this.name,
    required this.areaLabel,
  });

  final String id;
  final String name;
  final String areaLabel;
}

class RecentLocation {
  const RecentLocation({required this.location, required this.lastVisitedAt});

  final HomeLocation location;
  final DateTime lastVisitedAt;
}

class HomeLocationContext {
  HomeLocationContext({
    required this.selectedLocation,
    required this.presence,
    List<RecentLocation> recentLocations = const [],
  }) : recentLocations = List.unmodifiable(recentLocations);

  final HomeLocation selectedLocation;
  final LocationPresence presence;
  final List<RecentLocation> recentLocations;
}

class HomeContributor {
  const HomeContributor({
    required this.id,
    required this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
}

class HomeTicketActions {
  const HomeTicketActions({
    required this.canContribute,
    required this.canComment,
    required this.canShare,
  });

  final bool canContribute;
  final bool canComment;
  final bool canShare;
}

class HomeTicket {
  HomeTicket({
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
    required this.allowedActions,
    List<HomeContributor> contributors = const [],
    this.imageUrl,
  }) : contributors = List.unmodifiable(contributors);

  final String id;
  final String title;
  final String description;
  final String? imageUrl;
  final String areaLabel;

  final DateTime createdAt;
  final DateTime updatedAt;

  final TicketStatus status;

  final List<HomeContributor> contributors;
  final int contributorCount;
  final int contributionCount;
  final int commentCount;

  final HomeTicketActions allowedActions;
}

class HomeFeed {
  HomeFeed({required this.generatedAt, List<HomeTicket> tickets = const []})
    : tickets = List.unmodifiable(tickets);

  final DateTime generatedAt;
  final List<HomeTicket> tickets;
}
