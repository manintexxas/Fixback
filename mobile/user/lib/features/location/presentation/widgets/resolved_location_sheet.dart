import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/location/domain/model/location_model.dart';

class ResolvedLocationSheet extends StatelessWidget {
  const ResolvedLocationSheet({required this.resolution, super.key});

  final LocationCodeResolution resolution;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FixbackSizes.space4,
          FixbackSizes.space4,
          FixbackSizes.space4,
          FixbackSizes.space4,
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
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
                ),
              ),
            ),
            const SizedBox(height: FixbackSizes.space4),
            Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: FixbackColors.primary,
                  size: FixbackSizes.iconMedium,
                ),
                const SizedBox(width: FixbackSizes.space2),
                Expanded(
                  child: Text(
                    'Lokasi berhasil ditemukan',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FixbackSizes.space4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(FixbackSizes.space4),
              decoration: BoxDecoration(
                color: FixbackColors.neutralSurface,
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    resolution.locationName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  _LocationDetail(
                    label: 'Titik akses',
                    value: resolution.accessPointName,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  _LocationDetail(
                    label: 'Jenis lokasi',
                    value: resolution.locationType,
                  ),
                ],
              ),
            ),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              'Lokasi telah dikenali, tetapi kehadiran fisik belum diverifikasi.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: FixbackColors.textSecondary),
            ),
            const SizedBox(height: FixbackSizes.space4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Gunakan lokasi'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Batal'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationDetail extends StatelessWidget {
  const _LocationDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 104,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: FixbackColors.textSecondary),
          ),
        ),
        Expanded(
          child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}
