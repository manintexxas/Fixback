import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/home/presentation/widgets/ticket_hero.dart';

class TicketCard extends StatelessWidget {
  const TicketCard({
    required this.ticket,
    required this.onOpen,
    required this.onShare,
    super.key,
  });

  final HomeTicket ticket;
  final VoidCallback onOpen;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final imageUrl = ticket.imageUrl?.trim();

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
        border: Border.all(color: FixbackColors.borderSubtle, width: 0.8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
        child: Material(
          color: FixbackColors.neutralSurface,
          child: InkWell(
            onTap: onOpen,
            child: AspectRatio(
              aspectRatio: FixbackTicketCardTokens.imageAspectRatio,
              child: TicketHero(
                tag: 'ticket-image-${ticket.id}',
                borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
                flightChild: _TicketImage(imageUrl: imageUrl),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _TicketImage(imageUrl: imageUrl),
                    const _ImageScrim(),
                    Positioned(
                      top: 10,
                      left: 12,
                      child: _TicketStatusPill(status: ticket.status),
                    ),
                    Positioned(
                      top: 6,
                      right: 8,
                      child: _ShareButton(
                        enabled: ticket.allowedActions.canShare,
                        onPressed: onShare,
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 10,
                      child: _TicketInformation(ticket: ticket),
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

class _TicketImage extends StatelessWidget {
  const _TicketImage({required this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl == null || imageUrl!.isEmpty) {
      return const _ImageFallback(label: 'Belum ada foto');
    }

    final path = imageUrl!;

    if (path.startsWith('assets/')) {
      return Image.asset(
        path,
        fit: BoxFit.cover,
        semanticLabel: 'Foto laporan',
        errorBuilder: (_, _, _) {
          return const _ImageFallback(label: 'Foto tidak dapat dimuat');
        },
      );
    }

    return Image.network(
      path,
      fit: BoxFit.cover,
      semanticLabel: 'Foto laporan',
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const _ImageFallback(label: 'Memuat foto...');
      },
      errorBuilder: (_, _, _) {
        return const _ImageFallback(label: 'Foto tidak dapat dimuat');
      },
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [FixbackColors.primary, Color(0xFF292720)],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.apartment_rounded,
            size: 44,
            color: FixbackColors.onPrimary.withValues(alpha: 0.65),
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            label,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: FixbackColors.onPrimary.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageScrim extends StatelessWidget {
  const _ImageScrim();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.38, 0.72, 1],
          colors: [
            Color(0x00000000),
            Color(0x10000000),
            Color(0xB3292720),
            Color(0xF2292720),
          ],
        ),
      ),
    );
  }
}

class _TicketStatusPill extends StatelessWidget {
  const _TicketStatusPill({required this.status});

  final TicketStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      TicketStatus.processing => ('Diproses', FixbackColors.info),
      TicketStatus.underRepair => ('Perbaikan', FixbackColors.warning),
      TicketStatus.resolved => ('Selesai', FixbackColors.success),
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space3,
            vertical: FixbackSizes.space2,
          ),
          decoration: BoxDecoration(
            color: FixbackColors.textPrimary.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
            border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Text(
                label,
                style: FixbackTypography.labelSmallStyle.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Bagikan laporan',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: FixbackSizes.minimumTouchTarget,
            child: Center(
              child: ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: FixbackColors.textPrimary.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Icon(
                      Icons.ios_share_outlined,
                      size: FixbackSizes.iconMedium,
                      color: enabled
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.4),
                    ),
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

class _TicketInformation extends StatelessWidget {
  const _TicketInformation({required this.ticket});

  final HomeTicket ticket;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          ticket.areaLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: FixbackSizes.space1),
        Text(
          ticket.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: FixbackTypography.headingSmallStyle.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
        ),
        const SizedBox(height: FixbackSizes.space2),
        _TicketMetadata(ticket: ticket),
        const SizedBox(height: FixbackSizes.space3),
        const _DetailCallToAction(),
      ],
    );
  }
}

class _TicketMetadata extends StatelessWidget {
  const _TicketMetadata({required this.ticket});

  final HomeTicket ticket;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.people_outline_rounded,
          size: FixbackSizes.iconSmall,
          color: Colors.white.withValues(alpha: 0.85),
        ),
        const SizedBox(width: FixbackSizes.space1),
        Flexible(
          child: Text(
            '${ticket.contributorCount} kontributor',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FixbackTypography.labelSmallStyle.copyWith(
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        Container(
          width: 3,
          height: 3,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.65),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        Flexible(
          child: Text(
            _relativeTime(ticket.updatedAt),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FixbackTypography.labelSmallStyle.copyWith(
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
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

    final day = timestamp.day.toString().padLeft(2, '0');
    final month = timestamp.month.toString().padLeft(2, '0');

    return '$day/$month/${timestamp.year}';
  }
}

class _DetailCallToAction extends StatelessWidget {
  const _DetailCallToAction();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              decoration: BoxDecoration(
                color: FixbackColors.textPrimary.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    'Lihat Detail',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        size: FixbackSizes.iconMedium,
                        color: FixbackColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
