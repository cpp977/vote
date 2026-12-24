import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/pages/account_locked_page.dart';
import 'package:vote/pages/admin_route_guard.dart';
import 'package:vote/pages/home_shell.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/navigation_service.dart';

const List<AdminArea> _moderationAreas = <AdminArea>[
  AdminArea.moderation,
  AdminArea.questionModeration,
  AdminArea.answerModeration,
];

const List<AdminArea> _superAdminAreas = <AdminArea>[
  AdminArea.users,
  AdminArea.maintenance,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    NavigationService.intendedDestination = null;
  });

  tearDown(() {
    NavigationService.intendedDestination = null;
  });

  group('AdminRouteGuard', () {
    for (final AdminArea area in AdminArea.values) {
      testWidgets('no session shows login and preserves ${area.routeName}', (
        tester,
      ) async {
        final _FakeBackend backend = await _pumpGuard(
          tester,
          area: area,
          authenticated: false,
        );

        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.byType(HomeShell), findsNothing);
        expect(find.byType(NotAuthorizedPage), findsNothing);
        expect(NavigationService.intendedDestination, area.routeName);
        expect(backend.requests, isEmpty);
      });

      testWidgets('regular user is denied ${area.routeName}', (tester) async {
        final _FakeBackend backend = await _pumpGuard(
          tester,
          area: area,
          role: UserRole.user,
        );

        _expectDenied();
        expect(backend.requests, isEmpty);
      });

      testWidgets('missing role is denied ${area.routeName}', (tester) async {
        final _FakeBackend backend = await _pumpGuard(
          tester,
          area: area,
          role: null,
        );

        _expectDenied();
        expect(backend.requests, isEmpty);
      });
    }

    testWidgets('inactive session shows the locked page before authorization', (
      tester,
    ) async {
      final _FakeBackend backend = await _pumpGuard(
        tester,
        area: AdminArea.users,
        role: UserRole.superAdmin,
        accountLocked: true,
      );

      expect(find.byType(AccountLockedPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(find.byType(HomeShell), findsNothing);
      expect(NavigationService.intendedDestination, isNull);
      expect(backend.requests, isEmpty);
    });

    for (final AdminArea area in _superAdminAreas) {
      testWidgets('question_admin is denied ${area.routeName}', (tester) async {
        final _FakeBackend backend = await _pumpGuard(
          tester,
          area: area,
          role: UserRole.questionAdmin,
        );

        _expectDenied();
        expect(backend.requests, isEmpty);
      });

      testWidgets('super_admin can open ${area.routeName}', (tester) async {
        await _expectAllowed(tester, area: area, role: UserRole.superAdmin);
      });
    }

    for (final AdminArea area in _moderationAreas) {
      for (final UserRole role in <UserRole>[
        UserRole.questionAdmin,
        UserRole.superAdmin,
      ]) {
        testWidgets('${role.wireName} can open ${area.routeName}', (
          tester,
        ) async {
          await _expectAllowed(tester, area: area, role: role);
        });
      }
    }
  });

  test('consumeIntendedDestination returns the destination only once', () {
    NavigationService.intendedDestination = '/admin/users';

    expect(NavigationService.consumeIntendedDestination(), '/admin/users');
    expect(NavigationService.intendedDestination, isNull);
    expect(NavigationService.consumeIntendedDestination(), isNull);
  });
}

void _expectDenied() {
  expect(find.byType(NotAuthorizedPage), findsOneWidget);
  expect(find.byType(LoginPage), findsNothing);
  expect(find.byType(AccountLockedPage), findsNothing);
  expect(find.byType(HomeShell), findsNothing);
  expect(NavigationService.intendedDestination, isNull);
}

Future<void> _expectAllowed(
  WidgetTester tester, {
  required AdminArea area,
  required UserRole role,
}) async {
  final _FakeBackend backend = await _pumpGuard(tester, area: area, role: role);

  expect(find.byType(HomeShell), findsOneWidget);
  expect(
    tester.widget<HomeShell>(find.byType(HomeShell)).initialRoute,
    area.homeRoute,
  );
  expect(find.byType(LoginPage), findsNothing);
  expect(find.byType(AccountLockedPage), findsNothing);
  expect(find.byType(NotAuthorizedPage), findsNothing);

  // These requests are answered by the zone-scoped MockClient, never by the
  // real backend. They also prove that the allowed shell reached its page.
  expect(
    backend.requests.map((http.Request request) => request.url.path).toList(),
    _expectedInitialRequests(area),
  );
  expect(
    backend.requests.every((http.Request request) => request.method == 'GET'),
    isTrue,
  );
}

List<String> _expectedInitialRequests(AdminArea area) {
  return switch (area) {
    AdminArea.moderation ||
    AdminArea.questionModeration ||
    AdminArea.answerModeration => <String>[
      '/admin/questions/submissions',
      '/admin/answer-submissions',
    ],
    AdminArea.users => <String>['/admin/users'],
    AdminArea.maintenance => <String>['/admin/maintenance'],
  };
}

Future<_FakeBackend> _pumpGuard(
  WidgetTester tester, {
  required AdminArea area,
  UserRole? role,
  bool authenticated = true,
  bool accountLocked = false,
}) async {
  late final _FakeBackend backend;

  await _runWithFakeBackend((_FakeBackend fakeBackend) async {
    backend = fakeBackend;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(
            value: _FakeAuthController(
              role: role,
              authenticated: authenticated,
              accountLocked: accountLocked,
            ),
          ),
          ChangeNotifierProvider<ConfigurationController>.value(
            value: ConfigurationController(),
          ),
          ChangeNotifierProvider<MaintenanceScheduleController>.value(
            value: MaintenanceScheduleController(),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(0.5)),
            child: child!,
          ),
          home: AdminRouteGuard(area: area),
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  return backend;
}

/// Runs the complete pump in a zone whose `http.Client()` factories are mocks.
/// AdminRouteGuard has no content-builder injection, so this lets the allowed
/// tests exercise the real HomeShell without production changes or network I/O.
Future<void> _runWithFakeBackend(
  Future<void> Function(_FakeBackend backend) body,
) {
  final _FakeBackend backend = _FakeBackend();
  return http.runWithClient(
    () => body(backend),
    () => MockClient(backend.handle),
  );
}

class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    return http.Response(
      '[]',
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

/// Lightweight session double; no authentication or token method is called.
class _FakeAuthController extends AuthController {
  _FakeAuthController({
    required this.role,
    required this.authenticated,
    required this.accountLocked,
  });

  @override
  final UserRole? role;
  final bool authenticated;
  final bool accountLocked;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isLoading => false;

  @override
  bool get isAccountLocked => accountLocked;

  @override
  String? get username => 'tester';

  @override
  bool get canModerateQuestions =>
      role == UserRole.questionAdmin || role == UserRole.superAdmin;

  @override
  bool get isSuperAdmin => role == UserRole.superAdmin;

  @override
  Future<bool> syncSessionFromStorage() async => authenticated;
}
