import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/pages/reset_password_page.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/services/token_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('ResetPasswordPage', () {
    for (final String? token in <String?>[null, '']) {
      testWidgets(
        '${token == null ? 'null' : 'empty'} token explains the problem and returns to login',
        (WidgetTester tester) async {
          final _FakeAuthService service = _FakeAuthService();
          final _Harness harness = await _pumpPage(
            tester,
            token: token,
            service: service,
          );

          expect(
            find.text(
              'No reset token was found in the link. Please request a new password reset link.',
            ),
            findsOneWidget,
          );
          expect(find.byType(TextFormField), findsNothing);
          expect(service.calls, isEmpty);

          await tester.tap(find.widgetWithText(FilledButton, 'Back to Login'));
          await tester.pumpAndSettle();

          expect(find.text('Login page'), findsOneWidget);
          expect(find.byType(ResetPasswordPage), findsNothing);
          expect(harness.observer.pushedRoutes.last.settings.name, '/login');
          expect(harness.observer.removedRoutes, hasLength(1));
          expect(service.calls, isEmpty);
        },
      );
    }

    testWidgets('requires both password fields before calling the service', (
      WidgetTester tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService();
      await _pumpPage(tester, service: service);

      await _tapSubmit(tester);

      expect(find.text('Please enter your password'), findsOneWidget);
      expect(find.text('Please confirm your password'), findsOneWidget);
      expect(service.calls, isEmpty);
    });

    testWidgets('validates password length and confirmation matching', (
      WidgetTester tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService();
      await _pumpPage(tester, service: service);

      await _enterPasswords(tester, password: 'short', confirmation: 'short');
      await _tapSubmit(tester);

      expect(
        find.text('Password must be at least 8 characters'),
        findsOneWidget,
      );
      expect(find.text('Passwords do not match'), findsNothing);
      expect(service.calls, isEmpty);

      await _enterPasswords(
        tester,
        password: 'longenough',
        confirmation: 'different',
      );
      await _tapSubmit(tester);

      expect(find.text('Password must be at least 8 characters'), findsNothing);
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(service.calls, isEmpty);
    });

    testWidgets('password visibility controls toggle independently', (
      WidgetTester tester,
    ) async {
      await _pumpPage(tester);
      final Finder password = find.byType(TextField).at(0);
      final Finder confirmation = find.byType(TextField).at(1);

      expect(tester.widget<TextField>(password).obscureText, isTrue);
      expect(tester.widget<TextField>(confirmation).obscureText, isTrue);

      await tester.tap(find.byIcon(Icons.visibility_outlined).first);
      await tester.pump();

      expect(tester.widget<TextField>(password).obscureText, isFalse);
      expect(tester.widget<TextField>(confirmation).obscureText, isTrue);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pump();

      expect(tester.widget<TextField>(password).obscureText, isFalse);
      expect(tester.widget<TextField>(confirmation).obscureText, isFalse);
      expect(find.byIcon(Icons.visibility_off_outlined), findsNWidgets(2));

      await tester.tap(find.byIcon(Icons.visibility_off_outlined).first);
      await tester.pump();
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      expect(tester.widget<TextField>(confirmation).obscureText, isFalse);
    });

    testWidgets(
      'shows loading, resets successfully, and clears the stack for login',
      (WidgetTester tester) async {
        final _FakeAuthService service = _FakeAuthService();
        final Completer<void> resetGate = Completer<void>();
        service.resetGate = resetGate;
        addTearDown(() {
          if (!resetGate.isCompleted) resetGate.complete();
        });
        final _Harness harness = await _pumpPage(
          tester,
          service: service,
          showPreviousFirst: true,
        );

        await tester.tap(find.byKey(const Key('open-reset')));
        await tester.pumpAndSettle();
        await _enterPasswords(tester, password: 'newpassword123');
        final Finder submit = find.widgetWithText(FilledButton, 'Submit');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pump();

        expect(service.calls, hasLength(1));
        expect(service.calls.single.token, 'valid-token');
        expect(service.calls.single.password, 'newpassword123');
        expect(harness.auth.isLoading, isTrue);
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        resetGate.complete();
        await tester.pumpAndSettle();

        expect(harness.auth.isLoading, isFalse);
        expect(harness.auth.error, isNull);
        expect(harness.storage.clearAllCalls, 1);
        expect(
          find.text(
            'Your password has been reset. You can now sign in with your new password.',
          ),
          findsOneWidget,
        );
        expect(find.byType(TextFormField), findsNothing);
        expect(
          find.text('Login page'),
          findsNothing,
          reason: 'navigation is explicit',
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Back to Login'));
        await tester.pumpAndSettle();

        expect(find.text('Login page'), findsOneWidget);
        expect(find.text('Previous page'), findsNothing);
        expect(find.byType(ResetPasswordPage), findsNothing);
        expect(harness.observer.pushedRoutes.last.settings.name, '/login');
        expect(harness.observer.removedRoutes, hasLength(2));
        expect(
          harness.observer.removedRoutes.map(
            (Route<dynamic> route) => route.settings.name,
          ),
          containsAll(<String?>['/', '/reset']),
        );
      },
    );

    testWidgets('done action submits a valid form', (
      WidgetTester tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService();
      final _Harness harness = await _pumpPage(tester, service: service);
      await _enterPasswords(tester, password: 'newpassword123');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(service.calls, hasLength(1));
      expect(service.calls.single.token, 'valid-token');
      expect(service.calls.single.password, 'newpassword123');
      expect(harness.storage.clearAllCalls, 1);
      expect(
        find.textContaining('Your password has been reset.'),
        findsOneWidget,
      );
    });

    testWidgets('shows an API error and allows a successful retry', (
      WidgetTester tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService()
        ..resetError = const ApiException('Invalid or expired token', 400);
      final _Harness harness = await _pumpPage(tester, service: service);
      await _enterPasswords(tester, password: 'newpassword123');

      await _tapSubmit(tester);

      expect(find.text('Invalid or expired token'), findsOneWidget);
      expect(
        find.textContaining('Your password has been reset.'),
        findsNothing,
      );
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(harness.auth.error?.code, 'passwordResetTokenInvalid');
      expect(harness.auth.isLoading, isFalse);
      expect(harness.storage.clearAllCalls, 0);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit'))
            .onPressed,
        isNotNull,
      );

      service.resetError = null;
      await _tapSubmit(tester);

      expect(find.text('Invalid or expired token'), findsNothing);
      expect(
        find.textContaining('Your password has been reset.'),
        findsOneWidget,
      );
      expect(service.calls, hasLength(2));
      expect(harness.storage.clearAllCalls, 1);
      expect(harness.auth.error, isNull);
    });

    testWidgets('shows a localized message for a network failure', (
      WidgetTester tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService()
        ..resetError = const SocketException('offline');
      final _Harness harness = await _pumpPage(tester, service: service);
      await _enterPasswords(tester, password: 'newpassword123');

      await _tapSubmit(tester);

      expect(find.text('No internet connection'), findsOneWidget);
      expect(find.textContaining('SocketException'), findsNothing);
      expect(
        find.textContaining('Your password has been reset.'),
        findsNothing,
      );
      expect(harness.auth.error?.code, 'connectionFailed');
      expect(harness.auth.isLoading, isFalse);
      expect(harness.storage.clearAllCalls, 0);
      expect(service.calls, hasLength(1));
    });
  });
}

Future<_Harness> _pumpPage(
  WidgetTester tester, {
  String? token = 'valid-token',
  _FakeAuthService? service,
  bool showPreviousFirst = false,
}) async {
  final _FakeAuthService authService = service ?? _FakeAuthService();
  final _FakeTokenStorage storage = _FakeTokenStorage();
  final AuthController auth = AuthController(
    authService: authService,
    tokenStorage: storage,
  );
  final ConfigurationController configuration = ConfigurationController();
  final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
  final _Harness harness = _Harness(auth, authService, storage, observer);

  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    // Dispose the page's text controllers before disposing provider values.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    auth.dispose();
    configuration.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ConfigurationController>.value(
          value: configuration,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: <NavigatorObserver>[observer],
        home: showPreviousFirst
            ? const _PreviousPage()
            : ResetPasswordPage(token: token),
        routes: <String, WidgetBuilder>{
          '/reset': (BuildContext _) => ResetPasswordPage(token: token),
          '/login': (BuildContext _) => const _LoginPage(),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _enterPasswords(
  WidgetTester tester, {
  required String password,
  String? confirmation,
}) async {
  await tester.enterText(find.byType(TextFormField).at(0), password);
  await tester.enterText(
    find.byType(TextFormField).at(1),
    confirmation ?? password,
  );
}

Future<void> _tapSubmit(WidgetTester tester) async {
  final Finder submit = find.widgetWithText(FilledButton, 'Submit');
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

class _Harness {
  const _Harness(this.auth, this.service, this.storage, this.observer);

  final AuthController auth;
  final _FakeAuthService service;
  final _FakeTokenStorage storage;
  final _RecordingNavigatorObserver observer;
}

class _FakeAuthService extends AuthService {
  final List<_ResetCall> calls = <_ResetCall>[];
  Object? resetError;
  Completer<void>? resetGate;

  @override
  Future<void> resetPassword(String token, String password) async {
    calls.add(_ResetCall(token, password));
    final Completer<void>? gate = resetGate;
    if (gate != null) await gate.future;
    final Object? error = resetError;
    if (error != null) throw error;
  }
}

class _FakeTokenStorage extends TokenStorage {
  int clearAllCalls = 0;

  @override
  Future<void> clearAll() async {
    clearAllCalls++;
  }
}

class _ResetCall {
  const _ResetCall(this.token, this.password);

  final String token;
  final String password;
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushedRoutes = <Route<dynamic>>[];
  final List<Route<dynamic>> removedRoutes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedRoutes.add(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    removedRoutes.add(route);
  }
}

class _PreviousPage extends StatelessWidget {
  const _PreviousPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Previous page'),
            TextButton(
              key: const Key('open-reset'),
              onPressed: () => Navigator.of(context).pushNamed('/reset'),
              child: const Text('Open reset'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoginPage extends StatelessWidget {
  const _LoginPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('Login page')));
  }
}
