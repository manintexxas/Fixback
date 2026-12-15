import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/fixback_app.dart';
import 'package:user/features/auth/data/recovery_models.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer3/forgot_account_layer3_content.dart';

void main() {
  testWidgets('login page displays its current approved components', (
    tester,
  ) async {
    await tester.pumpWidget(const FixbackApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Welcome Back'), findsOneWidget);
    expect(
      find.text('Report issues. Help improve the places we share.'),
      findsOneWidget,
    );
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Forgot account?'), findsOneWidget);
    expect(find.text('LOGIN'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text("Don't have an account?"), findsOneWidget);
    expect(find.text('Sign up'), findsOneWidget);
    expect(find.text('© 2026 FIXBACK'), findsOneWidget);
  });

  testWidgets(
    'Save Changes stays disabled during username cooldown until another valid change exists',
    (tester) async {
      final now = DateTime.now().toUtc();

      await tester.pumpWidget(
        MaterialApp(
          theme: FixbackTheme.light,
          home: Scaffold(
            body: Center(
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 420,
                  child: ForgotAccountLayer3Content(
                    recoveryGrant: 'test-recovery-grant',
                    loadCurrentUsername: (_) async => RecoveryUsernameState(
                      username: 'current_user',
                      usernameChangeRestricted: true,
                      usernameChangeAvailableAt: now.add(
                        const Duration(days: 7),
                      ),
                      serverNow: now,
                    ),
                    updateCredential: ({
                      required recoveryGrant,
                      newUsername,
                      newPassword,
                    }) async {},
                    onExit: () {},
                    onCompleted: () {},
                    onNotification: (_) {},
                    cardAnchorKey: GlobalKey(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final saveButton = find.byKey(
        const ValueKey('forgot-account-save-changes-button'),
      );
      expect(saveButton, findsOneWidget);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
      expect(find.byKey(const ValueKey('forgot-account-username-cooldown')), findsOneWidget);

      await tester.tap(find.text('Change Password'));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(
        find.byKey(const ValueKey('forgot-account-new-password-input')),
        'StrongPassword123!',
      );
      await tester.enterText(
        find.byKey(const ValueKey('forgot-account-confirm-password-input')),
        'StrongPassword123!',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    },
  );

  testWidgets('login remains disabled until both credentials are eligible', (
    tester,
  ) async {
    await tester.pumpWidget(const FixbackApp());
    await tester.pump(const Duration(milliseconds: 100));

    final loginButton = find.byKey(const ValueKey('login-submit'));
    expect(loginButton, findsOneWidget);
    expect(tester.widget<FilledButton>(loginButton).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('username-input')),
      'testuser',
    );
    await tester.pump();

    expect(tester.widget<FilledButton>(loginButton).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('password-input')),
      'short',
    );
    await tester.pump();

    expect(tester.widget<FilledButton>(loginButton).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('password-input')),
      'Password123!',
    );
    await tester.pump();

    expect(tester.widget<FilledButton>(loginButton).onPressed, isNotNull);
  });
}
