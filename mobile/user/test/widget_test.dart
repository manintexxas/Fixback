import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user/app/fixback_app.dart';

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
