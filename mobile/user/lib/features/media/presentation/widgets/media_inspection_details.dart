import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../../data/media_inspection_api.dart';

class MediaInspectionDetails extends StatelessWidget {
  const MediaInspectionDetails({required this.result, super.key});

  final MediaInspectionResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = FixbackColors.of(context).textSecondary;
    final quality = result.quality;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.42,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'VISUAL QUALITY',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              _qualitySummary(quality.status),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: FixbackSizes.space2),
            _aspectRow(
              context,
              'Blur',
              quality.blur.status,
              quality.blur.value.toStringAsFixed(1) + ' ' + quality.blur.unit,
              quality.blur.note,
            ),
            _aspectRow(
              context,
              'Focus',
              quality.focus.status,
              quality.focus.value.toStringAsFixed(1) + ' ' + quality.focus.unit,
              quality.focus.note,
            ),
            _aspectRow(
              context,
              'Lighting',
              quality.lighting.status,
              'Mean ' + quality.lighting.meanLuminance.toStringAsFixed(1) +
                  '/255 · ' +
                  quality.lighting.underexposedPercent.toStringAsFixed(1) +
                  '% dark · ' +
                  quality.lighting.overexposedPercent.toStringAsFixed(1) +
                  '% clipped',
              quality.lighting.note,
            ),
            _aspectRow(
              context,
              'Contrast',
              quality.contrast.status,
              quality.contrast.value.toStringAsFixed(1) +
                  ' ' +
                  quality.contrast.unit,
              quality.contrast.note,
            ),
            const SizedBox(height: FixbackSizes.space2),
            Text(
              'Quality checks are visual heuristics. They do not determine photo authenticity or AI origin.',
              style: theme.textTheme.labelSmall?.copyWith(color: secondary),
            ),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              'FOOTPRINT MATRIX',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            if (result.footprintCandidates.isEmpty)
              Text(
                _emptyFootprintMessage(result.footprintStatus),
                style: theme.textTheme.bodySmall,
              )
            else
              for (final candidate in result.footprintCandidates)
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: FixbackSizes.space1,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• '),
                      Expanded(
                        child: Text(
                          candidate.categoryLabel +
                              ' · ' +
                              candidate.matchStrengthLabel,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'A software-name match is only a metadata candidate, not proof that pixels were edited or generated. Missing metadata does not prove originality.',
              style: theme.textTheme.labelSmall?.copyWith(color: secondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _aspectRow(
    BuildContext context,
    String label,
    String status,
    String metric,
    String note,
  ) {
    final theme = Theme.of(context);
    final secondary = FixbackColors.of(context).textSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: FixbackSizes.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                status.replaceAll('_', ' '),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Text(
            metric,
            style: theme.textTheme.labelSmall?.copyWith(color: secondary),
          ),
          if (note.isNotEmpty)
            Text(
              note,
              style: theme.textTheme.labelSmall?.copyWith(color: secondary),
            ),
        ],
      ),
    );
  }

  String _qualitySummary(String status) {
    return switch (status) {
      'SUITABLE' => 'All assessed visual-quality checks passed.',
      'REVIEW_REQUIRED' =>
        'One or more visual-quality checks need manual review.',
      'UNSUITABLE' =>
        'The visual-quality heuristics found significant limitations.',
      _ => 'Visual-quality assessment completed.',
    };
  }

  String _emptyFootprintMessage(String status) {
    return switch (status) {
      'METADATA_UNAVAILABLE' =>
        'Software metadata was unavailable for footprint classification.',
      'NO_STRONG_CANDIDATE' =>
        'No strong known image-editor or AI-generator name matched the metadata.',
      _ => 'No classified footprint candidate was recorded.',
    };
  }
}
