import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'chat_models.dart';

/// Authenticated API boundary for one-to-one FIXBACK conversations.
///
/// This adapter does not depend on AppShell or the existing MessagePage.
/// UI integration is deferred until the shared application entry points are safe.
class ChatApi {
  const ChatApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider;

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<List<ChatRecipient>> findRecipients(String query) async {
    final token = await _requireAccessToken();
    final path =
        'v1/chat/recipients?${Uri(queryParameters: <String, String>{'q': query}).query}';
    final response = await _apiClient.getJson(path, bearerToken: token);
    return chatReadList(response['data'], ChatRecipient.fromJson);
  }

  Future<List<ChatRecipient>> findConnectionRecipients(String query) async {
    final token = await _requireAccessToken();
    final path =
        'v1/connections/recipients?${Uri(queryParameters: <String, String>{'q': query}).query}';
    final response = await _apiClient.getJson(path, bearerToken: token);
    return chatReadList(response['data'], ChatRecipient.fromJson);
  }

  Future<ChatConversation> createOrGetDirectConversation(
    String participantId,
  ) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/chat/conversations',
      body: <String, Object?>{'participant_id': participantId},
      bearerToken: token,
    );
    return ChatConversation.fromJson(chatReadMap(response['data']));
  }

  Future<ChatPage<ChatConversation>> listConversations({
    int limit = 20,
    String? cursor,
  }) async {
    final token = await _requireAccessToken();
    final query = <String, String>{'limit': '$limit'};
    if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
    final path =
        'v1/chat/conversations?${Uri(queryParameters: query).query}';
    final response = await _apiClient.getJson(path, bearerToken: token);
    return ChatPage<ChatConversation>(
      items: chatReadList(response['data'], ChatConversation.fromJson),
      nextCursor: chatReadCursor(response),
    );
  }

  Future<ChatPage<ChatMessage>> listMessages(
    String conversationId, {
    int limit = 20,
    String? cursor,
  }) async {
    final token = await _requireAccessToken();
    final query = <String, String>{'limit': '$limit'};
    if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
    final path =
        'v1/chat/conversations/$conversationId/messages?${Uri(queryParameters: query).query}';
    final response = await _apiClient.getJson(path, bearerToken: token);
    return ChatPage<ChatMessage>(
      items: chatReadList(response['data'], ChatMessage.fromJson),
      nextCursor: chatReadCursor(response),
    );
  }

  Future<ChatMessage> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
  }) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/chat/conversations/$conversationId/messages',
      body: <String, Object?>{
        'client_message_id': clientMessageId,
        'body': body,
      },
      bearerToken: token,
    );
    return ChatMessage.fromJson(chatReadMap(response['data']));
  }

  Future<ChatConnection> requestConnection(String recipientID) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/connections/requests',
      body: <String, Object?>{'recipient_id': recipientID},
      bearerToken: token,
    );
    return ChatConnection.fromJson(chatReadMap(response['data']));
  }

  Future<ChatConnection> acceptConnection(String connectionID) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/connections/$connectionID/accept',
      body: const <String, Object?>{},
      bearerToken: token,
    );
    return ChatConnection.fromJson(chatReadMap(response['data']));
  }

  Future<void> declineConnection(String connectionID) async {
    final token = await _requireAccessToken();
    await _apiClient.postJson(
      'v1/connections/$connectionID/decline',
      body: const <String, Object?>{},
      bearerToken: token,
    );
  }

  Future<void> disconnectConnection(String connectionID) async {
    final token = await _requireAccessToken();
    await _apiClient.delete(
      'v1/connections/$connectionID',
      bearerToken: token,
    );
  }

  /// Marks only the highest sequence returned to the conversation view as read.
  Future<void> markConversationRead(
    String conversationId, {
    required int throughSequence,
  }) async {
    final token = await _requireAccessToken();
    await _apiClient.postJson(
      'v1/chat/conversations/$conversationId/read',
      body: <String, Object?>{'through_sequence': throughSequence},
      bearerToken: token,
    );
  }

  Future<String> _requireAccessToken() async {
    final token = await _accessTokenProvider();
    if (token == null || token.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }
    return token;
  }
}
