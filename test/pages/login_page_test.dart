import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/category_models.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/register_page.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/services/navigation_service.dart';
import 'package:vote/services/token_storage.dart';

String _encodeJwtPart(Map<String, Object?> value) =>
    base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

String _createAccessToken({String username = 'alice'}) {
  final String header = _encodeJwtPart(const <String, Object?>{
    'alg': 'none',
    'typ': 'JWT',
  });
  final String payload = _encodeJwtPart(<String, Object?>{
    'sub': 'user-id',
    'username': username,
    'role': UserRole.user.wireName,
    'is_active': true,
    'type': 'access',
    'exp':
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
        1000,
  });
  return '$header.$payload.signature';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
    NavigationService.intendedDestination = null;
  });

  tearDown(() {
    ConfigurationController.resetAppConfiguration();
    NavigationService.intendedDestination = null;
  });

  group('LoginPage', () {
    testWidgets('required and whitespace validation blocks login', (
      tester,
    ) async {
      final _LoginHarness harness = await _pumpLogin(tester);

      await _tapLogin(tester);
      await tester.pumpAndSettle();
      expect(find.text('Please enter your username'), findsOneWidget);
      expect(find.text('Please enter your password'), findsOneWidget);
      expect(harness.service.loginCallCount, 0);

      await _enterCredentials(tester, username: '   ', password: 'secret');
      await _tapLogin(tester);
      await tester.pumpAndSettle();
      expect(find.text('Please enter your username'), findsOneWidget);
      expect(find.text('Please enter your password'), findsNothing);
      expect(harness.service.loginCallCount, 0);

      await _enterCredentials(tester, username: 'alice', password: '');
      await _tapLogin(tester);
      await tester.pumpAndSettle();
      expect(find.text('Please enter your username'), findsNothing);
      expect(find.text('Please enter your password'), findsOneWidget);
      expect(harness.service.loginCallCount, 0);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('password visibility toggles in both directions', (
      tester,
    ) async {
      await _pumpLogin(tester);
      final Finder toggle = find.descendant(
        of: _passwordField,
        matching: find.byType(IconButton),
      );

      expect(_isPasswordObscured(tester), isTrue);
      expect(
        find.descendant(
          of: _passwordField,
          matching: find.byIcon(Icons.visibility_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pump();
      expect(_isPasswordObscured(tester), isFalse);
      expect(
        find.descendant(
          of: _passwordField,
          matching: find.byIcon(Icons.visibility_off_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pump();
      expect(_isPasswordObscured(tester), isTrue);
    });

    testWidgets(
      'successful submit shows loading, trims username, and opens the intended destination',
      (tester) async {
        final Completer<void> gate = Completer<void>();
        final _FakeAuthService service = _FakeAuthService()..loginGate = gate;
        final String accessToken = _createAccessToken();
        service.loginResult = AuthResponse(
          accessToken: accessToken,
          refreshToken: 'refresh-token',
        );
        NavigationService.intendedDestination = '/admin/users';
        final _LoginHarness harness = await _pumpLogin(
          tester,
          service: service,
        );
        await _enterCredentials(
          tester,
          username: '  alice  ',
          password: 'secret',
        );

        final Finder password = _passwordField;
        await tester.ensureVisible(password);
        await tester.showKeyboard(password);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(service.loginCallCount, 1);
        expect(service.lastLoginRequest?.username, 'alice');
        expect(service.lastLoginRequest?.password, 'secret');
        expect(harness.auth.isLoading, isTrue);
        expect(tester.widget<FilledButton>(_loginButton).onPressed, isNull);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.tap(_loginButton);
        await tester.pump();
        expect(service.loginCallCount, 1, reason: 'disabled duplicate submit');

        gate.complete();
        await tester.pumpAndSettle();

        expect(harness.auth.isLoading, isFalse);
        expect(harness.auth.isAuthenticated, isTrue);
        expect(harness.auth.error, isNull);
        expect(await harness.storage.getAccessToken(), accessToken);
        expect(service.currentUserAccessTokens, <String>[accessToken]);
        expect(find.text('Admin users destination'), findsOneWidget);
        expect(find.text('Home destination'), findsNothing);
        expect(find.byType(LoginPage), findsNothing);
        expect(NavigationService.intendedDestination, isNull);
      },
    );

    testWidgets('successful button login falls back to the home destination', (
      tester,
    ) async {
      final _LoginHarness harness = await _pumpLogin(tester);
      await _enterCredentials(tester);

      await _tapLogin(tester);
      await tester.pumpAndSettle();

      expect(harness.service.loginCallCount, 1);
      expect(harness.auth.isAuthenticated, isTrue);
      expect(find.text('Home destination'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(NavigationService.intendedDestination, isNull);
    });

    for (final _ApiErrorCase case_ in <_ApiErrorCase>[
      const _ApiErrorCase(
        ApiException('Invalid credentials', 401),
        'Invalid credentials',
        'server',
      ),
      const _ApiErrorCase(
        ApiException('Request failed with status 500', 500, 'requestFailed'),
        'Request failed with status 500',
        'requestFailed',
      ),
    ]) {
      testWidgets('API error ${case_.expectedMessage} stays on login', (
        tester,
      ) async {
        final _FakeAuthService service = _FakeAuthService()
          ..loginError = case_.error;
        NavigationService.intendedDestination = '/admin/users';
        final _LoginHarness harness = await _pumpLogin(
          tester,
          service: service,
        );
        await _enterCredentials(tester);

        await _tapLogin(tester);
        await tester.pumpAndSettle();

        expect(find.text(case_.expectedMessage), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(harness.auth.error?.code, case_.errorCode);
        expect(harness.auth.isLoading, isFalse);
        expect(harness.auth.isAuthenticated, isFalse);
        expect(tester.widget<FilledButton>(_loginButton).onPressed, isNotNull);
        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.text('Admin users destination'), findsNothing);
        expect(NavigationService.intendedDestination, '/admin/users');
      });
    }

    for (final _NetworkErrorCase case_ in <_NetworkErrorCase>[
      _NetworkErrorCase(
        const SocketException('Offline'),
        'No internet connection',
        'connectionFailed',
      ),
      _NetworkErrorCase(
        TimeoutException('Offline'),
        'Connection timed out',
        'connectionTimeout',
      ),
    ]) {
      testWidgets('network error ${case_.errorCode} is localized', (
        tester,
      ) async {
        final _FakeAuthService service = _FakeAuthService()
          ..loginError = case_.error;
        final _LoginHarness harness = await _pumpLogin(
          tester,
          service: service,
        );
        await _enterCredentials(tester);

        await _tapLogin(tester);
        await tester.pumpAndSettle();

        expect(find.text(case_.expectedMessage), findsOneWidget);
        expect(find.textContaining('Offline'), findsNothing);
        expect(harness.auth.error?.code, case_.errorCode);
        expect(harness.auth.isLoading, isFalse);
        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.text('Home destination'), findsNothing);
      });
    }

    testWidgets('a successful retry clears an earlier API error', (
      tester,
    ) async {
      final _FakeAuthService service = _FakeAuthService()
        ..loginError = const ApiException('Temporarily unavailable', 500);
      final _LoginHarness harness = await _pumpLogin(tester, service: service);
      await _enterCredentials(tester);
      await _tapLogin(tester);
      await tester.pumpAndSettle();
      expect(find.text('Temporarily unavailable'), findsOneWidget);

      service.loginError = null;
      await _tapLogin(tester);
      await tester.pumpAndSettle();

      expect(harness.service.loginCallCount, 2);
      expect(harness.auth.error, isNull);
      expect(find.text('Temporarily unavailable'), findsNothing);
      expect(find.text('Home destination'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
    });

    testWidgets('sign-up opens registration and back returns to login', (
      tester,
    ) async {
      final _LoginHarness harness = await _pumpLogin(tester);
      final Finder signUp = find.widgetWithText(TextButton, 'Sign Up');

      await tester.ensureVisible(signUp);
      await tester.tap(signUp);
      await tester.pumpAndSettle();
      expect(find.byType(RegisterPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(harness.service.loginCallCount, 0);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('forgot-password opens its named destination', (tester) async {
      final _LoginHarness harness = await _pumpLogin(tester);
      final Finder forgot = find.widgetWithText(TextButton, 'Forgot Password?');

      await tester.ensureVisible(forgot);
      await tester.tap(forgot);
      await tester.pumpAndSettle();

      expect(find.text('Forgot password destination'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(harness.service.loginCallCount, 0);
      expect(NavigationService.intendedDestination, isNull);
    });
  });
}

Future<_LoginHarness> _pumpLogin(
  WidgetTester tester, {
  _FakeAuthService? service,
}) async {
  final _FakeAuthService fakeService = service ?? _FakeAuthService();
  final TokenStorage storage = TokenStorage();
  final AuthController auth = AuthController(
    authService: fakeService,
    tokenStorage: storage,
  );
  final ConfigurationController configuration = ConfigurationController();
  addTearDown(() async {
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
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.4)),
          child: child!,
        ),
        home: const _Destination('Home destination'),
        routes: <String, WidgetBuilder>{
          '/login': (_) => const LoginPage(),
          '/forgot-password': (_) =>
              const _Destination('Forgot password destination'),
          '/admin/users': (_) => const _Destination('Admin users destination'),
        },
      ),
    ),
  );
  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/login');
  await tester.pumpAndSettle();
  return _LoginHarness(auth, fakeService, storage);
}

Finder get _usernameField => find.widgetWithText(TextFormField, 'Username');
Finder get _passwordField => find.widgetWithText(TextFormField, 'Password');
Finder get _loginButton => find.byType(FilledButton);

Future<void> _enterCredentials(
  WidgetTester tester, {
  String username = 'alice',
  String password = 'secret',
}) async {
  await tester.ensureVisible(_usernameField);
  await tester.enterText(_usernameField, username);
  await tester.pump();
  await tester.ensureVisible(_passwordField);
  await tester.enterText(_passwordField, password);
  await tester.pump();
}

Future<void> _tapLogin(WidgetTester tester) async {
  await tester.ensureVisible(_loginButton);
  await tester.tap(_loginButton);
  await tester.pump();
}

bool _isPasswordObscured(WidgetTester tester) {
  final Finder field = find.descendant(
    of: _passwordField,
    matching: find.byType(TextField),
  );
  return tester.widget<TextField>(field).obscureText;
}

class _Destination extends StatelessWidget {
  const _Destination(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}

class _LoginHarness {
  const _LoginHarness(this.auth, this.service, this.storage);

  final AuthController auth;
  final _FakeAuthService service;
  final TokenStorage storage;
}

class _ApiErrorCase {
  const _ApiErrorCase(this.error, this.expectedMessage, this.errorCode);

  final ApiException error;
  final String expectedMessage;
  final String errorCode;
}

class _NetworkErrorCase {
  const _NetworkErrorCase(this.error, this.expectedMessage, this.errorCode);

  final Exception error;
  final String expectedMessage;
  final String errorCode;
}

class _FakeAuthService extends AuthService {
  _FakeAuthService() {
    httpClient = MockClient((request) async {
      throw StateError('Unexpected real HTTP request: ${request.url}');
    });
  }

  Object? loginError;
  Completer<void>? loginGate;
  AuthResponse? loginResult;
  LoginRequest? lastLoginRequest;
  int loginCallCount = 0;
  final List<String> currentUserAccessTokens = <String>[];

  @override
  Future<AuthResponse> login(LoginRequest request) async {
    loginCallCount++;
    lastLoginRequest = request;
    final Completer<void>? gate = loginGate;
    if (gate != null) await gate.future;
    final Object? failure = loginError;
    if (failure != null) throw failure;
    return loginResult ??
        AuthResponse(
          accessToken: _createAccessToken(),
          refreshToken: 'refresh-token',
        );
  }

  @override
  Future<User> getCurrentUser(String accessToken) async {
    currentUserAccessTokens.add(accessToken);
    return const User(
      id: 'user-id',
      username: 'alice',
      email: 'alice@example.com',
      role: UserRole.user,
      isActive: true,
    );
  }

  @override
  Future<List<Country>> getCountries() async => const <Country>[];

  @override
  Future<List<Region>> getRegions() async => const <Region>[];

  @override
  Future<List<Category>> getCategories(
    String languageCode, {
    String? accessToken,
  }) async => const <Category>[];

  @override
  Future<AuthResponse> refresh(RefreshRequest request) async {
    throw StateError('Unexpected refresh request');
  }
}
