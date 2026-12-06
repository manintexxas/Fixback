import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/utils/app_motion.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class TicketStatusBadge extends StatelessWidget {
  const TicketStatusBadge({required this.status, super.key});

  final TicketStatus status;

  @override
  Widget build(BuildContext context) {
    final style = _statusStyle(status);

    return Semantics(
      label: 'Status: ${style.label}',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: AppMotion.duration(context, AppMotion.status),
          curve: AppMotion.curve(context, AppMotion.standard),
          constraints: const BoxConstraints(
            minHeight: FixbackStatusBadgeTokens.minimumHeight,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackStatusBadgeTokens.horizontalPadding,
            vertical: FixbackStatusBadgeTokens.verticalPadding,
          ),
          decoration: BoxDecoration(
            color: style.background,
            borderRadius: BorderRadius.circular(
              FixbackStatusBadgeTokens.radius,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                style.icon,
                size: FixbackStatusBadgeTokens.iconSize,
                color: style.foreground,
              ),
              const SizedBox(width: FixbackStatusBadgeTokens.iconGap),
              Text(
                style.label,
                style: FixbackTypography.labelSmallStyle.copyWith(
                  color: style.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _StatusStyle _statusStyle(TicketStatus status) {
    switch (status) {
      case TicketStatus.processing:
        return const _StatusStyle(
          label: 'Diproses',
          icon: Icons.schedule_rounded,
          foreground: FixbackStatusBadgeTokens.processingForeground,
          background: FixbackStatusBadgeTokens.processingBackground,
        );

      case TicketStatus.underRepair:
        return const _StatusStyle(
          label: 'Dalam Perbaikan',
          icon: Icons.construction_rounded,
          foreground: FixbackStatusBadgeTokens.repairForeground,
          background: FixbackStatusBadgeTokens.repairBackground,
        );

      case TicketStatus.resolved:
        return const _StatusStyle(
          label: 'Selesai',
          icon: Icons.check_circle_outline_rounded,
          foreground: FixbackStatusBadgeTokens.resolvedForeground,
          background: FixbackStatusBadgeTokens.resolvedBackground,
        );
    }
  }
}

class _StatusStyle {
  const _StatusStyle({
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;
}
