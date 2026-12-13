import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthFlowCard extends StatefulWidget {
  const AuthFlowCard({required this.routeKey, required this.content, super.key});

  final Object routeKey;
  final Widget content;

  @override
  State<AuthFlowCard> createState() => _AuthFlowCardState();
}

class _AuthFlowCardState extends State<AuthFlowCard> {
  static const Duration _fadeOutDuration = Duration(milliseconds: 140);

  static const Duration _pauseAfterFadeOut = Duration(milliseconds: 80);

  static const Duration _resizeDuration = Duration(milliseconds: 240);

  static const Duration _pauseAfterResize = Duration(milliseconds: 80);

  static const Duration _fadeInDuration = Duration(milliseconds: 200);

  late Object _displayedRouteKey;
  late Widget _displayedContent;

  bool _contentVisible = true;
  bool _transitionRunning = false;
  bool _transitionScheduled = false;

  int _transitionGeneration = 0;
  int _scheduleGeneration = 0;

  @override
  void initState() {
    super.initState();

    _displayedRouteKey = widget.routeKey;
    _displayedContent = widget.content;
  }

  @override
  void didUpdateWidget(covariant AuthFlowCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.routeKey != widget.routeKey) {
      final targetRouteKey = widget.routeKey;
      final targetContent = widget.content;
      final schedule = ++_scheduleGeneration;

      _transitionScheduled = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || schedule != _scheduleGeneration) {
          return;
        }

        _transitionScheduled = false;

        unawaited(
          _transitionToView(
            targetRouteKey: targetRouteKey,
            targetContent: targetContent,
          ),
        );
      });

      return;
    }

    if (!_transitionRunning &&
        !_transitionScheduled &&
        _displayedRouteKey == widget.routeKey) {
      _displayedContent = widget.content;
    }
  }

  Future<void> _transitionToView({
    required Object targetRouteKey,
    required Widget targetContent,
  }) async {
    final generation = ++_transitionGeneration;

    _transitionRunning = true;

    setState(() {
      _contentVisible = false;
    });

    await Future<void>.delayed(_fadeOutDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    await Future<void>.delayed(_pauseAfterFadeOut);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    setState(() {
      _displayedRouteKey = targetRouteKey;
      _displayedContent = targetContent;
    });

    await Future<void>.delayed(_resizeDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    await Future<void>.delayed(_pauseAfterResize);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    setState(() {
      _contentVisible = true;
    });

    await Future<void>.delayed(_fadeInDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    _transitionRunning = false;
  }

  @override
  void dispose() {
    _transitionGeneration++;
    _scheduleGeneration++;

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.space4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: colors.borderSubtle, width: 1),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 24,
            spreadRadius: -7,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: AnimatedSize(
        duration: _resizeDuration,
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        child: ClipRect(
          child: AnimatedOpacity(
            duration: _contentVisible ? _fadeInDuration : _fadeOutDuration,
            curve: _contentVisible ? Curves.easeOutCubic : Curves.easeInCubic,
            opacity: _contentVisible ? 1 : 0,
            child: KeyedSubtree(
              key: ValueKey<Object>(_displayedRouteKey),
              child: _displayedContent,
            ),
          ),
        ),
      ),
    );
  }
}
