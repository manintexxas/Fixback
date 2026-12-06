import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class HomeLocationCard extends StatelessWidget {
  const HomeLocationCard({
    required this.locationContext,
    required this.onTap,
    super.key,
  });

  final HomeLocationContext locationContext;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final presence = _presenceLabel(locationContext.presence);
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        child: Ink(
          padding: const EdgeInsets.all(FixbackSizes.space3),
          decoration: BoxDecoration(
            color: FixbackColors.surface,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            border: Border.all(color: FixbackColors.borderSubtle),
          ),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: FixbackColors.neutralSurface,
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
                ),
                child: const SizedBox.square(
                  dimension: 40,
                  child: Icon(
                    Icons.location_on_outlined,
                    color: FixbackColors.primary,
                    size: FixbackSizes.iconLarge,
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      locationContext.selectedLocation.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Row(
                      children: [
                        ExcludeSemantics(
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: presence.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: FixbackSizes.space2),
                        Expanded(
                          child: Text(
                            presence.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: FixbackColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      locationContext.selectedLocation.areaLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: FixbackColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: FixbackColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  _PresenceInfo _presenceLabel(LocationPresence presence) {
    switch (presence) {
      case LocationPresence.inRange:
        return const _PresenceInfo('Berada di area ini', FixbackColors.success);
      case LocationPresence.nearby:
        return const _PresenceInfo('Dekat area ini', FixbackColors.info);
      case LocationPresence.outOfRange:
        return const _PresenceInfo(
          'Di luar area terpilih',
          FixbackColors.warning,
        );
      case LocationPresence.unknown:
        return const _PresenceInfo(
          'Lokasi belum diketahui',
          FixbackColors.textSecondary,
        );
    }
  }
}

class _PresenceInfo {
  const _PresenceInfo(this.label, this.color);

  final String label;
  final Color color;
}
