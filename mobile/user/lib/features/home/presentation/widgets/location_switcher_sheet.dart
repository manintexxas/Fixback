import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:flutter/services.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/location/domain/model/location_model.dart'
    hide LocationPresence;
import 'package:user/features/location/domain/repositories/location_repositories.dart';
import 'package:user/features/location/presentation/viewmodel/location_viewmodel.dart';

enum _LocationSheetMode { scan, code, history }

class LocationSwitcherSheet extends StatefulWidget {
  const LocationSwitcherSheet({
    required this.locationContext,
    required this.repository,
    required this.onLocationSelected,
    super.key,
  });

  final HomeLocationContext locationContext;
  final LocationRepository repository;
  final ValueChanged<HomeLocation> onLocationSelected;

  @override
  State<LocationSwitcherSheet> createState() => _LocationSwitcherSheetState();
}

class _LocationSwitcherSheetState extends State<LocationSwitcherSheet> {
  static const double _connectionPanelHeight = 300;

  final GlobalKey<_LocationScannerPanelState> _scannerPanelKey =
      GlobalKey<_LocationScannerPanelState>();

  _LocationSheetMode _mode = _LocationSheetMode.scan;
  _LocationSheetMode _previousMode = _LocationSheetMode.scan;

  void _selectMode(_LocationSheetMode mode) {
    if (_mode == mode) return;

    if (_mode == _LocationSheetMode.scan) {
      unawaited(_scannerPanelKey.currentState?.stopCamera());
    }

    setState(() => _mode = mode);
  }

  void _openHistory() {
    _previousMode = _mode;

    if (_mode == _LocationSheetMode.scan) {
      unawaited(_scannerPanelKey.currentState?.stopCamera());
    }

    setState(() => _mode = _LocationSheetMode.history);
  }

  void _returnToPreviousMode() {
    setState(() => _mode = _previousMode);
  }

  void _selectLocation(HomeLocation location) {
    Navigator.of(context).pop();

    if (location.id != widget.locationContext.selectedLocation.id) {
      widget.onLocationSelected(location);
    }
  }

  List<HomeLocation> get _historyLocations {
    final recent = widget.locationContext.recentLocations
        .map((item) => item.location)
        .toList();

    final selected = widget.locationContext.selectedLocation;

    if (!recent.any((item) => item.id == selected.id)) {
      recent.insert(0, selected);
    }

    return recent;
  }

  String get _title {
    return switch (_mode) {
      _LocationSheetMode.scan => 'Scan QR Lokasi',
      _LocationSheetMode.code => 'Enter Unique Code',
      _LocationSheetMode.history => 'Riwayat Lokasi',
    };
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.76;

    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: FixbackSizes.contentMaxWidth,
          ),
          child: SizedBox(
            height: sheetHeight,
            child: Material(
              color: FixbackColors.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(FixbackSizes.modalRadius),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      FixbackSizes.space4,
                      FixbackSizes.space3,
                      FixbackSizes.space2,
                      0,
                    ),
                    child: Column(
                      children: [
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: FixbackColors.border,
                              borderRadius: BorderRadius.circular(
                                FixbackSizes.radiusPill,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: FixbackSizes.space3),
                        Row(
                          children: [
                            if (_mode == _LocationSheetMode.history)
                              IconButton(
                                tooltip: 'Kembali',
                                onPressed: _returnToPreviousMode,
                                icon: const Icon(Icons.arrow_back_rounded),
                              )
                            else
                              const SizedBox(width: 48),
                            Expanded(
                              child: Text(
                                _title,
                                textAlign: TextAlign.center,
                                style: FixbackTypography.titleMediumStyle,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Tutup',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        FixbackSizes.space4,
                        FixbackSizes.space2,
                        FixbackSizes.space4,
                        FixbackSizes.space4,
                      ),
                      child: _mode == _LocationSheetMode.history
                          ? _buildHistory()
                          : _buildConnection(context),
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

  Widget _buildConnection(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRect(
          child: SizedBox(
            height: _connectionPanelHeight,
            child: AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              reverseDuration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final offset = Tween<Offset>(
                  begin: const Offset(0, 0.035),
                  end: Offset.zero,
                ).animate(animation);

                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: offset, child: child),
                );
              },
              child: _mode == _LocationSheetMode.scan
                  ? _LocationScannerPanel(
                      key: _scannerPanelKey,
                      repository: widget.repository,
                    )
                  : _LocationCodePanel(
                      key: const ValueKey('location-code-panel'),
                      repository: widget.repository,
                    ),
            ),
          ),
        ),
        const SizedBox(height: FixbackSizes.space4),
        _LocationModeSelector(selectedMode: _mode, onSelected: _selectMode),
        const SizedBox(height: FixbackSizes.space4),
        _CurrentLocationIndicator(
          locationContext: widget.locationContext,
          onTap: _openHistory,
        ),
      ],
    );
  }

  Widget _buildHistory() {
    final locations = _historyLocations;
    final selectedID = widget.locationContext.selectedLocation.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Lokasi yang pernah digunakan',
          style: FixbackTypography.bodySmallStyle.copyWith(
            color: FixbackColors.textSecondary,
          ),
        ),
        const SizedBox(height: FixbackSizes.space3),
        ...locations.asMap().entries.map((entry) {
          final location = entry.value;
          final selected = location.id == selectedID;

          return Column(
            children: [
              _RecentLocationRow(
                location: location,
                selected: selected,
                onTap: () => _selectLocation(location),
              ),
              if (entry.key != locations.length - 1)
                const Divider(height: 1, color: FixbackColors.borderSubtle),
            ],
          );
        }),
      ],
    );
  }
}

class _LocationModeSelector extends StatelessWidget {
  const _LocationModeSelector({
    required this.selectedMode,
    required this.onSelected,
  });

  final _LocationSheetMode selectedMode;
  final ValueChanged<_LocationSheetMode> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(FixbackSizes.space1),
      decoration: BoxDecoration(
        color: FixbackColors.neutralSurface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeButton(
              label: 'Scan QR',
              icon: Icons.qr_code_scanner_rounded,
              selected: selectedMode == _LocationSheetMode.scan,
              onTap: () => onSelected(_LocationSheetMode.scan),
            ),
          ),
          Expanded(
            child: _ModeButton(
              label: 'Enter Unique Code',
              icon: Icons.keyboard_rounded,
              selected: selectedMode == _LocationSheetMode.code,
              onTap: () => onSelected(_LocationSheetMode.code),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? FixbackColors.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        child: SizedBox(
          height: FixbackSizes.minimumTouchTarget,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: FixbackSizes.iconMedium,
                color: selected
                    ? FixbackColors.onPrimary
                    : FixbackColors.textSecondary,
              ),
              const SizedBox(width: FixbackSizes.space2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FixbackTypography.labelMediumStyle.copyWith(
                    color: selected
                        ? FixbackColors.onPrimary
                        : FixbackColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CurrentLocationIndicator extends StatelessWidget {
  const _CurrentLocationIndicator({
    required this.locationContext,
    required this.onTap,
  });

  final HomeLocationContext locationContext;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final location = locationContext.selectedLocation;
    final isActive = locationContext.presence == LocationPresence.inRange;

    return Material(
      color: FixbackColors.neutralSurface,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space3,
            vertical: FixbackSizes.space3,
          ),
          child: Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: FixbackColors.primary,
                size: FixbackSizes.iconMedium,
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      location.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FixbackTypography.labelLargeStyle,
                    ),
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      location.areaLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FixbackTypography.bodySmallStyle.copyWith(
                        color: FixbackColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Text(
                isActive ? 'AKTIF' : 'NON-AKTIF',
                style: FixbackTypography.labelSmallStyle.copyWith(
                  color: isActive
                      ? FixbackColors.success
                      : FixbackColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: FixbackSizes.space1),
              const Icon(
                Icons.chevron_right_rounded,
                color: FixbackColors.textSecondary,
                size: FixbackSizes.iconMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationScannerPanel extends StatefulWidget {
  const _LocationScannerPanel({required this.repository, super.key});

  final LocationRepository repository;

  @override
  State<_LocationScannerPanel> createState() => _LocationScannerPanelState();
}

class _LocationScannerPanelState extends State<_LocationScannerPanel> {
  late final MobileScannerController _controller;
  late final LocationResolverViewModel _viewModel;

  bool _handlingCode = false;

  @override
  void initState() {
    super.initState();

    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );

    _viewModel = LocationResolverViewModel(widget.repository);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> stopCamera() async {
    try {
      await _controller.stop();
    } catch (_) {
      // The controller may already be stopped or disposed.
    }
  }

  Future<void> _handleDetection(BarcodeCapture capture) async {
    if (_handlingCode || _viewModel.isResolving) return;

    String? scannedCode;

    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;

      if (value != null && value.isNotEmpty) {
        scannedCode = value;
        break;
      }
    }

    if (scannedCode == null) return;

    _handlingCode = true;
    setState(() {});

    try {
      await _controller.stop();

      if (!mounted) return;

      final result = await _viewModel.resolve(scannedCode);

      if (!mounted) return;

      if (result != null) {
        Navigator.of(context).pop<LocationCodeResolution>(result);
        return;
      }
    } catch (_) {
      // Resolver and camera errors are presented in the panel.
    }

    if (!mounted) return;

    _handlingCode = false;
    setState(() {});

    try {
      await _controller.start();
    } catch (_) {
      // MobileScanner errorBuilder handles camera errors.
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } catch (_) {
      // The scanner remains usable without torch support.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
          child: SizedBox(
            height: 190,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _handleDetection,
                  errorBuilder: (context, error) {
                    return const _CameraErrorState();
                  },
                ),
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 170,
                      height: 170,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: FixbackColors.onPrimary,
                          width: 2.5,
                        ),
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusLarge,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: FixbackSizes.space2,
                  bottom: FixbackSizes.space2,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.48),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Lampu kamera',
                      onPressed: _toggleTorch,
                      color: FixbackColors.onPrimary,
                      icon: const Icon(Icons.flashlight_on_rounded),
                    ),
                  ),
                ),
                if (_handlingCode)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: 0.55),
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            color: FixbackColors.onPrimary,
                          ),
                          SizedBox(height: FixbackSizes.space3),
                          Text(
                            'Memeriksa lokasi...',
                            style: TextStyle(color: FixbackColors.onPrimary),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: FixbackSizes.space2),
        SizedBox(
          height: 52,
          child: AnimatedBuilder(
            animation: _viewModel,
            builder: (context, _) {
              if (_viewModel.errorMessage != null) {
                return _ValidationFeedback(
                  message: _viewModel.errorMessage,
                  violations: _viewModel.violations,
                );
              }

              return Center(
                child: Text(
                  'Arahkan kamera ke QR Code lokasi FIXBACK.',
                  textAlign: TextAlign.center,
                  style: FixbackTypography.bodySmallStyle.copyWith(
                    color: FixbackColors.textSecondary,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LocationCodePanel extends StatefulWidget {
  const _LocationCodePanel({required this.repository, super.key});

  final LocationRepository repository;

  @override
  State<_LocationCodePanel> createState() => _LocationCodePanelState();
}

class _LocationCodePanelState extends State<_LocationCodePanel> {
  late final TextEditingController _controller;
  late final LocationResolverViewModel _viewModel;

  String? _lastSubmittedCode;

  // Prevent input changes while the resolve request is in progress.
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();

    _controller = TextEditingController();
    _viewModel = LocationResolverViewModel(widget.repository);
  }

  @override
  void dispose() {
    _controller.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  void _onCodeChanged(String value) {
    if (_isSubmitting) return;

    setState(() {});

    _viewModel.clearError();

    if (value.length < 6) {
      _lastSubmittedCode = null;
      return;
    }

    if (value.length == 6 &&
        value != _lastSubmittedCode &&
        !_viewModel.isResolving) {
      _lastSubmittedCode = value;
      unawaited(_submit(value));
    }
  }

  Future<void> _submit(String code) async {
    if (_isSubmitting || _viewModel.isResolving) return;

    setState(() {
      _isSubmitting = true;
    });

    try {
      final result = await _viewModel.resolve(code);

      if (!mounted) return;

      if (result != null) {
        Navigator.of(context).pop<LocationCodeResolution>(result);
        return;
      }
    } finally {
      if (mounted) {
        setState(() {
          _controller.clear();
          _lastSubmittedCode = null;
          _isSubmitting = false;
        });
      }
    }
  }

  Widget _buildStatus() {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) {
        if (_viewModel.isResolving) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                SizedBox(height: FixbackSizes.space1),
                Text(
                  'Memeriksa lokasi...',
                  style: FixbackTypography.bodySmallStyle,
                ),
              ],
            ),
          );
        }

        if (_viewModel.errorMessage != null) {
          return _ValidationFeedback(
            message: _viewModel.errorMessage,
            violations: _viewModel.violations,
          );
        }

        return Center(
          child: Text(
            'Kode akan diperiksa secara otomatis.',
            textAlign: TextAlign.center,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: FixbackColors.textSecondary,
            ),
          ),
        );
      },
    );
  }

  
Widget _buildCodeBoxes() {
  final code = _controller.text;

  return Semantics(
    label: 'Kode lokasi, enam karakter',
    textField: true,
    child: SizedBox(
      height: 58,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const preferredWidth = 258.0;
          const preferredGap = 6.0;

          final availableWidth = constraints.maxWidth;
          final groupWidth = availableWidth.isFinite
              ? availableWidth.clamp(0.0, preferredWidth).toDouble()
              : preferredWidth;

          final gap = groupWidth >= preferredWidth
              ? preferredGap
              : (groupWidth * 0.02).clamp(1.0, preferredGap).toDouble();

          final boxWidth = (groupWidth - (gap * 5)) / 6;

          return Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: SizedBox(
                  width: groupWidth,
                  height: 44,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(6, (index) {
                      final hasCharacter = index < code.length;
                      final isCurrent =
                          index == code.length && code.length < 6;

                      return SizedBox(
                        width: boxWidth,
                        height: 44,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          decoration: BoxDecoration(
                            color: hasCharacter
                                ? FixbackColors.secondary
                                : FixbackColors.neutralSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isCurrent
                                  ? FixbackColors.primary
                                  : FixbackColors.border,
                              width: isCurrent ? 1.6 : 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: hasCharacter
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    code[index],
                                    style: FixbackTypography.titleMediumStyle
                                        .copyWith(
                                      color: FixbackColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      );
                    }),
                  ),
                ),
              ),
              Positioned.fill(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  enabled: !_isSubmitting,
                  inputFormatters: const [
                    _UppercaseAsciiLocationCodeFormatter(),
                  ],
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  maxLines: 1,
                  maxLength: 6,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  showCursor: false,
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  style: const TextStyle(
                    color: Colors.transparent,
                    fontSize: 1,
                    height: 1,
                  ),
                  cursorColor: Colors.transparent,
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(height: 58),
                  ),
                  onChanged: _onCodeChanged,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}


  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: FixbackSizes.space3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Masukkan kode lokasi',
            textAlign: TextAlign.center,
            style: FixbackTypography.titleMediumStyle,
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            'Gunakan 6 karakter huruf atau angka dari lokasi FIXBACK.',
            textAlign: TextAlign.center,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: FixbackColors.textSecondary,
            ),
          ),
          const SizedBox(height: FixbackSizes.space4),
          _buildCodeBoxes(),
          const SizedBox(height: FixbackSizes.space2),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${_controller.text.length}/6',
              style: FixbackTypography.bodySmallStyle.copyWith(
                color: FixbackColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          SizedBox(height: 56, child: _buildStatus()),
        ],
      ),
    );
  }
}

class _ValidationFeedback extends StatelessWidget {
  const _ValidationFeedback({required this.message, required this.violations});

  final String? message;
  final List<ApiValidationViolation> violations;

  @override
  Widget build(BuildContext context) {
    if (message == null || message!.isEmpty) {
      return const SizedBox.expand();
    }

    return SingleChildScrollView(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(FixbackSizes.space3),
        decoration: BoxDecoration(
          color: FixbackColors.errorSurface,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message!,
              style: FixbackTypography.labelMediumStyle.copyWith(
                color: FixbackColors.error,
              ),
            ),
            for (final violation in violations)
              Padding(
                padding: const EdgeInsets.only(top: FixbackSizes.space2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        violation.cause,
                        style: FixbackTypography.bodySmallStyle.copyWith(
                          color: FixbackColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: FixbackSizes.space2),
                    Text(
                      '×${violation.contains}',
                      style: FixbackTypography.labelMediumStyle.copyWith(
                        color: FixbackColors.error,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentLocationRow extends StatelessWidget {
  const _RecentLocationRow({
    required this.location,
    required this.selected,
    required this.onTap,
  });

  final HomeLocation location;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${location.name}, ${location.areaLabel}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: FixbackSizes.space3),
            child: Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: FixbackSizes.iconMedium,
                  color: selected
                      ? FixbackColors.primary
                      : FixbackColors.textSecondary,
                ),
                const SizedBox(width: FixbackSizes.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        location.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FixbackTypography.labelMediumStyle.copyWith(
                          color: FixbackColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: FixbackSizes.space1),
                      Text(
                        location.areaLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FixbackTypography.bodySmallStyle.copyWith(
                          color: FixbackColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FixbackSizes.space2),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                  color: selected
                      ? FixbackColors.primary
                      : FixbackColors.textSecondary,
                  size: FixbackSizes.iconMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraErrorState extends StatelessWidget {
  const _CameraErrorState();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: FixbackColors.neutralSurface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(FixbackSizes.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_outlined,
                size: FixbackSizes.iconLarge,
                color: FixbackColors.textSecondary,
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                'Kamera tidak dapat digunakan. Periksa izin kamera perangkat.',
                textAlign: TextAlign.center,
                style: FixbackTypography.bodySmallStyle.copyWith(
                  color: FixbackColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UppercaseAsciiLocationCodeFormatter extends TextInputFormatter {
  const _UppercaseAsciiLocationCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final uppercase = newValue.text.replaceAllMapped(
      RegExp(r'[a-z]'),
      (match) => match[0]!.toUpperCase(),
    );

    if (uppercase == newValue.text) return newValue;

    int normalizeOffset(int offset) {
      return offset.clamp(0, uppercase.length).toInt();
    }

    return newValue.copyWith(
      text: uppercase,
      selection: TextSelection(
        baseOffset: normalizeOffset(newValue.selection.baseOffset),
        extentOffset: normalizeOffset(newValue.selection.extentOffset),
      ),
      composing: TextRange.empty,
    );
  }
}
