import '../../../core/network/api_exception.dart';

class ChatConnection {
  const ChatConnection({
    required this.id,
    required this.requestedByUserId,
    required this.status,
    required this.requestedAt,
  });

  final String id;
  final String requestedByUserId;
  final String status;
  final DateTime requestedAt;

  factory ChatConnection.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final requestedBy = json['requested_by_user_id'];
    final status = json['status'];
    final rawRequestedAt = json['requested_at'];
    final requestedAt = rawRequestedAt is String
        ? DateTime.tryParse(rawRequestedAt)
        : null;
    if (id is! String ||
        requestedBy is! String ||
        status is! String ||
        requestedAt == null) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return ChatConnection(
      id: id,
      requestedByUserId: requestedBy,
      status: status,
      requestedAt: requestedAt.toUtc(),
    );
  }
}

class ChatRecipient {
  const ChatRecipient({required this.userId, required this.username});

  final String userId;
  final String username;

  factory ChatRecipient.fromJson(Map<String, dynamic> json) {
    final userId = json['user_id'];
    final username = json['username'];
    if (userId is! String || username is! String) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return ChatRecipient(userId: userId, username: username);
  }
}

class ChatMessagePreview {
  const ChatMessagePreview({
    required this.senderId,
    required this.body,
    required this.sequence,
    required this.createdAt,
  });

  final String senderId;
  final String body;
  final int sequence;
  final DateTime createdAt;

  factory ChatMessagePreview.fromJson(Map<String, dynamic> json) {
    final senderId = json['sender_id'];
    final body = json['body'];
    final rawSequence = json['sequence'];
    final sequence = rawSequence is num ? rawSequence.toInt() : null;
    final rawCreatedAt = json['created_at'];
    final createdAt = rawCreatedAt is String
        ? DateTime.tryParse(rawCreatedAt)
        : null;
    if (senderId is! String || body is! String || sequence == null ||
        sequence <= 0 || createdAt == null) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return ChatMessagePreview(
      senderId: senderId,
      body: body,
      sequence: sequence,
      createdAt: createdAt.toUtc(),
    );
  }
}

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.otherParticipant,
    required this.unreadCount,
    required this.createdAt,
    required this.activityAt,
    this.lastMessage,
    this.isConnected = true,
  });

  final String id;
  final ChatRecipient otherParticipant;
  final ChatMessagePreview? lastMessage;
  final int unreadCount;
  final DateTime createdAt;
  final DateTime activityAt;
  final bool isConnected;

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final other = json['other_participant'];
    final unread = json['unread_count'];
    final rawIsConnected = json['is_connected'];
    final isConnected = rawIsConnected is bool ? rawIsConnected : true;
    final rawCreatedAt = json['created_at'];
    final rawActivityAt = json['activity_at'];
    final createdAt = rawCreatedAt is String
        ? DateTime.tryParse(rawCreatedAt)
        : null;
    final activityAt = rawActivityAt is String
        ? DateTime.tryParse(rawActivityAt)
        : null;

    if (id is! String ||
        other is! Map ||
        unread is! num ||
        createdAt == null ||
        activityAt == null) {
      throw const ApiException(code: 'invalid_server_response');
    }

    ChatMessagePreview? lastMessage;
    final rawLastMessage = json['last_message'];
    if (rawLastMessage != null) {
      if (rawLastMessage is! Map) {
        throw const ApiException(code: 'invalid_server_response');
      }
      lastMessage = ChatMessagePreview.fromJson(
        Map<String, dynamic>.from(rawLastMessage),
      );
    }

    return ChatConversation(
      id: id,
      otherParticipant: ChatRecipient.fromJson(
        Map<String, dynamic>.from(other),
      ),
      unreadCount: unread.toInt(),
      createdAt: createdAt.toUtc(),
      activityAt: activityAt.toUtc(),
      lastMessage: lastMessage,
      isConnected: isConnected,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.body,
    required this.sequence,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String body;
  final int sequence;
  final DateTime createdAt;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final conversationId = json['conversation_id'];
    final senderId = json['sender_id'];
    final body = json['body'];
    final rawSequence = json['sequence'];
    final sequence = rawSequence is num ? rawSequence.toInt() : null;
    final rawCreatedAt = json['created_at'];
    final createdAt = rawCreatedAt is String
        ? DateTime.tryParse(rawCreatedAt)
        : null;

    if (id is! String ||
        conversationId is! String ||
        senderId is! String ||
        body is! String ||
        sequence == null ||
        sequence <= 0 ||
        createdAt == null) {
      throw const ApiException(code: 'invalid_server_response');
    }

    return ChatMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      body: body,
      sequence: sequence,
      createdAt: createdAt.toUtc(),
    );
  }
}

class ChatPage<T> {
  const ChatPage({required this.items, this.nextCursor});

  final List<T> items;
  final String? nextCursor;
}

Map<String, dynamic> chatReadMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const ApiException(code: 'invalid_server_response');
}

List<T> chatReadList<T>(
  Object? value,
  T Function(Map<String, dynamic>) parse,
) {
  if (value is! List) {
    throw const ApiException(code: 'invalid_server_response');
  }
  return value
      .map((item) => parse(chatReadMap(item)))
      .toList(growable: false);
}

String? chatReadCursor(Map<String, dynamic> response) {
  final value = response['next_cursor'];
  if (value == null) return null;
  if (value is String) return value;
  throw const ApiException(code: 'invalid_server_response');
}
