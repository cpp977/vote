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
import 'package:vote/controllers/question_cache_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/pages/account_locked_page.dart';
import 'package:vote/pages/admin_maintenance_page.dart';
import 'package:vote/pages/admin_submissions_page.dart';
import 'package:vote/pages/admin_users_page.dart';
import 'package:vote/pages/home_page.dart';
import 'package:vote/pages/home_shell.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/my_submissions_page.dart';
import 'package:vote/pages/not_authorized_page.dart';

const List<String> _adminRoutes = <String>['admin', 'users', 'maintenance'];
const List<String> _superAdminRoutes = <String>['users', 'maintenance'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  _testWidgets(
    'unknown routes show public questions and cache keys reload them',
    (tester, backend) async {
      final _Harness harness = await _pumpShell(
        tester,
        backend,
        initialRoute: 'not-a-destination',
        authenticated: false,
        role: null,
      );

      expect(find.byType(MyHomePage), findsOneWidget);
      expect(
        tester.widget<MyHomePage>(find.byType(MyHomePage)).key,
        const ValueKey<String>('public-questions-0'),
      );
      expect(backend.paths, <String>['/questions/restSearch']);

      backend.requests.clear();
      harness.cache.invalidate();
      await tester.pumpAndSettle();

      expect(
        tester.widget<MyHomePage>(find.byType(MyHomePage)).key,
        const ValueKey<String>('public-questions-1'),
      );
      expect(backend.paths, <String>['/questions/restSearch']);
    },
  );

  _testWidgets('drawer selections open personal and every allowed admin page', (
    tester,
    backend,
  ) async {
    await _pumpShell(tester, backend, role: UserRole.superAdmin);
    expect(find.byType(MyHomePage), findsOneWidget);

    backend.requests.clear();
    await _selectDestination(tester, 'My Submissions');
    expect(find.byType(MySubmissionsPage), findsOneWidget);
    expect(backend.paths, <String>[
      '/questions/mine',
      '/answer-submissions/mine',
    ]);

    backend.requests.clear();
    await _selectDestination(tester, 'Review Queue');
    expect(find.byType(AdminSubmissionsPage), findsOneWidget);
    expect(
      tester
          .widget<AdminSubmissionsPage>(find.byType(AdminSubmissionsPage))
          .initialTab,
      0,
    );
    expect(backend.paths, <String>[
      '/admin/questions/submissions',
      '/admin/answer-submissions',
    ]);

    backend.requests.clear();
    await _selectDestination(tester, 'Users');
    expect(find.byType(AdminUsersPage), findsOneWidget);
    expect(backend.paths, <String>['/admin/users']);

    backend.requests.clear();
    await _selectDestination(tester, 'Maintenance windows');
    expect(find.byType(AdminMaintenancePage), findsOneWidget);
    expect(backend.paths, <String>['/admin/maintenance']);

    backend.requests.clear();
    await _selectDestination(tester, 'Questions');
    expect(find.byType(MyHomePage), findsOneWidget);
    expect(backend.paths, <String>['/questions/restSearch-with-auth']);
  });

  _testWidgets('direct answers route selects the answer suggestion tab', (
    tester,
    backend,
  ) async {
    await _pumpShell(
      tester,
      backend,
      initialRoute: 'answers',
      role: UserRole.questionAdmin,
    );

    final AdminSubmissionsPage page = tester.widget<AdminSubmissionsPage>(
      find.byType(AdminSubmissionsPage),
    );
    expect(page.initialTab, 1);
    final BuildContext tabContext = tester.element(find.byType(TabBarView));
    expect(DefaultTabController.of(tabContext).index, 1);
    expect(backend.paths, <String>[
      '/admin/questions/submissions',
      '/admin/answer-submissions',
    ]);
  });

  _testWidgets(
    'changed initialRoute updates the selected body and answer tab',
    (tester, backend) async {
      final _Harness harness = await _pumpShell(
        tester,
        backend,
        role: UserRole.superAdmin,
      );
      expect(find.byType(MyHomePage), findsOneWidget);

      await harness.pump(tester, 'answers');
      expect(find.byType(MyHomePage), findsNothing);
      expect(find.byType(AdminSubmissionsPage), findsOneWidget);
      expect(
        tester
            .widget<AdminSubmissionsPage>(find.byType(AdminSubmissionsPage))
            .initialTab,
        1,
      );

      await harness.pump(tester, 'submissions');
      expect(find.byType(AdminSubmissionsPage), findsNothing);
      expect(find.byType(MySubmissionsPage), findsOneWidget);

      await harness.pump(tester, 'users');
      expect(find.byType(MySubmissionsPage), findsNothing);
      expect(find.byType(AdminUsersPage), findsOneWidget);
    },
  );

  for (final String route in _adminRoutes) {
    _testWidgets('guest direct $route shows login and sends no request', (
      tester,
      backend,
    ) async {
      await _pumpShell(
        tester,
        backend,
        initialRoute: route,
        authenticated: false,
        role: null,
      );

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(find.byType(AccountLockedPage), findsNothing);
      expect(backend.requests, isEmpty);
    });

    _testWidgets('regular user direct $route is denied without a request', (
      tester,
      backend,
    ) async {
      await _pumpShell(
        tester,
        backend,
        initialRoute: route,
        role: UserRole.user,
      );

      _expectDeniedWithoutRequests(backend);
    });
  }

  for (final String route in _superAdminRoutes) {
    _testWidgets('question admin direct $route remains super-admin only', (
      tester,
      backend,
    ) async {
      await _pumpShell(
        tester,
        backend,
        initialRoute: route,
        role: UserRole.questionAdmin,
      );

      _expectDeniedWithoutRequests(backend);
    });
  }

  _testWidgets('missing role fails closed on direct moderation entry', (
    tester,
    backend,
  ) async {
    await _pumpShell(tester, backend, initialRoute: 'admin', role: null);

    _expectDeniedWithoutRequests(backend);
  });

  _testWidgets('locked session wins over role and authentication guards', (
    tester,
    backend,
  ) async {
    await _pumpShell(
      tester,
      backend,
      initialRoute: 'maintenance',
      role: UserRole.superAdmin,
      accountLocked: true,
    );

    expect(find.byType(AccountLockedPage), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
    expect(find.byType(NotAuthorizedPage), findsNothing);
    expect(find.byType(AdminMaintenancePage), findsNothing);
    expect(backend.requests, isEmpty);
  });

  _testWidgets('public and personal destinations do not require admin role', (
    tester,
    backend,
  ) async {
    final _Harness harness = await _pumpShell(
      tester,
      backend,
      initialRoute: 'submissions',
      role: UserRole.user,
    );
    expect(find.byType(MySubmissionsPage), findsOneWidget);
    expect(find.byType(NotAuthorizedPage), findsNothing);

    await harness.pump(tester, 'questions');
    expect(find.byType(MyHomePage), findsOneWidget);
    expect(find.byType(NotAuthorizedPage), findsNothing);
  });
}

void _expectDeniedWithoutRequests(_FakeBackend backend) {
  expect(find.byType(NotAuthorizedPage), findsOneWidget);
  expect(find.byType(LoginPage), findsNothing);
  expect(find.byType(AccountLockedPage), findsNothing);
  expect(backend.requests, isEmpty);
}

/// Keeps services created by the real destination pages inside a mock zone.
void _testWidgets(
  String description,
  Future<void> Function(WidgetTester tester, _FakeBackend backend) body,
) {
  testWidgets(description, (WidgetTester tester) async {
    final _FakeBackend backend = _FakeBackend();
    final MockClient client = MockClient(backend.handle);
    try {
      await http.runWithClient(() => body(tester, backend), () => client);
    } finally {
      client.close();
    }
  });
}

Future<_Harness> _pumpShell(
  WidgetTester tester,
  _FakeBackend backend, {
  String initialRoute = 'questions',
  bool authenticated = true,
  UserRole? role = UserRole.user,
  bool accountLocked = false,
}) async {
  final _Harness harness = _Harness(
    authenticated: authenticated,
    role: role,
    accountLocked: accountLocked,
  );
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    harness.dispose();
    expect(backend.unexpectedRequests, isEmpty);
  });

  await harness.pump(tester, initialRoute);
  return harness;
}

Future<void> _selectDestination(WidgetTester tester, String label) async {
  tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
  await tester.pumpAndSettle();
  expect(find.byType(Drawer), findsOneWidget);

  await tester.tap(
    find.descendant(
      of: find.byType(Drawer),
      matching: find.widgetWithText(ListTile, label),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(Drawer), findsNothing);
}

class _Harness {
  _Harness({
    required bool authenticated,
    required UserRole? role,
    required bool accountLocked,
  }) : auth = _FakeAuthController(
         authenticated: authenticated,
         role: role,
         accountLocked: accountLocked,
       ) {
    configuration.registerAsAppConfiguration();
  }

  final _FakeAuthController auth;
  final ConfigurationController configuration = ConfigurationController(
    initialLocale: const Locale('en'),
  );
  final MaintenanceScheduleController schedule =
      MaintenanceScheduleController();
  final QuestionCacheController cache = QuestionCacheController();

  Future<void> pump(WidgetTester tester, String initialRoute) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<ConfigurationController>.value(
            value: configuration,
          ),
          ChangeNotifierProvider<MaintenanceScheduleController>.value(
            value: schedule,
          ),
          ChangeNotifierProvider<QuestionCacheController>.value(value: cache),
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
          home: HomeShell(initialRoute: initialRoute),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void dispose() {
    auth.dispose();
    configuration.dispose();
    schedule.dispose();
    cache.dispose();
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController({
    required this.authenticated,
    required this.role,
    required this.accountLocked,
  });

  final bool authenticated;
  @override
  final UserRole? role;
  final bool accountLocked;
  int sessionSyncCalls = 0;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isLoading => false;

  @override
  bool get isAccountLocked => accountLocked;

  @override
  String? get username => authenticated ? 'shell-tester' : null;

  @override
  bool get canModerateQuestions =>
      !accountLocked &&
      (role == UserRole.questionAdmin || role == UserRole.superAdmin);

  @override
  bool get isSuperAdmin => !accountLocked && role == UserRole.superAdmin;

  @override
  Future<bool> syncSessionFromStorage() async {
    sessionSyncCalls++;
    return authenticated && !accountLocked;
  }

  @override
  Future<void> reloadCategories(
    String languageCode, {
    String? accessToken,
  }) async {}
}

class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];
  final List<http.Request> unexpectedRequests = <http.Request>[];

  List<String> get paths => requests
      .map((http.Request request) => request.url.path)
      .toList(growable: false);

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final String path = request.url.path;
    final bool expected =
        (request.method == 'POST' &&
            (path == '/questions/restSearch' ||
                path == '/questions/restSearch-with-auth')) ||
        (request.method == 'GET' &&
            <String>{
              '/questions/mine',
              '/answer-submissions/mine',
              '/admin/questions/submissions',
              '/admin/answer-submissions',
              '/admin/users',
              '/admin/maintenance',
            }.contains(path));
    if (!expected) {
      unexpectedRequests.add(request);
      return http.Response('{"error":"unexpected request"}', 500);
    }
    return http.Response(
      '[]',
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}
