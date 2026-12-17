import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/chat_models.dart';
import '../data/chat_repository.dart';

/// State and use-case coordinator for private one-to-one Chat.
/// It is injected into AppShell only during the final integration stage.
class ChatController extends ChangeNotifier {
  ChatController({required ChatRepository repository}) : _repository = repository;

  final ChatRepository _repository;

  List<ChatConversation> _conversations = const [];
  List<ChatMessage> _messages = const [];
  String? _activeConversationId;
  String? _inboxCursor;
  String? _messageCursor;
  bool _isLoadingInbox = false;
  bool _isLoadingMessages = false;
  bool _isLoadingOlderMessages = false;
  bool _isSending = false;
  bool _hasMoreConversations = true;
  bool _hasMoreMessages = true;
  String? _inboxErrorCode;
  String? _messageErrorCode;

  List<ChatConversation> get conversations => List.unmodifiable(_conversations);
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  String? get activeConversationId => _activeConversationId;
  bool get isLoadingInbox => _isLoadingInbox;
  bool get isLoadingMessages => _isLoadingMessages;
  bool get isLoadingOlderMessages => _isLoadingOlderMessages;
  bool get isSending => _isSending;
  bool get hasMoreConversations => _hasMoreConversations;
  bool get hasMoreMessages => _hasMoreMessages;
  String? get inboxErrorCode => _inboxErrorCode;
  String? get messageErrorCode => _messageErrorCode;

  Future<void> loadInbox({bool refresh = false}) async {
    if (_isLoadingInbox) return;
    if (!refresh && !_hasMoreConversations) return;

    _isLoadingInbox = true;
    _inboxErrorCode = null;
    if (refresh) {
      _inboxCursor = null;
      _hasMoreConversations = true;
    }
    notifyListeners();

    try {
      final page = await _repository.listConversations(
        limit: 20,
        cursor: refresh ? null : _inboxCursor,
      );
      _conversations = refresh
          ? page.items
          : _mergeConversations(_conversations, page.items);
      _inboxCursor = page.nextCursor;
      _hasMoreConversations = page.nextCursor != null;
    } catch (error) {
      _inboxErrorCode = _readErrorCode(error);
      rethrow;
    } finally {
      _isLoadingInbox = false;
      notifyListeners();
    }
  }

  Future<List<ChatRecipient>> findRecipients(String query) =>
      _repository.findRecipients(query);

  Future<ChatConversation> createOrGetConversation(String participantId) async {
    final conversation =
        await _repository.createOrGetDirectConversation(participantId);
    await loadInbox(refresh: true);
    return conversation;
  }

  Future<void> openConversation(String conversationId) async {
    _activeConversationId = conversationId;
    _messages = const [];
    _messageCursor = null;
    _hasMoreMessages = true;
    _messageErrorCode = null;
    notifyListeners();

    await _repository.markConversationRead(conversationId);
    await loadMessages(refresh: true);
  }

  Future<void> loadMessages({bool refresh = false}) async {
    final conversationId = _activeConversationId;
    if (conversationId == null || _isLoadingMessages) return;
    if (!refresh && !_hasMoreMessages) return;

    _isLoadingMessages = true;
    _messageErrorCode = null;
    if (refresh) {
      _messageCursor = null;
      _hasMoreMessages = true;
    }
    notifyListeners();

    try {
      final page = await _repository.listMessages(
        conversationId,
        limit: 30,
        cursor: refresh ? null : _messageCursor,
      );
      _messages = refresh
          ? page.items
          : _mergeMessages(_messages, page.items);
      _messageCursor = page.nextCursor;
      _hasMoreMessages = page.nextCursor != null;
    } catch (error) {
      _messageErrorCode = _readErrorCode(error);
      rethrow;
    } finally {
      _isLoadingMessages = false;
      notifyListeners();
    }
  }

  Future<void> loadOlderMessages() async {
    if (_isLoadingOlderMessages || !_hasMoreMessages) return;
    _isLoadingOlderMessages = true;
    notifyListeners();
    try {
      await loadMessages();
    } finally {
      _isLoadingOlderMessages = false;
      notifyListeners();
    }
  }

  Future<ChatMessage> sendMessage(String rawBody) async {
    final conversationId = _activeConversationId;
    final body = rawBody.trim();
    if (conversationId == null) {
      throw StateError('No active chat conversation.');
    }
    if (body.isEmpty) {
      throw ArgumentError.value(rawBody, 'body', 'Message cannot be empty.');
    }
    if (_isSending) {
      throw StateError('A chat message is already being sent.');
    }

    _isSending = true;
    _messageErrorCode = null;
    notifyListeners();
    try {
      final message = await _repository.sendMessage(
        conversationId: conversationId,
        clientMessageId: _newClientMessageID(),
        body: body,
      );
      _messages = [
        message,
        ..._messages.where((item) => item.id != message.id),
      ];
      await loadInbox(refresh: true);
      return message;
    } catch (error) {
      _messageErrorCode = _readErrorCode(error);
      rethrow;
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  Future<void> markActiveConversationRead() async {
    final conversationId = _activeConversationId;
    if (conversationId == null) return;
    await _repository.markConversationRead(conversationId);
    await loadInbox(refresh: true);
  }

  static List<ChatConversation> _mergeConversations(
    List<ChatConversation> current,
    List<ChatConversation> incoming,
  ) {
    final merged = <String, ChatConversation>{
      for (final item in current) item.id: item,
      for (final item in incoming) item.id: item,
    };
    final result = merged.values.toList()
      ..sort((a, b) => b.activityAt.compareTo(a.activityAt));
    return result;
  }

  static List<ChatMessage> _mergeMessages(
    List<ChatMessage> current,
    List<ChatMessage> incoming,
  ) {
    final merged = <String, ChatMessage>{
      for (final item in current) item.id: item,
      for (final item in incoming) item.id: item,
    };
    final result = merged.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  static String _newClientMessageID() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  static String _readErrorCode(Object error) {
    final match = RegExp(r'code: ([a-zA-Z0-9_]+)').firstMatch(error.toString());
    return match?.group(1) ?? 'chat_unavailable';
  }
}
