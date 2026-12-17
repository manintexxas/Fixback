class UserNotification {
  const UserNotification({
    required this.id,
    required this.eventType,
    required this.category,
    required this.payload,
    required this.createdAt,
    required this.readAt,
    this.actorUserId,
    this.actorUsername,
    this.resourceType,
    this.resourceId,
  });

  final String id;
  final String eventType;
  final String category;
  final String? actorUserId;
  final String? actorUsername;
  final String? resourceType;
  final String? resourceId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isUnread => readAt == null;

  factory UserNotification.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final eventType = json['event_type'];
    final category = json['category'];
    final createdAtRaw = json['created_at'];
    final readAtRaw = json['read_at'];
    final rawPayload = json['payload'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw)
        : null;
    final readAt = readAtRaw is String ? DateTime.tryParse(readAtRaw) : null;

    if (id is! String ||
        id.isEmpty ||
        eventType is! String ||
        eventType.isEmpty ||
        category is! String ||
        (category != 'SOCIAL' && category != 'SYSTEM') ||
        createdAt == null ||
        (readAtRaw != null && readAt == null) ||
        rawPayload is! Map) {
      throw const FormatException('Malformed notification record.');
    }

    return UserNotification(
      id: id,
      eventType: eventType,
      category: category,
      actorUserId: _optionalString(json['actor_user_id']),
      actorUsername: _optionalString(json['actor_username']),
      resourceType: _optionalString(json['resource_type']),
      resourceId: _optionalString(json['resource_id']),
      payload: Map<String, dynamic>.from(rawPayload),
      createdAt: createdAt.toUtc(),
      readAt: readAt?.toUtc(),
    );
  }

  static String? _optionalString(Object? value) {
    if (value == null) return null;
    if (value is! String || value.isEmpty) {
      throw const FormatException('Malformed optional notification field.');
    }
    return value;
  }
}

class NotificationInbox {
  const NotificationInbox({
    required this.items,
    required this.unreadCount,
  });

  final List<UserNotification> items;
  final int unreadCount;

  factory NotificationInbox.fromApiResponse(Map<String, dynamic> response) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException('Missing notification inbox data.');
    }
    final data = Map<String, dynamic>.from(rawData);
    final rawItems = data['items'];
    final rawUnreadCount = data['unread_count'];
    if (rawItems is! List ||
        rawUnreadCount is! num ||
        rawUnreadCount < 0 ||
        rawUnreadCount != rawUnreadCount.toInt()) {
      throw const FormatException('Malformed notification inbox.');
    }

    return NotificationInbox(
      items: rawItems.map((item) {
        if (item is! Map) {
          throw const FormatException('Malformed notification item.');
        }
        return UserNotification.fromJson(Map<String, dynamic>.from(item));
      }).toList(growable: false),
      unreadCount: rawUnreadCount.toInt(),
    );
  }
}
