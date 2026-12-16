import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/floating_navigation_dock.dart';
import 'package:user/app/fixback_app.dart';
import 'package:user/features/auth/data/recovery_models.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer3/forgot_account_layer3_content.dart';
import 'package:user/features/profile/presentation/pages/settings_page.dart';
import 'package:user/features/profile/presentation/models/profile_location_cooldown.dart';
import 'package:user/features/profile/data/indonesia_region_repository.dart';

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

      // Cooldown information is rendered inside the expanded username section.
      await tester.tap(find.text('Change Username'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('forgot-account-username-cooldown')),
        findsOneWidget,
      );

      // Expanding the first accordion can move the second one below the
      // viewport. Scroll it into view before tapping.
      final changePassword = find.text('Change Password');
      await tester.ensureVisible(changePassword);
      await tester.pumpAndSettle();
      await tester.tap(changePassword);
      await tester.pumpAndSettle();

      final newPassword = find.byKey(
        const ValueKey('forgot-account-new-password-input'),
      );
      await tester.ensureVisible(newPassword);
      await tester.pumpAndSettle();
      await tester.enterText(newPassword, 'StrongPassword123!');

      final confirmPassword = find.byKey(
        const ValueKey('forgot-account-confirm-password-input'),
      );
      await tester.ensureVisible(confirmPassword);
      await tester.pumpAndSettle();
      await tester.enterText(confirmPassword, 'StrongPassword123!');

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

  testWidgets('Settings renders the MVP categories and independent fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async => false,
          onThemeModeChanged: (_) async {},
          onManageLocationPermission: () async => const AuthNotificationData(
            title: 'Location access allowed',
            message: 'Foreground access is available.',
            tone: AuthNotificationTone.success,
          ),
          onManageCameraPermission: () async => const AuthNotificationData(
            title: 'Camera settings opened',
            message: 'Review camera access in settings.',
          ),
          onManagePhotosPermission: () async => const AuthNotificationData(
            title: 'Photos settings opened',
            message: 'Review photo access in settings.',
          ),
        ),
      ),
    );

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('PERMISSIONS'), findsOneWidget);
    expect(find.text('SESSION'), findsOneWidget);

    expect(
      find.byKey(const ValueKey('settings-theme-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-change-username-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-change-password-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-set-location-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings-device-location-field')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('settings-camera-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-photos-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-logout-field')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-close-button')),
      findsOneWidget,
    );
  });

  testWidgets('Settings theme selector reports the selected appearance', (
    tester,
  ) async {
    ThemeMode? selectedMode;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async => false,
          themeMode: ThemeMode.light,
          onThemeModeChanged: (mode) async {
            selectedMode = mode;
          },
        ),
      ),
    );

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(selectedMode, ThemeMode.dark);
    final selector = tester.widget<SegmentedButton<ThemeMode>>(
      find.byKey(const ValueKey('settings-theme-selector')),
    );
    expect(selector.selected, {ThemeMode.dark});
  });

  testWidgets('Settings permission actions delegate to platform handlers', (
    tester,
  ) async {
    var locationRequests = 0;
    var cameraSettingsRequests = 0;
    var photoSettingsRequests = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async => false,
          onManageLocationPermission: () async {
            locationRequests++;
            return const AuthNotificationData(
              title: 'Location access allowed',
              message: 'Foreground access is available.',
              tone: AuthNotificationTone.success,
            );
          },
          onManageCameraPermission: () async {
            cameraSettingsRequests++;
            return const AuthNotificationData(
              title: 'Camera settings opened',
              message: 'Review camera access in settings.',
            );
          },
          onManagePhotosPermission: () async {
            photoSettingsRequests++;
            return const AuthNotificationData(
              title: 'Photos settings opened',
              message: 'Review photo access in settings.',
            );
          },
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('settings-location-manage')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings-camera-manage')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('settings-photos-manage')),
    );
    await tester.pumpAndSettle();

    expect(locationRequests, 1);
    expect(cameraSettingsRequests, 1);
    expect(photoSettingsRequests, 1);
    expect(find.text('Location access allowed'), findsOneWidget);
  });

  testWidgets('Settings location uses province and dependent city autocomplete', (
    tester,
  ) async {
    var savedLocation = '';

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async => false,
          currentLocation: 'Jakarta Timur, DKI Jakarta',
          loadProvinces: () async => const [
            IndonesiaRegion(id: '32', name: 'Jawa Barat'),
          ],
          loadRegencies: (provinceId) async => const [
            IndonesiaRegion(id: '32.73', name: 'Kota Bandung'),
          ],
          onSetLocation: (label) async {
            savedLocation = label;
            return ProfileLocationUpdateResult(
              changed: true,
              locationLabel: label,
              cooldown: ProfileLocationCooldown(
                serverNow: DateTime.utc(2026, 12, 17),
                lastChangedAt: DateTime.utc(2026, 12, 17),
                nextAvailableAt: DateTime.utc(2026, 12, 31),
                canChange: false,
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('settings-set-location-button')));
    await tester.pumpAndSettle();

    expect(find.text('Set Location'), findsNWidgets(2));
    final province = find.byKey(const ValueKey('settings-province-input'));
    await tester.enterText(province, 'Jawa Barat');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jawa Barat').last);
    await tester.pumpAndSettle();

    final regency = find.byKey(const ValueKey('settings-regency-input'));
    await tester.enterText(regency, 'Kota Bandung');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kota Bandung').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-location-save-change')));
    await tester.pumpAndSettle();

    expect(savedLocation, 'Kota Bandung, Jawa Barat');
    expect(find.text('Location updated'), findsOneWidget);
  });

  testWidgets('Settings logout uses the Auth popup before ending the session', (
    tester,
  ) async {
    var logoutTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async {
            logoutTapCount++;
            return false;
          },
        ),
      ),
    );

    final logoutButton = find.byKey(
      const ValueKey('settings-logout-button'),
    );
    expect(logoutButton, findsOneWidget);
    expect(tester.widget<FilledButton>(logoutButton).onPressed, isNotNull);

    await tester.tap(logoutButton);
    await tester.pumpAndSettle();

    expect(find.text('Log Out?'), findsOneWidget);
    expect(logoutTapCount, 0);
    await tester.tap(find.text('LOG OUT').last);
    await tester.pumpAndSettle();

    expect(logoutTapCount, 1);
    expect(find.text('Log out failed'), findsOneWidget);
    expect(tester.widget<FilledButton>(logoutButton).onPressed, isNotNull);
  });

  testWidgets('Settings close action returns to the previous page', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: const Center(child: Text('Profile screen')),
            floatingActionButton: FloatingActionButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsPage(
                      onLogoutTap: () async => false,
                    ),
                  ),
                );
              },
              child: const Icon(Icons.settings_outlined),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('settings-close-button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Profile screen'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('Settings closes after a successful logout', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: const Center(child: Text('Authenticated Profile')),
          floatingActionButton: Builder(
            builder: (context) => FloatingActionButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsPage(
                      onLogoutTap: () async => true,
                    ),
                  ),
                );
              },
              child: const Icon(Icons.settings_outlined),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    final logoutButton = find.byKey(
      const ValueKey('settings-logout-button'),
    );
    await tester.ensureVisible(logoutButton);
    await tester.pumpAndSettle();
    await tester.tap(logoutButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('LOG OUT').last);
    await tester.pumpAndSettle();

    expect(find.text('Authenticated Profile'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('floating navigation dock stays compact and shows five tabs', (
    tester,
  ) async {
    var selectedIndex = 0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: Colors.transparent),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: StatefulBuilder(
                  builder: (context, setState) => FloatingNavigationDock(
                    selectedIndex: selectedIndex,
                    onDestinationSelected: (index) {
                      setState(() => selectedIndex = index);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final dockSize = tester.getSize(
      find.byKey(const ValueKey('floating-navigation-dock')),
    );
    expect(dockSize.height, FloatingNavigationDock.height);
    expect(find.byTooltip('Home'), findsOneWidget);
    expect(find.byTooltip('Activity'), findsOneWidget);
    expect(find.byTooltip('Maps'), findsOneWidget);
    expect(find.byTooltip('Message'), findsOneWidget);
    expect(find.byTooltip('Profile'), findsOneWidget);

    await tester.tap(find.byTooltip('Maps'));
    await tester.pumpAndSettle();
    expect(selectedIndex, 2);
  });

  testWidgets('Settings username stretch modal reuses Auth field and Save Change button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: SettingsPage(
          onLogoutTap: () async => false,
          currentUsername: 'endruw',
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('settings-change-username-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-username-input')), findsOneWidget);
    expect(find.text('Choose Username'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-username-save-change')), findsOneWidget);
    expect(find.text('Credential update is not connected to the authenticated account service yet.'), findsOneWidget);
  });

}
