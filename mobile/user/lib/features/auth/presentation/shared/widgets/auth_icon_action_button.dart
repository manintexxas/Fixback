import 'package:flutter/material.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';

/// Auth-specific name retained for existing login and recovery call sites.
class AuthIconActionButton extends StatelessWidget {
  const AuthIconActionButton({
    required this.icon,
    required this.tooltip,
    required this.semanticLabel,
    required this.onPressed,
    this.enabled = true,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return AppIconActionButton(
      icon: icon,
      tooltip: tooltip,
      semanticLabel: semanticLabel,
      onPressed: onPressed,
      enabled: enabled,
    );
  }
}
