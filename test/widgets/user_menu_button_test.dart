import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/services/navigation_service.dart';
import 'package:vote/widgets/user_menu_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UserMenuButton', () {
    testWidgets('offers a login to a guest', (tester) async {
      await _pumpMenu(tester, auth: _FakeAuthController(authenticated: false));

      await _openMenu(tester);

      expect(find.text('Login'), findsOneWidget);
      expect(find.text('My Details'), findsNothing);
      expect(find.text('Logout'), findsNothing);
    });

    testWidgets('navigates a guest to the login page', (tester) async {
      await _pumpMenu(tester, auth: _FakeAuthController(authenticated: false));

      await _openMenu(tester);
      await tester.tap(find.text('Login'));
      await tester.pumpAndSettle();

      expect(find.text('login page'), findsOneWidget);
    });

    testWidgets('shows the initial of the signed-in user', (tester) async {
      await _pumpMenu(tester, auth: _FakeAuthController(username: 'alice'));

      expect(find.text('A'), findsOneWidget);
    });

    testWidgets('falls back to a placeholder initial without a name', (
      tester,
    ) async {
      await _pumpMenu(tester, auth: _FakeAuthController());

      expect(find.text('U'), findsOneWidget);
    });

    testWidgets('lists the account actions of a signed-in user', (
      tester,
    ) async {
      await _pumpMenu(tester, auth: _FakeAuthController(username: 'alice'));

      await _openMenu(tester);

      expect(find.text('alice'), findsOneWidget);
      expect(find.text('My Details'), findsOneWidget);
      expect(find.text('Change User'), findsOneWidget);
      expect(find.text('Delete Account'), findsOneWidget);
      expect(find.text('Logout'), findsOneWidget);
      expect(find.text('Login'), findsNothing);
    });

    testWidgets('opens the account details', (tester) async {
      await _pumpMenu(tester, auth: _FakeAuthController(username: 'alice'));

      await _openMenu(tester);
      await tester.tap(find.text('My Details'));
      await tester.pumpAndSettle();

      expect(find.text('Account Details'), findsOneWidget);
    });

    testWidgets('logs the user out', (tester) async {
      final _FakeAuthController auth = _FakeAuthController(username: 'alice');
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();

      expect(auth.logouts, 1);
    });

    testWidgets('keeps the session when the switch is dismissed', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController(username: 'alice');
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Change User'));
      await tester.pumpAndSettle();
      expect(
        find.text('Do you want to switch to a different user account?'),
        findsOneWidget,
      );

      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();

      expect(auth.logouts, 0);
    });

    testWidgets('logs the user out to switch the account', (tester) async {
      final _FakeAuthController auth = _FakeAuthController(username: 'alice');
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Change User'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();

      expect(auth.logouts, 1);
      expect(find.text('login page'), findsOneWidget);
    });

    testWidgets('keeps the account when the deletion is dismissed', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController(username: 'alice');
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Are you sure you want to delete your account? This action cannot be undone.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(auth.deletions, 0);
    });

    testWidgets('deletes the account and returns to the login page', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController(username: 'alice');
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(auth.deletions, 1);
      expect(find.text('login page'), findsOneWidget);
    });

    testWidgets('stays signed in when the deletion fails', (tester) async {
      final _FakeAuthController auth = _FakeAuthController(
        username: 'alice',
        deleteResult: false,
      );
      await _pumpMenu(tester, auth: auth);

      await _openMenu(tester);
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(auth.deletions, 1);
      expect(find.text('login page'), findsNothing);
    });
  });
}

/// Pumps the menu button in a host with the routes it navigates to.
Future<void> _pumpMenu(
  WidgetTester tester, {
  required _FakeAuthController auth,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
      child: MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routes: {
          '/login': (context) => const Scaffold(body: Text('login page')),
        },
        home: const Scaffold(body: UserMenuButton()),
      ),
    ),
  );
}

/// Opens the popup menu of the button.
Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byType(UserMenuButton));
  await tester.pumpAndSettle();
}

/// [AuthController] recording the account actions the menu triggers.
class _FakeAuthController extends AuthController {
  _FakeAuthController({
    this.authenticated = true,
    String? username,
    this.deleteResult = true,
  }) : _initial = username;

  final bool authenticated;

  /// The initial the avatar shows, which is the first letter of the name.
  final String? _initial;

  final bool deleteResult;

  int logouts = 0;
  int deletions = 0;

  @override
  bool get isAuthenticated => authenticated;

  @override
  String? get username => _initial;

  @override
  Future<void> logout({bool showLoginPage = false}) async => logouts++;

  @override
  Future<bool> deleteAccount() async {
    deletions++;
    return deleteResult;
  }

  @override
  Future<bool> loadUserDetails() async => true;
}
