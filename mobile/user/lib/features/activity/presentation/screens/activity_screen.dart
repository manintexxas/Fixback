import 'package:material_ui/material_ui.dart';

import 'package:user/shared/widgets/feature_placeholder.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeaturePlaceholder(
      icon: Icons.history_rounded,
      title: 'Aktivitas',
      description: 'Pantau laporan dan kontribusi kamu.',
    );
  }
}
