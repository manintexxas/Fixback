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
        FixbackTypography.labelSmallStyle.copyWith(fontWeight: FontWeight.w700);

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
  const AuthRateLimitCountdown({required this.retryAfter, super.key});

  final Duration retryAfter;

  @override
  State<AuthRateLimitCountdown> createState() => _AuthRateLimitCountdownState();
}

class _AuthRateLimitCountdownState extends State<AuthRateLimitCountdown> {
  late final DateTime _deadline;

  Timer? _timer;

  int get _remainingSeconds {
    final remaining = _deadline.difference(DateTime.now());

    if (remaining <= Duration.zero) return 0;

    return (remaining.inMilliseconds / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();

    _deadline = DateTime.now().add(widget.retryAfter);

    if (_remainingSeconds > 0) {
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
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'TRY AGAIN IN ',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
        AuthRollingCountdownDigits(seconds: _remainingSeconds),
      ],
    );
  }
}
