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

    final style = FixbackTypography.labelSmallStyle.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: 0.35,
    );

    return Semantics(
      label: 'Registration progress, step $currentStep of $totalSteps',
      child: SizedBox(
        width: double.infinity,
        child: Align(
          alignment: Alignment.centerRight,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$currentStep',
                  style: style.copyWith(color: theme.colorScheme.primary),
                ),
                TextSpan(
                  text: '/$totalSteps',
                  style: style.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
            textAlign: TextAlign.right,
            textDirection: TextDirection.ltr,
          ),
        ),
      ),
    );
  }
}
