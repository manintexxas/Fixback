import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/home/presentation/widgets/home_profile_motion.dart';
import 'package:user/features/message/application/chat_controller.dart';
import 'package:user/features/message/data/chat_models.dart';
import 'package:user/features/message/presentation/widgets/chat_message_bubble.dart';

class ConversationPage extends StatefulWidget {
  const ConversationPage({
    required this.controller,
    required this.conversation,
    required this.currentUserId,
    super.key,
  });

  final ChatController controller;
  final ChatConversation conversation;
  final String currentUserId;

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  late final TextEditingController _composerController;
  late final FocusNode _composerFocusNode;

  @override
  void initState() {
    super.initState();
    _composerController = TextEditingController();
    _composerFocusNode = FocusNode();
    unawaited(_openConversation());
  }

  @override
  void dispose() {
    _composerController.dispose();
    _composerFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openConversation() async {
    try {
      await widget.controller.openConversation(widget.conversation.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesan belum dapat dimuat. Coba lagi.')),
      );
    }
  }

  Future<void> _sendMessage() async {
    final body = _composerController.text.trim();
    if (body.isEmpty || widget.controller.isSending) return;
    try {
      await widget.controller.sendMessage(body);
      if (!mounted) return;
      _composerController.clear();
      _composerFocusNode.requestFocus();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesan gagal dikirim. Coba kirim lagi.')),
      );
    }
  }

  Future<void> _loadOlderMessages() async {
    try {
      await widget.controller.loadOlderMessages();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Riwayat pesan belum dapat dimuat.')),
      );
    }
  }

  void _exitConversation() {
    _composerFocusNode.unfocus();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final username = widget.conversation.otherParticipant.username;
    final initials = username.isEmpty
        ? '?'
        : String.fromCharCode(username.runes.first).toUpperCase();

    return ContainerTransformSurface(
      key: ValueKey<String>('chat-conversation-surface-${widget.conversation.id}'),
      tag: 'chat-conversation-${widget.conversation.id}',
      expanded: true,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              AppMenuHeader(
                key: const ValueKey('chat-conversation-header'),
                showBottomBorder: true,
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  0,
                  FixbackSizes.space2,
                  0,
                ),
                child: Row(
                  children: [
                    AppUserAvatar(
                      size: 36,
                      backgroundColor: fixback.surfaceContainer,
                      foregroundColor: fixback.textSecondary,
                      child: Text(
                        initials,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space3),
                    Expanded(
                      child: Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    AppIconActionButton(
                      key: const ValueKey('chat-conversation-exit'),
                      icon: Icons.close_rounded,
                      tooltip: 'Exit conversation',
                      semanticLabel: 'Exit conversation',
                      onPressed: _exitConversation,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: widget.controller,
                  builder: (context, _) {
                    final controller = widget.controller;
                    if (controller.isLoadingMessages &&
                        controller.messages.isEmpty) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (controller.messageErrorCode != null &&
                        controller.messages.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(FixbackSizes.space5),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.cloud_off_outlined,
                                size: 40,
                                color: fixback.textSecondary,
                              ),
                              const SizedBox(height: FixbackSizes.space3),
                              Text(
                                'Pesan belum dapat dimuat',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: FixbackSizes.space2),
                              TextButton(
                                onPressed: _openConversation,
                                child: const Text('COBA LAGI'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (controller.messages.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(FixbackSizes.space5),
                          child: Text(
                            'Percakapan dimulai di sini.\nKirim pesan pertama.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: fixback.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }

                    return NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.metrics.axis == Axis.vertical &&
                            notification.metrics.pixels >=
                                notification.metrics.maxScrollExtent - 120 &&
                            controller.hasMoreMessages &&
                            !controller.isLoadingOlderMessages) {
                          unawaited(_loadOlderMessages());
                        }
                        return false;
                      },
                      child: ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(
                          FixbackSizes.pagePadding,
                          FixbackSizes.space3,
                          FixbackSizes.pagePadding,
                          FixbackSizes.space3,
                        ),
                        itemCount: controller.messages.length +
                            (controller.isLoadingOlderMessages ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= controller.messages.length) {
                            return const Padding(
                              padding: EdgeInsets.all(FixbackSizes.space3),
                              child: Center(
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            );
                          }
                          final message = controller.messages[index];
                          return ChatMessageBubble(
                            message: message,
                            isMine: message.senderId == widget.currentUserId,
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
              AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  if (widget.controller.isConversationConnected(
                    widget.conversation.id,
                  )) {
                    return SafeArea(
                      top: false,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(
                          FixbackSizes.pagePadding,
                          FixbackSizes.space2,
                          FixbackSizes.pagePadding,
                          FixbackSizes.space2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          border: Border(
                            top: BorderSide(color: fixback.borderSubtle),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: fixback.surfaceContainer,
                                  border: Border.all(color: fixback.borderSubtle),
                                  borderRadius: BorderRadius.circular(
                                    FixbackSizes.radiusLarge,
                                  ),
                                ),
                                child: TextField(
                                  controller: _composerController,
                                  focusNode: _composerFocusNode,
                                  minLines: 1,
                                  maxLines: 5,
                                  maxLength: 4000,
                                  textCapitalization: TextCapitalization.sentences,
                                  keyboardType: TextInputType.multiline,
                                  decoration: const InputDecoration(
                                    hintText: 'Tulis pesan...',
                                    counterText: '',
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: FixbackSizes.space3,
                                      vertical: FixbackSizes.space3,
                                    ),
                                  ),
                                  onSubmitted: (_) => _sendMessage(),
                                ),
                              ),
                            ),
                            const SizedBox(width: FixbackSizes.space2),
                            IconButton.filled(
                              tooltip: 'Kirim pesan',
                              onPressed: widget.controller.isSending
                                  ? null
                                  : _sendMessage,
                              icon: widget.controller.isSending
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.arrow_upward_rounded),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return SafeArea(
                    top: false,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(
                        FixbackSizes.pagePadding,
                        FixbackSizes.space3,
                        FixbackSizes.pagePadding,
                        FixbackSizes.space3,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        border: Border(
                          top: BorderSide(color: fixback.borderSubtle),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.link_off_rounded,
                            color: fixback.textSecondary,
                          ),
                          const SizedBox(width: FixbackSizes.space2),
                          Expanded(
                            child: Text(
                              'Koneksi sudah terputus. Riwayat pesan tetap tersedia, tetapi pesan baru tidak dapat dikirim.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: fixback.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
