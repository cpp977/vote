import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/navigation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NavigationService.intendedDestination = null;
  });

  tearDown(() {
    NavigationService.intendedDestination = null;
  });

  testWidgets('shows the default denial and hides refresh for a guest', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController(authenticated: false);
    await _pumpPage(tester, auth);

    expect(find.text('Not authorized'), findsOneWidget);
    expect(
      find.text('Your current role does not allow access to this area.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Refresh session'),
      findsNothing,
    );
    expect(
      find.widgetWithText(FilledButton, 'Back to questions'),
      findsOneWidget,
    );
  });

  testWidgets('uses a custom message and disables refresh while loading', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController(loading: true);
    await _pumpPage(tester, auth, message: 'Ask a super admin for access.');

    expect(find.text('Ask a super admin for access.'), findsOneWidget);
    expect(
      find.text('Your current role does not allow access to this area.'),
      findsNothing,
    );
    final OutlinedButton refresh = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Refresh session'),
    );
    expect(refresh.onPressed, isNull);

    auth.setLoading(false);
    await tester.pump();
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Refresh session'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('successful refresh reconciliation notifies the parent only', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController();
    int refreshedCalls = 0;
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(
      tester,
      auth,
      observer: observer,
      onRefreshed: () => refreshedCalls++,
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
    await tester.pumpAndSettle();

    expect(auth.refreshCalls, 1);
    expect(refreshedCalls, 1);
    expect(find.byType(NotAuthorizedPage), findsOneWidget);
    expect(observer.pushedRoutes, isEmpty);
    expect(observer.replacedRoutes, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('retryable and maintenance results show a retryable error', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController();
    int refreshedCalls = 0;
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(
      tester,
      auth,
      observer: observer,
      onRefreshed: () => refreshedCalls++,
    );

    for (final AuthRefreshResult result in <AuthRefreshResult>[
      AuthRefreshResult.retryable,
      AuthRefreshResult.maintenance,
    ]) {
      auth.result = result;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Server returned an error'), findsOneWidget);
      expect(refreshedCalls, 0);
      expect(observer.pushedRoutes, isEmpty);
      expect(observer.replacedRoutes, isEmpty);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Refresh session'),
            )
            .onPressed,
        isNotNull,
      );

      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .clearSnackBars();
      await tester.pumpAndSettle();
    }
    expect(auth.refreshCalls, 2);
  });

  testWidgets('invalid session clears the stack and opens login', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController()
      ..result = AuthRefreshResult.invalidSession;
    int refreshedCalls = 0;
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(
      tester,
      auth,
      observer: observer,
      onRefreshed: () => refreshedCalls++,
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
    await tester.pumpAndSettle();

    expect(find.byType(_LightweightRoute), findsOneWidget);
    expect(find.text('Login destination'), findsOneWidget);
    expect(find.byType(NotAuthorizedPage), findsNothing);
    expect(observer.pushedRoutes.last, '/login');
    expect(observer.removedRoutes, isNotEmpty);
    expect(refreshedCalls, 0);
  });

  testWidgets('locked refresh result replaces the page with account locked', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController()
      ..result = AuthRefreshResult.accountLocked;
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(tester, auth, observer: observer);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
    await tester.pumpAndSettle();

    expect(find.text('Locked destination'), findsOneWidget);
    expect(find.byType(NotAuthorizedPage), findsNothing);
    expect(observer.replacedRoutes, hasLength(1));
    expect(observer.replacedRoutes.single.newRoute, '/account-locked');
  });

  testWidgets('successful result still navigates when the account is locked', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController(accountLocked: true);
    int refreshedCalls = 0;
    await _pumpPage(tester, auth, onRefreshed: () => refreshedCalls++);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
    await tester.pumpAndSettle();

    expect(auth.result, AuthRefreshResult.success);
    expect(find.text('Locked destination'), findsOneWidget);
    expect(refreshedCalls, 0);
  });

  testWidgets('back to questions removes the denied route from the stack', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController();
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(tester, auth, observer: observer);

    await tester.tap(find.widgetWithText(FilledButton, 'Back to questions'));
    await tester.pumpAndSettle();

    expect(find.text('Questions destination'), findsOneWidget);
    expect(find.byType(NotAuthorizedPage), findsNothing);
    expect(observer.pushedRoutes.last, '/');
    expect(observer.removedRoutes, isNotEmpty);
    expect(auth.refreshCalls, 0);
  });

  testWidgets('a refresh completing after unmount has no UI side effects', (
    tester,
  ) async {
    final _FakeAuthController auth = _FakeAuthController();
    final Completer<AuthRefreshResult> pending = Completer<AuthRefreshResult>();
    auth.pendingResult = pending;
    int refreshedCalls = 0;
    final _RecordingNavigatorObserver observer = _RecordingNavigatorObserver();
    await _pumpPage(
      tester,
      auth,
      observer: observer,
      onRefreshed: () => refreshedCalls++,
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
    await tester.pump();
    expect(auth.refreshCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    pending.complete(AuthRefreshResult.success);
    await tester.pump();

    expect(refreshedCalls, 0);
    expect(observer.pushedRoutes, isEmpty);
    expect(observer.replacedRoutes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpPage(
  WidgetTester tester,
  _FakeAuthController auth, {
  String? message,
  VoidCallback? onRefreshed,
  _RecordingNavigatorObserver? observer,
}) async {
  final _RecordingNavigatorObserver navigationObserver =
      observer ?? _RecordingNavigatorObserver();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    auth.dispose();
  });

  await tester.pumpWidget(
    ChangeNotifierProvider<AuthController>.value(
      value: auth,
      child: MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        navigatorObservers: <NavigatorObserver>[navigationObserver],
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        initialRoute: '/denied',
        routes: <String, WidgetBuilder>{
          '/': (_) => const _LightweightRoute('Questions destination'),
          '/denied': (_) =>
              NotAuthorizedPage(message: message, onRefreshed: onRefreshed),
          '/login': (_) => const _LightweightRoute('Login destination'),
          '/account-locked': (_) =>
              const _LightweightRoute('Locked destination'),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Initial-route expansion pushes '/' before '/denied'; record only actions
  // performed by each test from this baseline onward.
  navigationObserver.pushedRoutes.clear();
  navigationObserver.removedRoutes.clear();
  navigationObserver.replacedRoutes.clear();
}

class _FakeAuthController extends AuthController {
  _FakeAuthController({
    this.authenticated = true,
    this.loading = false,
    this.accountLocked = false,
  });

  final bool authenticated;
  bool loading;
  bool accountLocked;
  AuthRefreshResult result = AuthRefreshResult.success;
  Completer<AuthRefreshResult>? pendingResult;
  int refreshCalls = 0;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isLoading => loading;

  @override
  bool get isAccountLocked => accountLocked;

  void setLoading(bool value) {
    loading = value;
    notifyListeners();
  }

  @override
  Future<AuthRefreshResult> refreshSessionWithStatus() async {
    refreshCalls++;
    final Completer<AuthRefreshResult>? pending = pendingResult;
    if (pending != null) return pending.future;
    return result;
  }
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  final List<String> pushedRoutes = <String>[];
  final List<Route<dynamic>> removedRoutes = <Route<dynamic>>[];
  final List<_Replacement> replacedRoutes = <_Replacement>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedRoutes.add(route.settings.name ?? '');
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    removedRoutes.add(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    replacedRoutes.add(
      _Replacement(newRoute?.settings.name ?? '', oldRoute?.settings.name),
    );
  }
}

class _Replacement {
  const _Replacement(this.newRoute, this.oldRoute);

  final String newRoute;
  final String? oldRoute;
}

class _LightweightRoute extends StatelessWidget {
  const _LightweightRoute(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}
