import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthRegistrationProgress extends StatelessWidget {
  const AuthRegistrationProgress({
    this.currentStep = 1,
    this.totalSteps = 3,
    super.key,
  }) : assert(currentStep >= 1),
       assert(totalSteps >= 1),
       assert(currentStep <= totalSteps);

  final int currentStep;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Semantics(
      label: 'Registration progress, step $currentStep of $totalSteps',
      child: ExcludeSemantics(
        child: Row(
          children: List<Widget>.generate(totalSteps, (index) {
            final step = index + 1;

            final isComplete = step < currentStep;
            final isCurrent = step == currentStep;

            final Color segmentColor;

            if (isCurrent) {
              segmentColor = theme.colorScheme.primary;
            } else if (isComplete) {
              segmentColor = theme.colorScheme.primary.withValues(alpha: 0.58);
            } else {
              segmentColor = colors.borderSubtle;
            }

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: index == totalSteps - 1 ? 0 : FixbackSizes.space2,
                ),
                child: AnimatedContainer(
                  key: ValueKey('registration-progress-segment-$step'),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeInOutCubic,
                  height: 4,
                  decoration: BoxDecoration(
                    color: segmentColor,
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusPill,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
