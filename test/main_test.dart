import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/controllers/maintenance_controller.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/controllers/question_cache_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/main.dart';
import 'package:vote/pages/account_locked_page.dart';
import 'package:vote/pages/home_shell.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/maintenance_screen.dart';
import 'package:vote/services/navigation_service.dart';
import 'package:vote/services/tutorial_controller.dart';
import 'package:vote/widgets/intro_carousel.dart';

const MethodChannel _appLinksMessages = MethodChannel(
  'com.llfbandit.app_links/messages',
);
const MethodChannel _appLinksEvents = MethodChannel(
  'com.llfbandit.app_links/events',
);
const MethodChannel _launcherIcons = MethodChannel(
  'com.dev.vote/launcher_icons',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
    MaintenanceController.resetMaintenanceTracker();
    NavigationService.intendedDestination = null;
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      _appLinksMessages,
      (MethodCall call) async => null,
    );
    messenger.setMockMethodCallHandler(
      _appLinksEvents,
      (MethodCall call) async => null,
    );
    messenger.setMockMethodCallHandler(
      _launcherIcons,
      (MethodCall call) async => null,
    );
  });

  tearDown(() {
    ConfigurationController.resetAppConfiguration();
    MaintenanceController.resetMaintenanceTracker();
    NavigationService.intendedDestination = null;
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_appLinksMessages, null);
    messenger.setMockMethodCallHandler(_appLinksEvents, null);
    messenger.setMockMethodCallHandler(_launcherIcons, null);
  });

  _testWidgets(
    'MyApp creates all providers and applies live theme configuration',
    (tester, backend) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'tutorial_completed': true,
        'tutorial_revision': TutorialController.currentRevision,
        'theme_mode': 'dark',
        'theme_seed_color': Colors.blue.toARGB32(),
        'locale': 'en',
      });
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );

      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(backend.unexpectedRequests, isEmpty);
      });

      expect(find.byType(TutorialGate), findsOneWidget);
      expect(find.byType(AuthGate), findsOneWidget);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(IntroCarousel), findsNothing);

      final MaterialApp app = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(app.title, 'Vote4It');
      expect(app.navigatorKey, same(NavigationService.navigatorKey));
      expect(app.themeMode, ThemeMode.dark);
      expect(app.locale, const Locale('en'));
      expect(app.theme?.colorScheme.brightness, Brightness.light);
      expect(app.darkTheme?.colorScheme.brightness, Brightness.dark);
      expect(
        app.routes!.keys,
        containsAll(<String>{
          '/login',
          '/forgot-password',
          '/account-locked',
          '/admin',
          '/admin/questions',
          '/admin/answer-submissions',
          '/admin/users',
          '/admin/maintenance',
          '/intro',
        }),
      );
      expect(
        _systemBarStyle(tester).systemNavigationBarIconBrightness,
        Brightness.light,
      );

      final BuildContext context = tester.element(find.byType(TutorialGate));
      final MaintenanceController maintenance =
          Provider.of<MaintenanceController>(context, listen: false);
      final AuthController auth = Provider.of<AuthController>(
        context,
        listen: false,
      );
      final ConfigurationController configuration =
          Provider.of<ConfigurationController>(context, listen: false);
      final TutorialController tutorial = Provider.of<TutorialController>(
        context,
        listen: false,
      );
      final QuestionCacheController cache =
          Provider.of<QuestionCacheController>(context, listen: false);
      final MaintenanceScheduleController schedule =
          Provider.of<MaintenanceScheduleController>(context, listen: false);

      expect(auth.maintenanceController, same(maintenance));
      expect(auth.isLoading, isFalse);
      expect(MaintenanceController.registered, same(maintenance));
      expect(maintenance.nextAttemptAt, isNotNull);
      expect(configuration.locale, const Locale('en'));
      expect(ConfigurationController.currentLanguageCode, 'en');
      expect(tutorial.isInitialized, isTrue);
      expect(tutorial.shouldShowTutorial, isFalse);
      expect(cache.revision, 0);
      expect(schedule.isLoading, isFalse);
      expect(backend.paths, contains('/maintenance/schedule'));
      expect(backend.paths, contains('/countries'));
      expect(backend.paths, contains('/regions'));
      expect(backend.paths, contains('/categories/lang/en'));

      await configuration.setThemeMode(ThemeMode.light);
      await tester.pump();
      expect(
        _systemBarStyle(tester).systemNavigationBarIconBrightness,
        Brightness.dark,
      );

      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      await configuration.setThemeMode(ThemeMode.system);
      await tester.pump();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
      );
      expect(
        _systemBarStyle(tester).systemNavigationBarIconBrightness,
        Brightness.light,
      );

      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.light;
      await tester.pump();
      expect(
        _systemBarStyle(tester).systemNavigationBarIconBrightness,
        Brightness.dark,
      );
    },
  );

  _testWidgets(
    'tutorial gate waits, resumes at unseen revision, then completes',
    (tester, backend) async {
      final _FakeAuthController auth = _FakeAuthController(showLogin: true);
      final _FakeTutorialController tutorial = _FakeTutorialController(
        initialized: false,
        tutorialVisible: true,
        revision: 0,
      );
      final _GateHarness harness = await _pumpGate(
        tester,
        auth: auth,
        tutorial: tutorial,
        home: const TutorialGate(),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(IntroCarousel), findsNothing);
      expect(find.byType(AuthGate), findsNothing);

      tutorial.initialize(seenRevision: 1);
      await tester.pumpAndSettle();

      final IntroCarousel carousel = tester.widget<IntroCarousel>(
        find.byType(IntroCarousel),
      );
      final BuildContext context = tester.element(find.byType(IntroCarousel));
      final int expectedPage = IntroCarousel.startPageForSeenRevision(
        AppLocalizations.of(context),
        1,
      );
      expect(expectedPage, 4);
      expect(carousel.initialPage, expectedPage);
      expect(find.byType(AuthGate), findsNothing);

      await tester.tap(find.widgetWithText(TextButton, 'Skip'));
      await tester.pumpAndSettle();

      expect(tutorial.completeCalls, 1);
      expect(tutorial.shouldShowTutorial, isFalse);
      expect(tutorial.seenRevision, TutorialController.currentRevision);
      expect(find.byType(IntroCarousel), findsNothing);
      expect(find.byType(AuthGate), findsOneWidget);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(harness.auth, same(auth));
      expect(backend.requests, isEmpty);
    },
  );

  _testWidgets(
    'auth gate follows loading, lock, session, and login transitions',
    (tester, backend) async {
      final _FakeAuthController auth = _FakeAuthController(
        authenticated: true,
        loading: true,
        accountLocked: true,
      );
      await _pumpGate(tester, auth: auth, home: const AuthGate());

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(AccountLockedPage), findsNothing);

      auth.update(loading: false);
      await tester.pump();
      expect(find.byType(AccountLockedPage), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);

      auth.update(accountLocked: false);
      await tester.pumpAndSettle();
      expect(find.byType(AccountLockedPage), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(backend.paths.last, '/questions/restSearch-with-auth');

      auth.update(authenticated: false, showLoginPage: true);
      await tester.pump();
      expect(find.byType(HomeShell), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);

      auth.update(showLoginPage: false);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(backend.paths.last, '/questions/restSearch');

      auth.update(loading: true, accountLocked: true);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(AccountLockedPage), findsNothing);
      expect(find.byType(HomeShell), findsNothing);
    },
  );

  _testWidgets('maintenance gate reacts to active and restored transitions', (
    tester,
    backend,
  ) async {
    final _FakeMaintenanceController maintenance = _FakeMaintenanceController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      maintenance.dispose();
      expect(backend.requests, isEmpty);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<MaintenanceController>.value(
        value: maintenance,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) =>
              MaintenanceGate(child: child),
          home: const Scaffold(body: Center(child: Text('Available content'))),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Available content'), findsOneWidget);
    expect(find.byType(MaintenanceScreen), findsNothing);

    maintenance.setActive(true);
    await tester.pump();
    expect(find.byType(MaintenanceScreen), findsOneWidget);
    expect(find.text('Available content'), findsNothing);

    maintenance.setActive(false);
    await tester.pump();
    expect(find.byType(MaintenanceScreen), findsNothing);
    expect(find.text('Available content'), findsOneWidget);
  });
}

SystemUiOverlayStyle _systemBarStyle(WidgetTester tester) {
  final Finder region = find.byWidgetPredicate(
    (Widget widget) =>
        widget is AnnotatedRegion<SystemUiOverlayStyle> &&
        widget.value.systemNavigationBarContrastEnforced == true,
  );
  expect(region, findsOneWidget);
  return tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(region).value;
}

/// Runs each test with a client factory that cannot reach the real backend.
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

Future<_GateHarness> _pumpGate(
  WidgetTester tester, {
  required _FakeAuthController auth,
  required Widget home,
  _FakeTutorialController? tutorial,
}) async {
  final _GateHarness harness = _GateHarness(
    auth: auth,
    tutorial: tutorial ?? _FakeTutorialController(initialized: true),
  );
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    harness.dispose();
  });

  await tester.pumpWidget(harness.wrap(home));
  await tester.pump();
  return harness;
}

class _GateHarness {
  _GateHarness({required this.auth, required this.tutorial}) {
    configuration.registerAsAppConfiguration();
  }

  final _FakeAuthController auth;
  final _FakeTutorialController tutorial;
  final ConfigurationController configuration = ConfigurationController(
    initialLocale: const Locale('en'),
  );
  final MaintenanceScheduleController schedule =
      MaintenanceScheduleController();
  final QuestionCacheController cache = QuestionCacheController();

  Widget wrap(Widget home) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ConfigurationController>.value(
          value: configuration,
        ),
        ChangeNotifierProvider<TutorialController>.value(value: tutorial),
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
        home: home,
      ),
    );
  }

  void dispose() {
    auth.dispose();
    tutorial.dispose();
    configuration.dispose();
    schedule.dispose();
    cache.dispose();
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController({
    this.authenticated = false,
    this.loading = false,
    this.accountLocked = false,
    this.showLogin = false,
  });

  bool authenticated;
  bool loading;
  bool accountLocked;
  bool showLogin;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isLoading => loading;

  @override
  bool get isAccountLocked => accountLocked;

  @override
  bool get showLoginPage => showLogin;

  @override
  String? get username => authenticated ? 'gate-tester' : null;

  @override
  bool get canModerateQuestions => false;

  @override
  bool get isSuperAdmin => false;

  void update({
    bool? authenticated,
    bool? loading,
    bool? accountLocked,
    bool? showLoginPage,
  }) {
    if (authenticated != null) this.authenticated = authenticated;
    if (loading != null) this.loading = loading;
    if (accountLocked != null) this.accountLocked = accountLocked;
    if (showLoginPage != null) showLogin = showLoginPage;
    notifyListeners();
  }

  @override
  Future<void> reloadCategories(
    String languageCode, {
    String? accessToken,
  }) async {}

  @override
  Future<bool> syncSessionFromStorage() async => authenticated;
}

class _FakeTutorialController extends TutorialController {
  _FakeTutorialController({
    this.initialized = true,
    this.tutorialVisible = false,
    this.revision = TutorialController.currentRevision,
  });

  bool initialized;
  bool tutorialVisible;
  int revision;
  int completeCalls = 0;

  @override
  bool get isInitialized => initialized;

  @override
  bool get shouldShowTutorial => tutorialVisible;

  @override
  int get seenRevision => revision;

  void initialize({required int seenRevision}) {
    initialized = true;
    tutorialVisible = true;
    revision = seenRevision;
    notifyListeners();
  }

  @override
  Future<void> complete() async {
    completeCalls++;
    tutorialVisible = false;
    revision = TutorialController.currentRevision;
    notifyListeners();
  }
}

class _FakeMaintenanceController extends MaintenanceController {
  bool active = false;

  @override
  bool get isActive => active;

  @override
  MaintenanceStatus get status =>
      active ? MaintenanceStatus.active : MaintenanceStatus.off;

  void setActive(bool value) {
    active = value;
    notifyListeners();
  }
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
    if (request.method == 'GET' && path == '/maintenance/schedule') {
      return _response('null');
    }
    if (request.method == 'GET' &&
        (path == '/countries' ||
            path == '/regions' ||
            path.startsWith('/categories/lang/'))) {
      return _response('[]');
    }
    if (request.method == 'POST' &&
        (path == '/questions/restSearch' ||
            path == '/questions/restSearch-with-auth')) {
      return _response('[]');
    }
    unexpectedRequests.add(request);
    return _response('{"error":"unexpected request"}', 500);
  }
}

http.Response _response(String body, [int statusCode = 200]) {
  return http.Response(
    body,
    statusCode,
    headers: <String, String>{'content-type': 'application/json'},
  );
}
