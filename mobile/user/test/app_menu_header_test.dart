import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';

Future<void> _expectHeaderHeight(
  WidgetTester tester,
  Widget page,
  String headerKey,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FixbackTheme.light,
      home: Scaffold(body: page),
    ),
  );
  await tester.pumpAndSettle();

  expect(
    tester
        .getSize(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.key == ValueKey<String>(headerKey),
          ),
        )
        .height,
    AppMenuHeader.height,
  );
}

void main() {
  testWidgets('Home, Activity, Message and Profile headers are 64px', (
    tester,
  ) async {
    await _expectHeaderHeight(tester, const HomePage(), 'home-header');
    await _expectHeaderHeight(tester, const ActivityPage(), 'activity-header');
    await _expectHeaderHeight(tester, const MessagePage(), 'message-header');
    await _expectHeaderHeight(tester, const ProfilePage(username: 'header_test'), 'profile-header');
  });

  testWidgets('Shared header supports transparent and borderless variants', (
    tester,
  ) async {
    const headerKey = ValueKey('transparent-app-menu-header');

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: AppMenuHeader(
            key: headerKey,
            backgroundColor: Colors.transparent,
            showBottomBorder: false,
            child: const SizedBox(width: 8, height: 8),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = tester.widget<Container>(
      find.byWidgetPredicate(
        (widget) => widget is Container && widget.key == headerKey,
      ),
    );
    final decoration = header.decoration as BoxDecoration;

    expect(decoration.color, Colors.transparent);
    expect(decoration.border, isNull);
    expect(
      tester
          .getSize(
            find.byWidgetPredicate(
              (widget) => widget is Container && widget.key == headerKey,
            ),
          )
          .height,
      64,
    );
  });
}
