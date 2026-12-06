import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/domain/models/home_models.dart';

class HomeFilterStrip extends StatefulWidget {
  const HomeFilterStrip({
    required this.statusFilter,
    required this.sortOrder,
    required this.onStatusChanged,
    required this.onSortChanged,
    super.key,
  });

  final TicketStatusFilter statusFilter;
  final TicketSortOrder sortOrder;
  final ValueChanged<TicketStatusFilter> onStatusChanged;
  final ValueChanged<TicketSortOrder> onSortChanged;

  @override
  State<HomeFilterStrip> createState() => _HomeFilterStripState();
}

enum _FilterField { status, sort }

class _HomeFilterStripState extends State<HomeFilterStrip> {
  final LayerLink _statusLink = LayerLink();
  final LayerLink _sortLink = LayerLink();
  final GlobalKey _statusKey = GlobalKey();
  final GlobalKey _sortKey = GlobalKey();
  final Object _tapRegionGroup = Object();

  OverlayEntry? _overlayEntry;
  _FilterField? _openField;

  bool _openAbove = false;
  double _menuWidth = 0;
  double _menuMaxHeight = 300;

  static const _menuSpacing = 8.0;
  static const _screenMargin = 12.0;
  static const _menuRadius = 12.0;
  static const _optionMinHeight = 44.0;
  static const _menuVerticalPadding = 6.0;

  double _estimateOptionHeight(String label, double width) {
    final availableTextWidth = math.max(1.0, width - 57);
    final estimatedTextWidth = label.length * 7.0;
    final lineCount = (estimatedTextWidth / availableTextWidth).ceil().clamp(
      1,
      3,
    );

    return math.max(_optionMinHeight, lineCount * 19.0 + 16);
  }

  double _estimateMenuHeight(_FilterField field, double width) {
    final labels = field == _FilterField.status
        ? ['Semua', 'Diproses', 'Perbaikan', 'Selesai']
        : ['Terbaru', 'Terpopuler', 'Paling Lama Menunggu'];

    final optionsHeight = labels.fold<double>(
      0,
      (total, label) => total + _estimateOptionHeight(label, width),
    );

    return optionsHeight + _menuVerticalPadding * 2;
  }

  void _toggleMenu(_FilterField field) {
    if (_openField == field) {
      _closeMenu();
      return;
    }

    final key = field == _FilterField.status ? _statusKey : _sortKey;

    final link = field == _FilterField.status ? _statusLink : _sortLink;

    final targetContext = key.currentContext;
    if (targetContext == null) return;

    final target = targetContext.findRenderObject();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayRender = overlay.context.findRenderObject();

    if (target is! RenderBox || overlayRender is! RenderBox) {
      return;
    }

    final overlaySize = overlayRender.size;
    final targetPosition = target.localToGlobal(
      Offset.zero,
      ancestor: overlayRender,
    );

    final targetRect = targetPosition & target.size;

    // The popover uses exactly the trigger's width.
    _menuWidth = target.size.width;

    final preferredHeight = _estimateMenuHeight(field, _menuWidth);

    final availableBelow =
        overlaySize.height - targetRect.bottom - _screenMargin - _menuSpacing;

    final availableAbove = targetRect.top - _screenMargin - _menuSpacing;

    _openAbove =
        availableBelow < preferredHeight && availableAbove > availableBelow;

    _menuMaxHeight = math.max(
      _optionMinHeight,
      _openAbove ? availableAbove : availableBelow,
    );

    _closeMenu(updateState: false);

    setState(() => _openField = field);

    _overlayEntry = OverlayEntry(builder: (_) => _buildOverlay(link, field));

    overlay.insert(_overlayEntry!);
  }

  void _closeMenu({bool updateState = true}) {
    final entry = _overlayEntry;

    if (entry == null && _openField == null) return;

    _overlayEntry = null;
    _openField = null;

    entry?.remove();
    entry?.dispose();

    if (updateState && mounted) {
      setState(() {});
    }
  }

  Widget _buildOverlay(LayerLink link, _FilterField field) {
    final options = field == _FilterField.status
        ? _buildStatusOptions()
        : _buildSortOptions();

    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            targetAnchor: _openAbove ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor: _openAbove
                ? Alignment.bottomLeft
                : Alignment.topLeft,
            offset: Offset(0, _openAbove ? -_menuSpacing : _menuSpacing),
            child: TapRegion(
              groupId: _tapRegionGroup,
              onTapOutside: (_) => _closeMenu(),
              child: Focus(
                autofocus: true,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape) {
                    _closeMenu();
                    return KeyEventResult.handled;
                  }

                  return KeyEventResult.ignored;
                },
                child: Material(
                  color: FixbackColors.surface,
                  elevation: 8,
                  shadowColor: FixbackColors.shadowStrong,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(_menuRadius),
                    side: const BorderSide(color: FixbackColors.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: _menuWidth,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: _menuMaxHeight),
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: _menuVerticalPadding,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: options,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildStatusOptions() {
    const options = [
      (TicketStatusFilter.all, 'Semua'),
      (TicketStatusFilter.processing, 'Diproses'),
      (TicketStatusFilter.underRepair, 'Perbaikan'),
      (TicketStatusFilter.resolved, 'Selesai'),
    ];

    return [
      for (final option in options)
        _PopoverOption(
          label: option.$2,
          selected: widget.statusFilter == option.$1,
          onTap: () {
            widget.onStatusChanged(option.$1);
            _closeMenu();
          },
        ),
    ];
  }

  List<Widget> _buildSortOptions() {
    const options = [
      (TicketSortOrder.latest, 'Terbaru'),
      (TicketSortOrder.popular, 'Terpopuler'),
      (TicketSortOrder.longestWaiting, 'Paling Lama Menunggu'),
    ];

    return [
      for (final option in options)
        _PopoverOption(
          label: option.$2,
          selected: widget.sortOrder == option.$1,
          onTap: () {
            widget.onSortChanged(option.$1);
            _closeMenu();
          },
        ),
    ];
  }

  String get _statusLabel {
    return switch (widget.statusFilter) {
      TicketStatusFilter.all => 'Status',
      TicketStatusFilter.processing => 'Diproses',
      TicketStatusFilter.underRepair => 'Perbaikan',
      TicketStatusFilter.resolved => 'Selesai',
    };
  }

  String get _sortLabel {
    return switch (widget.sortOrder) {
      TicketSortOrder.latest => 'Terbaru',
      TicketSortOrder.popular => 'Terpopuler',
      TicketSortOrder.longestWaiting => 'Paling Lama Menunggu',
    };
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    _overlayEntry?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TapRegion(
            groupId: _tapRegionGroup,
            child: CompositedTransformTarget(
              key: _statusKey,
              link: _statusLink,
              child: _FilterFieldButton(
                label: _statusLabel,
                expanded: _openField == _FilterField.status,
                active: widget.statusFilter != TicketStatusFilter.all,
                onTap: () => _toggleMenu(_FilterField.status),
              ),
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space3),
        Expanded(
          child: TapRegion(
            groupId: _tapRegionGroup,
            child: CompositedTransformTarget(
              key: _sortKey,
              link: _sortLink,
              child: _FilterFieldButton(
                label: _sortLabel,
                expanded: _openField == _FilterField.sort,
                active: widget.sortOrder != TicketSortOrder.latest,
                onTap: () => _toggleMenu(_FilterField.sort),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterFieldButton extends StatelessWidget {
  const _FilterFieldButton({
    required this.label,
    required this.expanded,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? FixbackColors.secondary : FixbackColors.surface,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
            border: Border.all(
              color: active
                  ? FixbackColors.primary.withValues(alpha: 0.35)
                  : FixbackColors.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FixbackTypography.labelMediumStyle.copyWith(
                    color: active
                        ? FixbackColors.primary
                        : FixbackColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: active
                    ? FixbackColors.primary
                    : FixbackColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PopoverOption extends StatelessWidget {
  const _PopoverOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 19,
                      color: selected
                          ? FixbackColors.primary
                          : FixbackColors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        softWrap: true,
                        style: FixbackTypography.bodyMediumStyle.copyWith(
                          color: selected
                              ? FixbackColors.primary
                              : FixbackColors.textPrimary,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
