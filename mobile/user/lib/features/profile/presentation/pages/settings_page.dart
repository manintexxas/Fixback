import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    required this.onLogoutTap,
    this.isLoggingOut = false,
    super.key,
  });

  final VoidCallback onLogoutTap;
  final bool isLoggingOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            AppMenuHeader(
              key: const ValueKey('settings-header'),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('settings-back-button'),
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Text(
                    'Settings',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space4,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Account',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: fixback.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    Container(
                      padding: const EdgeInsets.all(FixbackSizes.space3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        border: Border.all(color: fixback.borderSubtle),
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.cardRadius,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.manage_accounts_outlined,
                            color: theme.colorScheme.primary,
                            size: FixbackSizes.iconLarge,
                          ),
                          const SizedBox(width: FixbackSizes.space3),
                          Expanded(
                            child: Text(
                              'Account settings',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: fixback.textSecondary,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Divider(color: fixback.borderSubtle, height: 1),
                    const SizedBox(height: FixbackSizes.space4),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('settings-logout-button'),
                        onPressed: isLoggingOut ? null : onLogoutTap,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: theme.colorScheme.error,
                          side: BorderSide(color: fixback.borderSubtle),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusMedium,
                            ),
                          ),
                          textStyle: FixbackTypography.labelLargeStyle.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.35,
                          ),
                        ),
                        icon: isLoggingOut
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.logout_outlined),
                        label: Text(
                          isLoggingOut ? 'LOGGING OUT' : 'LOG OUT',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
