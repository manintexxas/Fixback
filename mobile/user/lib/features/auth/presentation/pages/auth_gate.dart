import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../../application/auth_controller.dart';
import 'authenticated_page.dart';
import 'login_page.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({required this.controller, super.key});

  final AuthController controller;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  void initState() {
    super.initState();

    unawaited(widget.controller.restoreSession());
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        switch (widget.controller.status) {
          case AuthStatus.restoring:
            return const _SessionLoadingPage();

          case AuthStatus.signedOut:
            return LoginPage(authController: widget.controller);

          case AuthStatus.signedIn:
            return AuthenticatedPage(controller: widget.controller);

          case AuthStatus.unavailable:
            return _SessionUnavailablePage(
              onRetry: widget.controller.restoreSession,
            );
        }
      },
    );
  }
}

class _SessionLoadingPage extends StatelessWidget {
  const _SessionLoadingPage();

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _SessionUnavailablePage extends StatelessWidget {
  const _SessionUnavailablePage({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(FixbackSizes.space5),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 42,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(height: FixbackSizes.space3),
                  Text(
                    'Unable to restore your session',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  Text(
                    'Check your connection and try again. '
                    'Your saved session has not been deleted.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space4),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onRetry,
                      child: const Text('RETRY'),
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
