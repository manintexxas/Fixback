import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/message/application/chat_controller.dart';
import 'package:user/features/message/data/chat_models.dart';

class ChatRecipientSearchSheet extends StatefulWidget {
  const ChatRecipientSearchSheet({required this.controller, super.key});

  final ChatController controller;

  @override
  State<ChatRecipientSearchSheet> createState() =>
      _ChatRecipientSearchSheetState();
}

class _ChatRecipientSearchSheetState extends State<ChatRecipientSearchSheet> {
  late final TextEditingController _queryController;
  List<ChatRecipient> _recipients = const [];
  bool _isSearching = false;
  bool _hasSearched = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.runes.length < 2) {
      setState(() {
        _hasSearched = true;
        _recipients = const [];
        _errorMessage = 'Masukkan minimal 2 karakter username.';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _errorMessage = null;
    });

    try {
      final results = await widget.controller.findRecipients(query);
      if (!mounted) return;
      setState(() => _recipients = results);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recipients = const [];
        _errorMessage =
            'Pencarian belum tersedia. Periksa koneksi lalu coba lagi.';
      });
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          FixbackSizes.pagePadding,
          FixbackSizes.space3,
          FixbackSizes.pagePadding,
          bottomInset + FixbackSizes.space4,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.68,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pesan baru',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                'Cari pengguna berdasarkan username.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
              const SizedBox(height: FixbackSizes.space3),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: InputDecoration(
                        hintText: 'Cari username...',
                        filled: true,
                        fillColor: fixback.surfaceContainer,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: FixbackSizes.space3,
                          vertical: FixbackSizes.space3,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusLarge,
                          ),
                          borderSide: BorderSide(color: fixback.borderSubtle),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusLarge,
                          ),
                          borderSide: BorderSide(color: fixback.borderSubtle),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  IconButton.filled(
                    tooltip: 'Cari',
                    onPressed: _isSearching ? null : _search,
                    icon: _isSearching
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search_rounded),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space3),
              Expanded(child: _buildResults(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    if (_isSearching) return const Center(child: CircularProgressIndicator());
    if (_errorMessage != null) {
      return Center(
        child: Text(
          _errorMessage!,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      );
    }
    if (_recipients.isEmpty) {
      return Center(
        child: Text(
          _hasSearched
              ? 'Pengguna tidak ditemukan.'
              : 'Hasil pencarian akan muncul di sini.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: _recipients.length,
      separatorBuilder: (_, __) => Divider(color: fixback.borderSubtle),
      itemBuilder: (context, index) {
        final recipient = _recipients[index];
        final username = recipient.username;
        final initial = username.isEmpty
            ? '?'
            : String.fromCharCode(username.runes.first).toUpperCase();
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: AppUserAvatar(
            size: 42,
            backgroundColor: fixback.surfaceContainer,
            foregroundColor: fixback.textSecondary,
            child: Text(initial),
          ),
          title: Text(username),
          subtitle: const Text('FIXBACK user'),
          onTap: () => Navigator.of(context).pop(recipient),
        );
      },
    );
  }
}
