import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../../application/auth_controller.dart';

class AuthenticatedPage extends StatefulWidget {
  const AuthenticatedPage({required this.controller, super.key});

  final AuthController controller;

  @override
  State<AuthenticatedPage> createState() => _AuthenticatedPageState();
}

class _AuthenticatedPageState extends State<AuthenticatedPage> {
  String? _errorMessage;

  Future<void> _logout() async {
    if (widget.controller.isBusy) return;

    setState(() {
      _errorMessage = null;
    });

    try {
      await widget.controller.logout();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _errorMessage =
            'Unable to contact the server. '
            'Your session is still active. Please retry logout.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('FIXBACK'),
        centerTitle: true,
        backgroundColor: colors.canvas,
      ),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(FixbackSizes.space5),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: FixbackSizes.space3),
                  Text(
                    'You are signed in',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  Text(
                    'Authentication is connected successfully. '
                    'The FIXBACK user workspace will be integrated '
                    'in a later feature batch.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: FixbackSizes.space3),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: FixbackSizes.space5),
                  AnimatedBuilder(
                    animation: widget.controller,
                    builder: (context, _) {
                      return FilledButton(
                        onPressed: widget.controller.isBusy ? null : _logout,
                        child: widget.controller.isBusy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('LOG OUT'),
                      );
                    },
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
