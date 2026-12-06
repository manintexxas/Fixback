
import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    required this.locationContext,
    required this.onLocationTap,
    super.key,
  });

  final HomeLocationContext locationContext;
  final VoidCallback onLocationTap;

  @override
  Widget build(BuildContext context) {
    final location = locationContext.selectedLocation;
    final isActive = locationContext.presence == LocationPresence.inRange;

    return Row(
      children: [
        // Brand identity.
        Semantics(
          label: 'FIXBACK',
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: FixbackColors.onPrimary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: FixbackColors.onPrimary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: const Text(
                    'F',
                    style: TextStyle(
                      color: FixbackColors.onPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'FIXBACK',
                  style: TextStyle(
                    color: FixbackColors.onPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Interactive location container.
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: Semantics(
                button: true,
                label: 'Pilih lokasi. ${location.name}. '
                    '${location.areaLabel}. '
                    'Status ${isActive ? 'aktif' : 'nonaktif'}.',
                child: ExcludeSemantics(
                  child: Material(
                    color: FixbackColors.onPrimary.withValues(alpha: 0.10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: FixbackColors.onPrimary.withValues(
                          alpha: 0.24,
                        ),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onLocationTap,
                      borderRadius: BorderRadius.circular(12),
                      hoverColor: FixbackColors.onPrimary.withValues(
                        alpha: 0.08,
                      ),
                      splashColor: FixbackColors.onPrimary.withValues(
                        alpha: 0.12,
                      ),
                      highlightColor: FixbackColors.onPrimary.withValues(
                        alpha: 0.06,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.location_on_rounded,
                                  size: 14,
                                  color: FixbackColors.onPrimary,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    location.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: FixbackColors.onPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    location.areaLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: FixbackColors.onPrimary.withValues(
                                        alpha: 0.76,
                                      ),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _LocationStatus(isActive: isActive),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LocationStatus extends StatelessWidget {
  const _LocationStatus({required this.isActive});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isActive
                ? FixbackColors.success
                : FixbackColors.disabled,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          isActive ? 'AKTIF' : 'NON-AKTIF',
          style: TextStyle(
            color: FixbackColors.onPrimary.withValues(alpha: 0.9),
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}
