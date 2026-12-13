import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthRollingCountdownDigits extends StatelessWidget {
  const AuthRollingCountdownDigits({
    required this.seconds,
    this.style,
    super.key,
  });

  final int seconds;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final safeSeconds = seconds.clamp(0, 5999).toInt();

    final minutes = (safeSeconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (safeSeconds % 60).toString().padLeft(2, '0');
    final value = '$minutes:$remainder';

    final digitStyle =
        style ??
        FixbackTypography.labelSmallStyle.copyWith(
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List<Widget>.generate(value.length, (index) {
        final character = value[index];

        return SizedBox(
          width: character == ':' ? 5 : 9,
          height: 18,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return ClipRect(
                child: FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.65),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
              );
            },
            child: Text(
              character,
              key: ValueKey('$index-$character'),
              textAlign: TextAlign.center,
              style: digitStyle,
            ),
          ),
        );
      }),
    );
  }
}

class AuthRateLimitCountdown extends StatefulWidget {
  const AuthRateLimitCountdown({
    required this.retryAfter,
    required this.foregroundColor,
    required this.containerColor,
    required this.onCompleted,
    super.key,
  });

  final Duration retryAfter;
  final Color foregroundColor;
  final Color containerColor;
  final VoidCallback onCompleted;

  @override
  State<AuthRateLimitCountdown> createState() => _AuthRateLimitCountdownState();
}

class _AuthRateLimitCountdownState extends State<AuthRateLimitCountdown> {
  late DateTime _deadline;

  Timer? _timer;

  bool _completionSent = false;

  int get _remainingSeconds {
    final remaining = _deadline.difference(DateTime.now());

    if (remaining <= Duration.zero) {
      return 0;
    }

    return (remaining.inMilliseconds / 1000).ceil();
  }

  String get _formattedRemaining {
    final seconds = _remainingSeconds;
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');

    return '$minutes:$remainder';
  }

  @override
  void initState() {
    super.initState();

    _deadline = DateTime.now().add(widget.retryAfter);
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant AuthRateLimitCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.retryAfter != widget.retryAfter) {
      _timer?.cancel();

      _deadline = DateTime.now().add(widget.retryAfter);
      _completionSent = false;

      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();

    if (_remainingSeconds <= 0) {
      _notifyCompleted();
      return;
    }

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final remaining = _remainingSeconds;

      setState(() {});

      if (remaining <= 0) {
        timer.cancel();
        _timer = null;

        _notifyCompleted();
      }
    });
  }

  void _notifyCompleted() {
    if (_completionSent) return;

    _completionSent = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      widget.onCompleted();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    final labelStyle = FixbackTypography.labelLargeStyle.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
      letterSpacing: 0.15,
    );

    final timerStyle = FixbackTypography.labelLargeStyle.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: widget.foregroundColor,
      letterSpacing: 0.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      label: 'Try again in $_formattedRemaining',
      liveRegion: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: double.infinity,
          height: 44,
          child: FilledButton(
            onPressed: null,
            style: FilledButton.styleFrom(
              disabledBackgroundColor: widget.containerColor,
              disabledForegroundColor: widget.foregroundColor,
              minimumSize: const Size.fromHeight(44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('TRY AGAIN IN', style: labelStyle),
                const SizedBox(width: 8),
                AuthRollingCountdownDigits(
                  seconds: _remainingSeconds,
                  style: timerStyle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
