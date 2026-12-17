import 'chat_api.dart';
import 'chat_models.dart';

/// Feature-level repository. Widgets and controllers depend on this boundary
/// rather than on URL paths or the shared HTTP client.
class ChatRepository {
  const ChatRepository(this._api);

  final ChatApi _api;

  Future<List<ChatRecipient>> findRecipients(String query) =>
      _api.findRecipients(query);

  Future<List<ChatRecipient>> findConnectionRecipients(String query) =>
      _api.findConnectionRecipients(query);

  Future<ChatConversation> createOrGetDirectConversation(String participantId) =>
      _api.createOrGetDirectConversation(participantId);

  Future<ChatPage<ChatConversation>> listConversations({
    int limit = 20,
    String? cursor,
  }) => _api.listConversations(limit: limit, cursor: cursor);

  Future<ChatPage<ChatMessage>> listMessages(
    String conversationId, {
    int limit = 20,
    String? cursor,
  }) => _api.listMessages(conversationId, limit: limit, cursor: cursor);

  Future<ChatMessage> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String body,
  }) => _api.sendMessage(
    conversationId: conversationId,
    clientMessageId: clientMessageId,
    body: body,
  );

  Future<ChatConnection> requestConnection(String recipientID) =>
      _api.requestConnection(recipientID);

  Future<ChatConnection> acceptConnection(String connectionID) =>
      _api.acceptConnection(connectionID);

  Future<void> declineConnection(String connectionID) =>
      _api.declineConnection(connectionID);

  Future<void> disconnectConnection(String connectionID) =>
      _api.disconnectConnection(connectionID);

  Future<void> markConversationRead(
    String conversationId, {
    required int throughSequence,
  }) => _api.markConversationRead(
    conversationId,
    throughSequence: throughSequence,
  );
}
