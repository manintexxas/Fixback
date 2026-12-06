import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/utils/app_motion.dart';
import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/home/presentation/widgets/ticket_status_badge.dart';
import 'package:user/features/home/presentation/widgets/ticket_hero.dart';

class TicketDetailScreen extends StatelessWidget {
  const TicketDetailScreen({
    required this.ticket,
    required this.onContribute,
    required this.onShare,
    this.masterName,
    this.masterAvatarUrl,
    this.onSubmitComment,
    super.key,
  });

  final HomeTicket ticket;
  final Future<int?> Function() onContribute;
  final VoidCallback onShare;
  final String? masterName;
  final String? masterAvatarUrl;
  final ValueChanged<String>? onSubmitComment;

  void _showDevelopmentAttachments(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _DevelopmentAttachmentsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FixbackColors.background,
      body: CustomScrollView(
        physics: const ClampingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: FixbackSizes.contentMaxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TicketHero(
                      ticket: ticket,
                      masterName: masterName,
                      masterAvatarUrl: masterAvatarUrl,
                      onBack: () => Navigator.maybePop(context),
                      onShare: onShare,
                      onViewDevelopment: () {
                        _showDevelopmentAttachments(context);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        FixbackSizes.pagePadding,
                        28,
                        FixbackSizes.pagePadding,
                        48,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _TicketInformation(
                            ticket: ticket,
                            onContribute: onContribute,
                          ),
                          const SizedBox(height: 32),
                          _ExpandableDescription(
                            description: ticket.description,
                          ),
                          const SizedBox(height: 40),
                          _DiscussionSection(
                            commentCount: ticket.commentCount,
                            onSubmitComment: onSubmitComment,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Hero
// -----------------------------------------------------------------------------

class _TicketHero extends StatelessWidget {
  const _TicketHero({
    required this.ticket,
    required this.masterName,
    required this.masterAvatarUrl,
    required this.onBack,
    required this.onShare,
    required this.onViewDevelopment,
  });

  final HomeTicket ticket;
  final String? masterName;
  final String? masterAvatarUrl;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onViewDevelopment;

  Widget _buildHeroImage(String? imageUrl) {
    if (imageUrl == null || imageUrl.isEmpty) {
      return const _HeroFallback();
    }

    if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        fit: BoxFit.cover,
        semanticLabel: 'Foto utama ${ticket.title}',
        errorBuilder: (_, _, _) => const _HeroFallback(),
      );
    }

    return Image.network(
      imageUrl,
      fit: BoxFit.cover,
      semanticLabel: 'Foto utama ${ticket.title}',
      loadingBuilder: (context, child, progress) {
        return progress == null ? child : const _HeroFallback();
      },
      errorBuilder: (_, _, _) => const _HeroFallback(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = ticket.imageUrl?.trim();

    return AspectRatio(
      aspectRatio: 4 / 3,
      child: TicketHero(
        tag: 'ticket-image-${ticket.id}',
        flightChild: _buildHeroImage(imageUrl),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildHeroImage(imageUrl),
            const _HeroGradient(),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 16,
              left: 16,
              child: _GlassIconButton(
                icon: Icons.arrow_back_ios_new_rounded,
                tooltip: 'Kembali',
                onPressed: onBack,
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 16,
              right: 16,
              child: _GlassIconButton(
                icon: Icons.photo_library_outlined,
                tooltip: 'Lihat lampiran perkembangan',
                onPressed: onViewDevelopment,
              ),
            ),
            Positioned(
              left: 20,
              right: 16,
              bottom: 16,
              child: Row(
                children: [
                  Expanded(
                    child: _HeroMasterProfile(
                      name: masterName,
                      avatarUrl: masterAvatarUrl,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _GlassIconButton(
                    icon: Icons.share_rounded,
                    tooltip: 'Bagikan laporan',
                    onPressed: ticket.allowedActions.canShare ? onShare : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroGradient extends StatelessWidget {
  const _HeroGradient();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.40, 0.68, 1],
          colors: [
            Color(0x42000000),
            Color(0x00000000),
            Color(0x99000000),
            Color(0xD9000000),
          ],
        ),
      ),
    );
  }
}

class _HeroFallback extends StatelessWidget {
  const _HeroFallback();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [FixbackColors.primary, FixbackColors.textPrimary],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.apartment_outlined,
          size: 56,
          color: FixbackColors.onPrimary,
        ),
      ),
    );
  }
}

class _HeroMasterProfile extends StatelessWidget {
  const _HeroMasterProfile({required this.name, required this.avatarUrl});

  final String? name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final normalizedName = name?.trim();
    final normalizedAvatar = avatarUrl?.trim();

    final hasName = normalizedName?.isNotEmpty == true;
    final hasAvatar = normalizedAvatar?.isNotEmpty == true;

    return Semantics(
      label: hasName
          ? 'Pemilik foto utama, Master $normalizedName'
          : 'Identitas pemilik foto utama belum tersedia',
      child: ExcludeSemantics(
        child: Row(
          children: [
            SizedBox.square(
              dimension: 40,
              child: ClipOval(
                child: hasAvatar
                    ? Image.network(
                        normalizedAvatar!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const _MasterAvatarFallback(),
                      )
                    : const _MasterAvatarFallback(),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasName ? normalizedName! : 'Pemilik foto utama',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasName ? 'Master' : 'Identitas belum tersedia',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MasterAvatarFallback extends StatelessWidget {
  const _MasterAvatarFallback();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.white.withValues(alpha: 0.18),
      child: const Center(
        child: Icon(
          Icons.person_outline_rounded,
          size: 23,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: FixbackColors.textPrimary.withValues(
                    alpha: onPressed == null ? 0.16 : 0.34,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.30),
                  ),
                ),
                child: Icon(
                  icon,
                  size: FixbackSizes.iconMedium,
                  color: Colors.white.withValues(
                    alpha: onPressed == null ? 0.45 : 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Ticket information
// -----------------------------------------------------------------------------

class _TicketInformation extends StatelessWidget {
  const _TicketInformation({required this.ticket, required this.onContribute});

  final HomeTicket ticket;
  final Future<int?> Function() onContribute;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ticket.title,
          style: FixbackTypography.headingMediumStyle.copyWith(
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.location_on_outlined,
              size: 19,
              color: FixbackColors.textSecondary,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                ticket.areaLabel,
                style: FixbackTypography.bodyMediumStyle.copyWith(
                  color: FixbackColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TicketStatusBadge(status: ticket.status),
            _ContributorIndicator(
              initialCount: ticket.contributorCount,
              enabled: ticket.allowedActions.canContribute,
              onContribute: onContribute,
            ),
            _IdentityMetadata(
              icon: Icons.schedule_rounded,
              label: _relativeTime(ticket.updatedAt),
            ),
          ],
        ),
      ],
    );
  }

  String _relativeTime(DateTime timestamp) {
    final difference = DateTime.now().difference(timestamp.toLocal());

    if (difference.isNegative || difference.inMinutes < 1) {
      return 'Baru saja';
    }

    if (difference.inMinutes < 60) {
      return '${difference.inMinutes} menit lalu';
    }

    if (difference.inHours < 24) {
      return '${difference.inHours} jam lalu';
    }

    if (difference.inDays < 30) {
      return '${difference.inDays} hari lalu';
    }

    return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
  }
}

class _IdentityMetadata extends StatelessWidget {
  const _IdentityMetadata({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: FixbackSizes.iconSmall,
          color: FixbackColors.textSecondary,
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: FixbackColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Contributor indicator
// -----------------------------------------------------------------------------

class _ContributorIndicator extends StatefulWidget {
  const _ContributorIndicator({
    required this.initialCount,
    required this.enabled,
    required this.onContribute,
  });

  final int initialCount;
  final bool enabled;
  final Future<int?> Function() onContribute;

  @override
  State<_ContributorIndicator> createState() => _ContributorIndicatorState();
}

class _ContributorIndicatorState extends State<_ContributorIndicator> {
  late int _count;

  bool _submitting = false;
  bool _hasContributed = false;

  @override
  void initState() {
    super.initState();
    _count = widget.initialCount;
  }

  @override
  void didUpdateWidget(covariant _ContributorIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialCount != widget.initialCount && !_hasContributed) {
      _count = widget.initialCount;
    }
  }

  Future<void> _handleContribute() async {
    if (!widget.enabled || _submitting || _hasContributed) return;

    setState(() => _submitting = true);

    int? updatedCount;

    try {
      updatedCount = await widget.onContribute();
    } catch (_) {
      updatedCount = null;
    }

    if (!mounted) return;

    setState(() {
      _submitting = false;

      if (updatedCount != null) {
        _count = updatedCount;
        _hasContributed = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = _hasContributed;
    final enabled = widget.enabled && !active;

    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: '$_count kontributor',
      hint: enabled ? 'Ketuk untuk menjadi kontributor' : null,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: enabled && !_submitting ? _handleContribute : null,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_submitting)
                      const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    else
                      Icon(
                        active
                            ? Icons.check_circle_rounded
                            : Icons.people_outline_rounded,
                        size: 18,
                        color: active || enabled
                            ? FixbackColors.primary
                            : FixbackColors.disabled,
                      ),
                    const SizedBox(width: 7),
                    AnimatedSwitcher(
                      duration: AppMotion.duration(context, AppMotion.status),
                      child: Text(
                        '$_count kontributor',
                        key: ValueKey(_count),
                        style: FixbackTypography.labelSmallStyle.copyWith(
                          color: active || enabled
                              ? FixbackColors.primary
                              : FixbackColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Description
// -----------------------------------------------------------------------------

class _ExpandableDescription extends StatefulWidget {
  const _ExpandableDescription({required this.description});

  final String description;

  @override
  State<_ExpandableDescription> createState() => _ExpandableDescriptionState();
}

class _ExpandableDescriptionState extends State<_ExpandableDescription> {
  static const _collapsedLines = 4;

  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _ExpandableDescription oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.description != widget.description) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final description = widget.description.trim();
    final content = description.isEmpty
        ? 'Belum ada catatan dari pengunggah.'
        : description;

    final style = FixbackTypography.bodyMediumStyle.copyWith(
      color: FixbackColors.textSecondary,
      height: 1.6,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: content, style: style),
          maxLines: _collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth - 32);

        final hasOverflow = painter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Catatan dari pengunggah',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: FixbackColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            AnimatedSize(
              duration: AppMotion.duration(context, AppMotion.status),
              curve: AppMotion.curve(context, AppMotion.standard),
              alignment: Alignment.topCenter,
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 112),
                padding: const EdgeInsets.all(FixbackSizes.space4),
                decoration: BoxDecoration(
                  color: FixbackColors.surface,
                  border: Border.all(
                    color: FixbackColors.borderSubtle,
                    width: 1,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      content,
                      maxLines: _expanded ? null : _collapsedLines,
                      overflow: _expanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: style,
                    ),
                    if (hasOverflow) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            setState(() => _expanded = !_expanded);
                          },
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text(
                            _expanded
                                ? 'Tampilkan lebih sedikit'
                                : 'Baca selengkapnya',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Discussion
// -----------------------------------------------------------------------------

class _DiscussionSection extends StatelessWidget {
  const _DiscussionSection({
    required this.commentCount,
    required this.onSubmitComment,
  });

  final int commentCount;
  final ValueChanged<String>? onSubmitComment;

  String get _discussionMessage {
    if (commentCount == 0) {
      return 'Belum ada yang menanggapi laporan ini.';
    }

    if (commentCount == 1) {
      return 'Sudah ada 1 tanggapan pada laporan ini.';
    }

    return 'Ada $commentCount komentar pada laporan ini.';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ruang diskusi',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          _discussionMessage,
          style: FixbackTypography.bodySmallStyle.copyWith(
            color: FixbackColors.textSecondary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 18),
        _CommentComposer(onSubmit: onSubmitComment),
      ],
    );
  }
}

class _CommentComposer extends StatefulWidget {
  const _CommentComposer({required this.onSubmit});

  final ValueChanged<String>? onSubmit;

  @override
  State<_CommentComposer> createState() => _CommentComposerState();
}

class _CommentComposerState extends State<_CommentComposer> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final message = _controller.text.trim();

    if (message.isEmpty || widget.onSubmit == null) return;

    widget.onSubmit!(message);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onSubmit != null;

    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              enabled: enabled,
              minLines: 1,
              maxLines: 1,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: enabled
                    ? 'Punya tanggapan? Ceritakan di sini...'
                    : 'Kolom tanggapan belum tersedia',
                filled: true,
                fillColor: FixbackColors.surface,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space3,
                  vertical: FixbackSizes.space2,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
                  borderSide: const BorderSide(
                    color: FixbackColors.borderSubtle,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
                  borderSide: const BorderSide(
                    color: FixbackColors.borderSubtle,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: FixbackSizes.space2),
          SizedBox.square(
            dimension: 48,
            child: IconButton.filled(
              onPressed: enabled ? _submit : null,
              tooltip: 'Kirim tanggapan',
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Development attachments
// -----------------------------------------------------------------------------

class _DevelopmentAttachmentsSheet extends StatelessWidget {
  const _DevelopmentAttachmentsSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: FixbackColors.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(FixbackSizes.modalRadius),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.space4,
            FixbackSizes.space3,
            FixbackSizes.space4,
            FixbackSizes.space5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: FixbackColors.border,
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusPill,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: FixbackSizes.space4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lampiran Perkembangan',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(
                'Dokumentasi resmi dari Admin dan petugas.',
                style: FixbackTypography.bodySmallStyle.copyWith(
                  color: FixbackColors.textSecondary,
                ),
              ),
              const SizedBox(height: FixbackSizes.space4),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 144),
                padding: const EdgeInsets.all(FixbackSizes.space4),
                decoration: BoxDecoration(
                  color: FixbackColors.neutralSurface,
                  border: Border.all(color: FixbackColors.borderSubtle),
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.photo_library_outlined,
                      size: 32,
                      color: FixbackColors.textSecondary,
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    Text(
                      'Belum ada lampiran',
                      style: FixbackTypography.labelLargeStyle,
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      'Foto dan catatan perkembangan akan muncul di sini '
                      'setelah diperbarui oleh Admin.',
                      textAlign: TextAlign.center,
                      style: FixbackTypography.bodySmallStyle.copyWith(
                        color: FixbackColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
