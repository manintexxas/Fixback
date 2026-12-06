
import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class LocationSwitcherSheet extends StatelessWidget {
  const LocationSwitcherSheet({
    required this.selectedLocation,
    required this.recentLocations,
    required this.onScanQr,
    required this.onEnterCode,
    required this.onLocationSelected,
    super.key,
  });

  final HomeLocation selectedLocation;
  final List<RecentLocation> recentLocations;
  final VoidCallback onScanQr;
  final VoidCallback onEnterCode;
  final ValueChanged<HomeLocation> onLocationSelected;

  void _closeAndRun(BuildContext context, VoidCallback callback) {
    Navigator.of(context).pop();
    callback();
  }

  void _selectLocation(BuildContext context, HomeLocation location) {
    Navigator.of(context).pop();

    if (location.id != selectedLocation.id) {
      onLocationSelected(location);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            maxWidth: FixbackSizes.contentMaxWidth,
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: FixbackColors.surface,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(FixbackSizes.modalRadius),
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                FixbackSizes.space4,
                FixbackSizes.space3,
                FixbackSizes.space4,
                FixbackSizes.space4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                          'Pilih lokasi',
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
                  const SizedBox(height: FixbackSizes.space3),
                  Row(
                    children: [
                      Expanded(
                        child: _LocationAction(
                          icon: Icons.qr_code_scanner_rounded,
                          label: 'Scan QR',
                          onTap: () => _closeAndRun(context, onScanQr),
                        ),
                      ),
                      const SizedBox(width: FixbackSizes.space2),
                      Expanded(
                        child: _LocationAction(
                          icon: Icons.keyboard_rounded,
                          label: 'Masukkan kode',
                          onTap: () => _closeAndRun(context, onEnterCode),
                        ),
                      ),
                    ],
                  ),
                  if (recentLocations.isNotEmpty) ...[
                    const SizedBox(height: FixbackSizes.space5),
                    Text(
                      'Lokasi terakhir',
                      style: FixbackTypography.labelLargeStyle,
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    ...recentLocations.asMap().entries.map((entry) {
                      final recent = entry.value;
                      final isSelected =
                          recent.location.id == selectedLocation.id;

                      return Column(
                        children: [
                          _RecentLocationRow(
                            location: recent.location,
                            selected: isSelected,
                            onTap: () {
                              _selectLocation(context, recent.location);
                            },
                          ),
                          if (entry.key != recentLocations.length - 1)
                            const Divider(height: 1),
                        ],
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LocationAction extends StatelessWidget {
  const _LocationAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: FixbackColors.neutralSurface,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        child: SizedBox(
          height: 72,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: FixbackColors.primary,
                size: FixbackSizes.iconMedium,
              ),
              const SizedBox(width: FixbackSizes.space2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FixbackTypography.labelMediumStyle.copyWith(
                    color: FixbackColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentLocationRow extends StatelessWidget {
  const _RecentLocationRow({
    required this.location,
    required this.selected,
    required this.onTap,
  });

  final HomeLocation location;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${location.name}, ${location.areaLabel}'
          '${selected ? ', lokasi aktif' : ''}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: FixbackSizes.space3,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: FixbackSizes.iconMedium,
                  color: selected
                      ? FixbackColors.primary
                      : FixbackColors.textSecondary,
                ),
                const SizedBox(width: FixbackSizes.space3),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: location.name,
                          style: FixbackTypography.labelMediumStyle.copyWith(
                            color: FixbackColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: ' · ${location.areaLabel}',
                          style: FixbackTypography.bodySmallStyle.copyWith(
                            color: FixbackColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: FixbackSizes.space2),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: FixbackColors.primary,
                    size: FixbackSizes.iconMedium,
                  )
                else
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: FixbackColors.textSecondary,
                    size: FixbackSizes.iconMedium,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
