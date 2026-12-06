import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class HomeViewOptions {
  const HomeViewOptions({required this.statusFilter, required this.sortOrder});

  final TicketStatusFilter statusFilter;
  final TicketSortOrder sortOrder;
}

class TicketViewSelectorSheet extends StatefulWidget {
  const TicketViewSelectorSheet({
    required this.initialStatusFilter,
    required this.initialSortOrder,
    required this.recentLocations,
    required this.onScanQr,
    required this.onEnterCode,
    super.key,
  });

  final TicketStatusFilter initialStatusFilter;
  final TicketSortOrder initialSortOrder;
  final List<RecentLocation> recentLocations;
  final VoidCallback onScanQr;
  final VoidCallback onEnterCode;

  @override
  State<TicketViewSelectorSheet> createState() =>
      _TicketViewSelectorSheetState();
}

class _TicketViewSelectorSheetState extends State<TicketViewSelectorSheet> {
  late TicketStatusFilter _statusFilter;
  late TicketSortOrder _sortOrder;

  static const _filters = <(TicketStatusFilter, String)>[
    (TicketStatusFilter.all, 'Semua'),
    (TicketStatusFilter.processing, 'Diproses'),
    (TicketStatusFilter.underRepair, 'Perbaikan'),
    (TicketStatusFilter.resolved, 'Selesai'),
  ];

  static const _sortOptions = <(TicketSortOrder, String)>[
    (TicketSortOrder.latest, 'Terbaru'),
    (TicketSortOrder.popular, 'Terpopuler'),
    (TicketSortOrder.longestWaiting, 'Paling Lama Menunggu'),
  ];

  @override
  void initState() {
    super.initState();
    _statusFilter = widget.initialStatusFilter;
    _sortOrder = widget.initialSortOrder;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
            maxWidth: FixbackSizes.contentMaxWidth,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: FixbackColors.surface,
              borderRadius: const BorderRadius.vertical(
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
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: FixbackColors.border,
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusPill,
                        ),
                      ),
                      child: const SizedBox(width: 36, height: 4),
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pilih Lokasi & Tampilan',
                          style: textTheme.titleLarge,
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
                  _buildSectionTitle('Pilih lokasi'),
                  const SizedBox(height: FixbackSizes.space2),
                  Row(
                    children: [
                      Expanded(
                        child: _LocationActionTile(
                          icon: Icons.qr_code_scanner_rounded,
                          label: 'Scan QR',
                          onTap: () {
                            Navigator.pop(context);
                            widget.onScanQr();
                          },
                        ),
                      ),
                      const SizedBox(width: FixbackSizes.space3),
                      Expanded(
                        child: _LocationActionTile(
                          icon: Icons.key_rounded,
                          label: 'Masukkan Kode',
                          onTap: () {
                            Navigator.pop(context);
                            widget.onEnterCode();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (widget.recentLocations.isNotEmpty) ...[
                    const SizedBox(height: FixbackSizes.space5),
                    _buildSectionTitle('Lokasi terakhir'),
                    const SizedBox(height: FixbackSizes.space2),
                    ...widget.recentLocations.map((recent) {
                      return Padding(
                        padding: const EdgeInsets.only(
                          bottom: FixbackSizes.space2,
                        ),
                        child: _RecentLocationItem(recentLocation: recent),
                      );
                    }),
                  ],
                  const SizedBox(height: FixbackSizes.space5),
                  _buildSectionTitle('Status laporan'),
                  const SizedBox(height: FixbackSizes.space2),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: FixbackSizes.space2,
                    crossAxisSpacing: FixbackSizes.space2,
                    childAspectRatio: 3.3,
                    children: _filters.map((option) {
                      final selected = _statusFilter == option.$1;

                      return ChoiceChip(
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(option.$2, textAlign: TextAlign.center),
                        ),
                        selected: selected,
                        onSelected: (_) {
                          setState(() => _statusFilter = option.$1);
                        },
                        showCheckmark: false,
                        selectedColor: FixbackColors.secondary,
                        side: BorderSide(
                          color: selected
                              ? FixbackColors.primary
                              : FixbackColors.borderSubtle,
                        ),
                        labelStyle: textTheme.labelMedium?.copyWith(
                          color: selected
                              ? FixbackColors.primary
                              : FixbackColors.textSecondary,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: FixbackSizes.space5),
                  _buildSectionTitle('Urutkan laporan'),
                  const SizedBox(height: FixbackSizes.space2),
                  Wrap(
                    spacing: FixbackSizes.space2,
                    runSpacing: FixbackSizes.space2,
                    children: _sortOptions.map((option) {
                      final selected = _sortOrder == option.$1;

                      return ChoiceChip(
                        label: Text(option.$2),
                        selected: selected,
                        onSelected: (_) {
                          setState(() => _sortOrder = option.$1);
                        },
                        showCheckmark: false,
                        selectedColor: FixbackColors.secondary,
                        side: BorderSide(
                          color: selected
                              ? FixbackColors.primary
                              : FixbackColors.borderSubtle,
                        ),
                        labelStyle: textTheme.labelMedium?.copyWith(
                          color: selected
                              ? FixbackColors.primary
                              : FixbackColors.textSecondary,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: FixbackSizes.space5),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(
                          context,
                          HomeViewOptions(
                            statusFilter: _statusFilter,
                            sortOrder: _sortOrder,
                          ),
                        );
                      },
                      child: const Text('Terapkan'),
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

  Widget _buildSectionTitle(String title) {
    return Text(title, style: FixbackTypography.labelLargeStyle);
  }
}

class _LocationActionTile extends StatelessWidget {
  const _LocationActionTile({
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
      borderRadius: BorderRadius.circular(
        FixbackLocationSelectorTokens.actionTileRadius,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(
          FixbackLocationSelectorTokens.actionTileRadius,
        ),
        child: SizedBox(
          height: FixbackLocationSelectorTokens.actionTileMinimumHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: FixbackColors.primary,
                size: FixbackSizes.iconLarge,
              ),
              const SizedBox(height: FixbackSizes.space1),
              Text(label, style: FixbackTypography.labelMediumStyle),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentLocationItem extends StatelessWidget {
  const _RecentLocationItem({required this.recentLocation});

  final RecentLocation recentLocation;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: FixbackColors.borderSubtle),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      ),
      child: ListTile(
        dense: true,
        leading: const Icon(
          Icons.location_on_outlined,
          color: FixbackColors.textSecondary,
        ),
        title: Text(
          recentLocation.location.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          recentLocation.location.areaLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
