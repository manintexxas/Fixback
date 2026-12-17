import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/message/application/chat_controller.dart';
import 'package:user/features/message/data/chat_models.dart';
import 'package:user/features/message/presentation/pages/conversation_page.dart';
import 'package:user/features/message/presentation/widgets/chat_recipient_search_sheet.dart';

/// Live inbox page. The existing mock MessagePage stays untouched until the
/// final AppShell integration step.
class MessageInboxPage extends StatefulWidget {
  const MessageInboxPage({
    required this.controller,
    required this.currentUserId,
    super.key,
  });

  final ChatController controller;
  final String currentUserId;

  @override
  State<MessageInboxPage> createState() => _MessageInboxPageState();
}

class _MessageInboxPageState extends State<MessageInboxPage> {
  late final TextEditingController _searchController;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    unawaited(_loadInbox());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInbox() async {
    try {
      await widget.controller.loadInbox(refresh: true);
    } catch (_) {
      // The controller exposes a stable error code for the page state.
    }
  }

  List<ChatConversation> _visibleConversations(
    List<ChatConversation> conversations,
  ) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return conversations;
    return conversations.where((conversation) {
      final username = conversation.otherParticipant.username.toLowerCase();
      final preview = conversation.lastMessage?.body.toLowerCase() ?? '';
      return username.contains(query) || preview.contains(query);
    }).toList(growable: false);
  }

  Future<void> _openConversation(ChatConversation conversation) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ConversationPage(
          controller: widget.controller,
          conversation: conversation,
          currentUserId: widget.currentUserId,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_loadInbox());
  }


  Future<void> _connectPeople() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => ChatRecipientSearchSheet(
        controller: widget.controller,
        connectionMode: true,
      ),
    );
    if (!mounted) return;
    unawaited(_loadInbox());
  }

  Future<void> _composeConversation() async {
    final recipient = await showModalBottomSheet<ChatRecipient>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => ChatRecipientSearchSheet(controller: widget.controller),
    );
    if (!mounted || recipient == null) return;

    try {
      final conversation = await widget.controller.createOrGetConversation(
        recipient.userId,
      );
      if (!mounted) return;
      await _openConversation(conversation);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Percakapan belum dapat dibuka. Coba lagi.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          AppMenuHeader(
            key: const ValueKey('message-header'),
            backgroundColor: theme.colorScheme.surface,
            padding: const EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              0,
              FixbackSizes.space2,
              0,
            ),
            child: Row(
              children: [
                Text('Message', style: theme.textTheme.titleLarge),
                const Spacer(),
                IconButton(
                  key: const ValueKey('message-connect-action'),
                  tooltip: 'Tambah koneksi',
                  onPressed: _connectPeople,
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                ),
                IconButton(
                  key: const ValueKey('message-compose-action'),
                  tooltip: 'Buat pesan',
                  onPressed: _composeConversation,
                  style: IconButton.styleFrom(
                    foregroundColor: theme.colorScheme.primary,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    shape: const CircleBorder(),
                  ),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space3,
              FixbackSizes.pagePadding,
              FixbackSizes.space3,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: fixback.surfaceContainer,
                border: Border.all(color: fixback.borderSubtle),
                borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Cari percakapan...',
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: fixback.textSecondary,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: fixback.textSecondary,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Hapus pencarian',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space3,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: widget.controller,
              builder: (context, _) {
                final controller = widget.controller;
                final conversations = _visibleConversations(
                  controller.conversations,
                );

                if (controller.isLoadingInbox &&
                    controller.conversations.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (controller.inboxErrorCode != null &&
                    controller.conversations.isEmpty) {
                  return _InboxMessageState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Pesan belum dapat dimuat',
                    message: 'Periksa koneksi lalu coba lagi.',
                    actionLabel: 'COBA LAGI',
                    onAction: () => unawaited(_loadInbox()),
                  );
                }

                if (conversations.isEmpty) {
                  final hasSearch = _query.trim().isNotEmpty;
                  return _InboxMessageState(
                    icon: hasSearch
                        ? Icons.search_off_rounded
                        : Icons.forum_outlined,
                    title: hasSearch
                        ? 'Percakapan tidak ditemukan'
                        : 'Belum ada percakapan',
                    message: hasSearch
                        ? 'Coba kata kunci lain.'
                        : 'Mulai percakapan pribadi dengan pengguna FIXBACK.',
                    actionLabel: hasSearch ? 'HAPUS PENCARIAN' : 'PESAN BARU',
                    onAction: hasSearch
                        ? () {
                            _searchController.clear();
                            setState(() => _query = '');
                          }
                        : _composeConversation,
                  );
                }

                return RefreshIndicator(
                  onRefresh: _loadInbox,
                  child: ListView.separated(
                    key: const ValueKey('message-conversation-list'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      FixbackSizes.pagePadding,
                      0,
                      FixbackSizes.pagePadding,
                      FixbackSizes.space8 +
                          FixbackSizes.space6 +
                          FixbackSizes.space7 +
                          MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    itemCount: conversations.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      indent: 76,
                      color: fixback.borderSubtle,
                    ),
                    itemBuilder: (context, index) {
                      final conversation = conversations[index];
                      return _ConversationRow(
                        conversation: conversation,
                        onTap: () => _openConversation(conversation),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _InboxMessageState extends StatelessWidget {
  const _InboxMessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: fixback.textSecondary),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
            const SizedBox(height: FixbackSizes.space3),
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({required this.conversation, required this.onTap});

  final ChatConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final unread = conversation.unreadCount > 0;
    final username = conversation.otherParticipant.username;
    final initials = username.isEmpty
        ? '?'
        : String.fromCharCode(username.runes.first).toUpperCase();

    return Material(
      color: unread
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.38)
          : theme.colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space3,
            vertical: FixbackSizes.space3,
          ),
          child: Row(
            children: [
              AppUserAvatar(
                size: 50,
                backgroundColor: unread
                    ? theme.colorScheme.primary
                    : fixback.surfaceContainer,
                foregroundColor: unread
                    ? theme.colorScheme.onPrimary
                    : fixback.textSecondary,
                child: Text(
                  initials,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: unread
                        ? theme.colorScheme.onPrimary
                        : fixback.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      conversation.lastMessage?.body ?? 'Mulai percakapan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fixback.textSecondary,
                        fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatActivity(conversation.activityAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  if (unread)
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        minHeight: 20,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space1,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        conversation.unreadCount > 99
                            ? '99+'
                            : conversation.unreadCount.toString(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatActivity(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    final isToday = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (isToday) {
      return '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
    }
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}';
  }
}
