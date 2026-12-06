import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:material_ui/material_ui.dart';

class FeaturePlaceholder extends StatelessWidget {
  const FeaturePlaceholder({
    required this.icon,
    required this.title,
    required this.description,
    super.key,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: FixbackColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FixbackSizes.contentMaxWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.all(FixbackSizes.space4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: FixbackColors.secondary,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusLarge,
                      ),
                    ),
                    child: SizedBox.square(
                      dimension: 64,
                      child: Icon(icon, size: 30, color: FixbackColors.primary),
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space4),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: textTheme.headlineSmall,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: FixbackColors.textSecondary,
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
