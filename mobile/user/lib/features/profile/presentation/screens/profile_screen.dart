import 'package:material_ui/material_ui.dart';

import 'package:user/shared/widgets/feature_placeholder.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeaturePlaceholder(
      icon: Icons.person_outline_rounded,
      title: 'Profil',
      description: 'Kelola akun dan preferensi aplikasi.',
    );
  }
}
