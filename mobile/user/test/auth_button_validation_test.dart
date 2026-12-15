import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/auth/data/recovery_models.dart';
import 'package:user/features/auth/data/registration_models.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer1/forgot_account_layer1_content.dart';
import 'package:user/features/auth/presentation/flows/registration/layer1/registration_layer1_content.dart';
import 'package:user/features/auth/presentation/flows/registration/layer3/registration_layer3_content.dart';

void main() {
  testWidgets('registration Continue stays disabled until email format is valid', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: RegistrationLayer1Content(
                onBack: () {},
                onContinue: (_, __, ___, ____, _____) {},
                onForgotAccount: (_) {},
                onRequestTimeout: () {},
                checkEmailConflict: (_) async =>
                    const RegistrationEmailCheckResult.available(),
              ),
            ),
          ),
        ),
      ),
    );

    final button = find.byKey(
      const ValueKey('registration-continue-button'),
    );
    final email = find.byKey(const ValueKey('registration-email-input'));

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(email, 'not-an-email');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(email, 'valid@example.test');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('Forgot Account Continue stays disabled until email format is valid', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: ForgotAccountLayer1Content(
                onBack: () {},
                onContinue: (_, __, ___, ____, _____) {},
                onCreateAccount: (_) {},
                onRequestTimeout: () {},
                checkAccount: (_) async =>
                    const ForgotAccountCheckResult.accountFound(),
              ),
            ),
          ),
        ),
      ),
    );

    final button = find.byKey(
      const ValueKey('forgot-account-continue-button'),
    );
    final email = find.byKey(
      const ValueKey('forgot-account-email-input'),
    );

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(email, 'invalid-format');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(email, 'valid@example.test');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('Create Account stays disabled while input is incomplete or validation is pending', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: RegistrationLayer3Content(
                email: 'new@example.test',
                registrationGrant: 'rgr1_test-token',
                initialUsername: '',
                onUsernameChanged: (_) {},
                onChangeEmail: () {},
                onDiscard: () {},
                onSessionExpired: () {},
                onNotification: (_) {},
                cardAnchorKey: GlobalKey(),
                createAccount: ({
                  required email,
                  required registrationGrant,
                  required username,
                  required password,
                }) async {},
              ),
            ),
          ),
        ),
      ),
    );

    final button = find.byKey(
      const ValueKey('registration-create-account-button'),
    );
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    final username = find.byKey(
      const ValueKey('registration-username-input'),
    );
    await tester.enterText(username, 'testuser');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
  });
}
