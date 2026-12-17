import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/media/data/media_inspection_api.dart';

void main() {
  test('quality review does not change image processability', () {
    final result = MediaInspectionResult.fromResponse({
      'data': {
        'status': 'PROCESSABLE',
        'original': {
          'format': 'jpeg',
          'size_bytes': 1200,
          'width': 640,
          'height': 480,
          'sha256': 'original-hash',
        },
        'sanitized': {
          'format': 'jpeg',
          'size_bytes': 900,
          'width': 640,
          'height': 480,
          'sha256': 'sanitized-hash',
          'sanitization_state': 'passed',
          'verification_state': 'passed',
        },
        'editing_footprint': {
          'status': 'CANDIDATES_FOUND',
          'indicator_count': 2,
          'candidates': [
            {
              'code': 'IMAGE_EDITOR_DECLARED',
              'category': 'IMAGE_EDITOR',
              'match_strength': 'STRONG_METADATA_MATCH',
            },
            {
              'code': 'AI_IMAGE_GENERATOR_DECLARED',
              'category': 'AI_IMAGE_GENERATOR',
              'match_strength': 'STRONG_METADATA_MATCH',
            },
          ],
        },
        'quality': {
          'status': 'REVIEW_REQUIRED',
          'blur': {
            'status': 'REVIEW',
            'value': 125.5,
            'unit': 'variance',
            'note': 'Inspect blur.',
          },
          'focus': {
            'status': 'PASS',
            'value': 2400.0,
            'unit': 'variance',
            'note': 'Focus pass.',
          },
          'lighting': {
            'status': 'PASS',
            'mean_luminance': 132.5,
            'underexposed_percent': 1.2,
            'overexposed_percent': 0.4,
            'note': 'Exposure pass.',
          },
          'contrast': {
            'status': 'PASS',
            'value': 34.2,
            'unit': 'luminance standard deviation',
            'note': 'Contrast pass.',
          },
        },
      },
    });

    expect(result.isProcessable, isTrue);
    expect(result.quality.status, 'REVIEW_REQUIRED');
    expect(result.quality.blur.status, 'REVIEW');
    expect(result.quality.lighting.meanLuminance, 132.5);
    expect(result.footprintCandidates, hasLength(2));
    expect(result.footprintCandidates.first.category, 'IMAGE_EDITOR');
    expect(result.footprintCandidates.last.category, 'AI_IMAGE_GENERATOR');
  });
}
