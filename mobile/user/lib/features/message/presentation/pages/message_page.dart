import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';

/// Message inbox content displayed inside the existing AppShell.
///
/// The conversation list is presentation-only sample data. Search works
/// locally; opening a conversation and composing messages need the future
/// Message feature flow/API.
class MessagePage extends StatefulWidget {
  const MessagePage({
    super.key,
    this.conversations = messagePreviewConversations,
    this.onComposeTap,
    this.onConversationTap,
  });

  final List<MessageConversation> conversations;
  final VoidCallback? onComposeTap;
  final ValueChanged<MessageConversation>? onConversationTap;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

// Sample rows reproduce the visual reference; they are not real user messages.
const List<MessageConversation> messagePreviewConversations = [
  MessageConversation(
    initials: 'KS',
    name: 'Koordinator Sektor 04',
    timeLabel: '09:30',
    preview: 'Titik koordinat sudah terverifikasi dan siap ditindaklanjuti.',
    unreadCount: 2,
    isUnread: true,
  ),
  MessageConversation(
    initials: 'RK',
    name: 'Roscik Kampus',
    timeLabel: '12:30 AM',
    preview: 'Kamu di mana?',
  ),
  MessageConversation(
    initials: 'GB',
    name: 'Grup Operasional Barat',
    timeLabel: 'Kemarin',
    preview: 'Rekap catatan mingguan telah disimpan.',
    isGroup: true,
  ),
];

/// Minimal conversation preview model for the Message inbox.
class MessageConversation {
  const MessageConversation({
    required this.initials,
    required this.name,
    required this.timeLabel,
    required this.preview,
    this.unreadCount = 0,
    this.isUnread = false,
    this.isGroup = false,
  });

  final String initials;
  final String name;
  final String timeLabel;
  final String preview;
  final int unreadCount;
  final bool isUnread;
  final bool isGroup;

  bool get hasUnreadMessages => isUnread || unreadCount > 0;
}

class _MessagePageState extends State<MessagePage> {
  late final TextEditingController _searchController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Filters the preview list by conversation name or latest-message text.
  List<MessageConversation> get _visibleConversations {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return widget.conversations;

    return widget.conversations.where((conversation) {
      return conversation.name.toLowerCase().contains(query) ||
          conversation.preview.toLowerCase().contains(query);
    }).toList();
  }

  int get _unreadTotal => widget.conversations.fold<int>(
    0,
    (total, conversation) => total + conversation.unreadCount,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return ColoredBox(
      key: const ValueKey('message-page-background'),
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          _buildHeader(context, theme, fixback),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space3,
              FixbackSizes.pagePadding,
              FixbackSizes.space3,
            ),
            child: _buildSearchField(context, theme, fixback),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                FixbackSizes.pagePadding,
                0,
                FixbackSizes.pagePadding,
                FixbackSizes.space8 +
                    FixbackSizes.space6 +
                    FixbackSizes.space7 +
                    MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: _buildConversationList(context, theme, fixback),
            ),
          ),
        ],
      ),
    );
  }

  // Header shows the unread total and the compose action.
  Widget _buildHeader(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return AppMenuHeader(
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
          if (_unreadTotal > 0) ...[
            const SizedBox(width: FixbackSizes.space2),
            Container(
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              alignment: Alignment.center,
              key: const ValueKey('message-unread-total'),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Text(
                _unreadTotal.toString(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const Spacer(),
          IconButton(
            key: const ValueKey('message-compose-action'),
            tooltip: 'Buat pesan',
            onPressed:
                widget.onComposeTap ??
                () => _showNotConnected(context, 'Buat pesan'),
            style: IconButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
              backgroundColor: theme.colorScheme.primaryContainer,
              shape: const CircleBorder(),
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
    );
  }

  // Search is functional against the local preview list only.
  Widget _buildSearchField(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    return Container(
      key: const ValueKey('message-search-field'),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        border: Border.all(color: fixback.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _searchQuery = value),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Cari percakapan...',
          hintStyle: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
          ),
          prefixIcon: Icon(Icons.search_rounded, color: fixback.textSecondary),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Hapus pencarian',
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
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
    );
  }

  // Shows the conversation card or a clear empty-search state.
  Widget _buildConversationList(
    BuildContext context,
    ThemeData theme,
    FixbackColors fixback,
  ) {
    final conversations = _visibleConversations;

    if (conversations.isEmpty) {
      return Container(
        key: const ValueKey('message-empty-state'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space5,
          vertical: FixbackSizes.space7,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border.all(color: fixback.borderSubtle),
          borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        ),
        child: Column(
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 42,
              color: fixback.textSecondary,
            ),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              'Percakapan tidak ditemukan',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'Coba gunakan kata kunci lain.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('message-conversation-list'),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        border: Border.all(color: fixback.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        child: Column(
          children: [
            for (var index = 0; index < conversations.length; index++) ...[
              _ConversationRow(
                conversation: conversations[index],
                onTap: () => _openConversation(context, conversations[index]),
              ),
              if (index != conversations.length - 1)
                Divider(height: 1, indent: 76, color: fixback.borderSubtle),
            ],
          ],
        ),
      ),
    );
  }

  // Conversation and compose actions remain explicit until their flow exists.
  void _openConversation(
    BuildContext context,
    MessageConversation conversation,
  ) {
    if (widget.onConversationTap != null) {
      widget.onConversationTap!(conversation);
      return;
    }
    _showNotConnected(context, 'Percakapan');
  }

  void _showNotConnected(BuildContext context, String featureName) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$featureName belum terhubung.')));
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({required this.conversation, required this.onTap});

  final MessageConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final isUnread = conversation.isUnread || conversation.unreadCount > 0;

    final avatarBackground = isUnread
        ? theme.colorScheme.primary
        : fixback.surfaceContainer;
    final avatarForeground = isUnread
        ? theme.colorScheme.onPrimary
        : fixback.textSecondary;

    return Material(
      key: ValueKey('message-conversation-${conversation.initials}'),
      color: isUnread
          ? theme.colorScheme.primaryContainer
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
                backgroundColor: avatarBackground,
                foregroundColor: avatarForeground,
                child: conversation.isGroup
                    ? const Icon(Icons.groups_2_outlined, size: 23)
                    : Text(
                        conversation.initials,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: avatarForeground,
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
                      conversation.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: isUnread
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      conversation.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fixback.textSecondary,
                        fontWeight: isUnread
                            ? FontWeight.w600
                            : FontWeight.w400,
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
                    conversation.timeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  if (conversation.unreadCount > 0)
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
                        conversation.unreadCount.toString(),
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
}
