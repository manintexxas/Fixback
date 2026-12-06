import 'package:material_ui/material_ui.dart';

import 'package:user/shared/widgets/feature_placeholder.dart';

class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeaturePlaceholder(
      icon: Icons.add_a_photo_outlined,
      title: 'Buat Laporan',
      description: 'Laporkan permasalahan fasilitas di sekitarmu.',
    );
  }
}
