import 'package:flutter_test/flutter_test.dart';
import 'package:user/app/fixback_app.dart';

void main() {
  testWidgets('FIXBACK login page displays its main components', (
    tester,
  ) async {
    await tester.pumpWidget(const FixbackApp());

    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('FIXBACK'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('See an issue? Help make it better.'), findsOneWidget);

    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);

    expect(find.text('LOGIN'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('Guest'), findsOneWidget);

    expect(find.text('© 2026 FIXBACK'), findsOneWidget);
  });

  testWidgets('empty login fields display field-level errors', (tester) async {
    await tester.pumpWidget(const FixbackApp());

    await tester.pump(const Duration(milliseconds: 100));

    await tester.ensureVisible(find.text('LOGIN'));
    await tester.tap(find.text('LOGIN'));

    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Username is required.'), findsOneWidget);

    expect(find.text('Password is required.'), findsOneWidget);
  });
}
