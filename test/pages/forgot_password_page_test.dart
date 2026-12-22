import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/pages/forgot_password_page.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/widgets/configuration_menu.dart';

const String _genericInfo =
    'If an account with that email exists, a password reset link has been sent.';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('empty and malformed email addresses block submission', (
    tester,
  ) async {
    final _ForgotHarness harness = await _pumpForgotPassword(tester);

    expect(find.text('Reset Your Password'), findsOneWidget);
    expect(find.byType(ConfigurationMenu), findsOneWidget);
    expect(tester.widget<FilledButton>(_sendButton).onPressed, isNotNull);

    await _tapSend(tester);
    expect(find.text('Please enter your email'), findsOneWidget);
    expect(harness.service.forgotPasswordCallCount, 0);

    await _enterEmail(tester, 'not-an-email');
    await _tapSend(tester);
    expect(find.text('Please enter a valid email'), findsOneWidget);
    expect(harness.service.forgotPasswordCallCount, 0);
    expect(find.byType(ForgotPasswordPage), findsOneWidget);
  });

  testWidgets(
    'successful request trims email, disables duplicate submit, and shows generic info',
    (tester) async {
      final _FakeAuthService service = _FakeAuthService()
        ..forgotPasswordGate = Completer<void>()
        ..forgotPasswordResult = const ForgotPasswordResponse(
          message: 'Backend-specific account response',
        );
      final _ForgotHarness harness = await _pumpForgotPassword(
        tester,
        service: service,
      );
      await _enterEmail(tester, '  person@example.com  ');

      final Finder email = _emailField;
      await tester.ensureVisible(email);
      await tester.showKeyboard(email);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(service.forgotPasswordCallCount, 1);
      expect(service.lastRequest?.email, 'person@example.com');
      expect(service.lastRequest?.toJson(), <String, Object?>{
        'email': 'person@example.com',
      });
      expect(harness.auth.isLoading, isTrue);
      expect(tester.widget<FilledButton>(_sendButton).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(_sendButton);
      await tester.pump();
      expect(
        service.forgotPasswordCallCount,
        1,
        reason: 'disabled duplicate submit',
      );

      service.forgotPasswordGate!.complete();
      await tester.pumpAndSettle();

      expect(harness.auth.isLoading, isFalse);
      expect(harness.auth.error, isNull);
      expect(find.text(_genericInfo), findsOneWidget);
      expect(find.text('Backend-specific account response'), findsNothing);
      expect(find.byType(Form), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Send Reset Link'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Sign In'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Back to Login'),
        findsOneWidget,
      );
    },
  );

  testWidgets('back-to-login after success pops to root and pushes login', (
    tester,
  ) async {
    await _pumpForgotPassword(tester);
    await _enterEmail(tester, 'person@example.com');
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(find.text(_genericInfo), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Back to Login'));
    await tester.pumpAndSettle();

    expect(find.text('Login destination'), findsOneWidget);
    expect(find.text('Root destination'), findsNothing);
    expect(find.byType(ForgotPasswordPage), findsNothing);
  });

  testWidgets('API error stays on the form and shows the server detail', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..forgotPasswordError = const ApiException('Invalid email format', 400);
    final _ForgotHarness harness = await _pumpForgotPassword(
      tester,
      service: service,
    );
    await _enterEmail(tester, 'person@example.com');

    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('Failed to send reset link: Invalid email format'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(harness.auth.error?.code, 'forgotPasswordFailed');
    expect(harness.auth.error?.detail, 'Invalid email format');
    expect(harness.auth.isLoading, isFalse);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text(_genericInfo), findsNothing);
    expect(tester.widget<FilledButton>(_sendButton).onPressed, isNotNull);
  });

  testWidgets('empty API error response includes the request status', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..forgotPasswordError = const ApiException(
        'Request failed with status 500',
        500,
        'requestFailed',
      );
    final _ForgotHarness harness = await _pumpForgotPassword(
      tester,
      service: service,
    );
    await _enterEmail(tester, 'person@example.com');

    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('Failed to send reset link: Request failed with status 500'),
      findsOneWidget,
    );
    expect(harness.auth.error?.code, 'forgotPasswordFailed');
    expect(harness.auth.error?.detail, 'Request failed with status 500');
    expect(find.text(_genericInfo), findsNothing);
    expect(find.byType(ForgotPasswordPage), findsOneWidget);
  });

  testWidgets('offline failure shows a friendly error without raw exception', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..forgotPasswordError = const SocketException('Offline');
    final _ForgotHarness harness = await _pumpForgotPassword(
      tester,
      service: service,
    );
    await _enterEmail(tester, 'person@example.com');

    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(find.text('No internet connection'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(harness.auth.error?.code, 'connectionFailed');
    expect(find.text(_genericInfo), findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);
  });

  testWidgets('timeout shows the localized connection timeout', (tester) async {
    final _FakeAuthService service = _FakeAuthService()
      ..forgotPasswordError = TimeoutException('Offline');
    final _ForgotHarness harness = await _pumpForgotPassword(
      tester,
      service: service,
    );
    await _enterEmail(tester, 'person@example.com');

    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(find.text('Connection timed out'), findsOneWidget);
    expect(harness.auth.error?.code, 'connectionTimeout');
    expect(find.text(_genericInfo), findsNothing);
    expect(find.byType(ForgotPasswordPage), findsOneWidget);
  });

  testWidgets('a successful retry clears the previous inline error', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..forgotPasswordError = const ApiException(
        'Temporarily unavailable',
        500,
      );
    final _ForgotHarness harness = await _pumpForgotPassword(
      tester,
      service: service,
    );
    await _enterEmail(tester, 'person@example.com');
    await _tapSend(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Failed to send reset link: Temporarily unavailable'),
      findsOneWidget,
    );

    service.forgotPasswordError = null;
    await _tapSend(tester);
    await tester.pumpAndSettle();

    expect(service.forgotPasswordCallCount, 2);
    expect(harness.auth.error, isNull);
    expect(
      find.text('Failed to send reset link: Temporarily unavailable'),
      findsNothing,
    );
    expect(find.text(_genericInfo), findsOneWidget);
  });

  testWidgets('sign-in link pops back without submitting', (tester) async {
    final _ForgotHarness harness = await _pumpForgotPassword(tester);
    final Finder signIn = find.widgetWithText(TextButton, 'Sign In');

    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(find.text('Root destination'), findsOneWidget);
    expect(find.text('Login destination'), findsNothing);
    expect(find.byType(ForgotPasswordPage), findsNothing);
    expect(harness.service.forgotPasswordCallCount, 0);
  });
}

Future<_ForgotHarness> _pumpForgotPassword(
  WidgetTester tester, {
  _FakeAuthService? service,
}) async {
  final _FakeAuthService fakeService = service ?? _FakeAuthService();
  final AuthController auth = AuthController(authService: fakeService);
  final ConfigurationController configuration = ConfigurationController();
  addTearDown(auth.dispose);
  addTearDown(configuration.dispose);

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
        home: const _Destination('Root destination'),
        routes: <String, WidgetBuilder>{
          '/forgot': (_) => const ForgotPasswordPage(),
          '/login': (_) => const _Destination('Login destination'),
        },
      ),
    ),
  );

  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/forgot');
  await tester.pumpAndSettle();
  return _ForgotHarness(auth, fakeService);
}

Future<void> _enterEmail(WidgetTester tester, String email) async {
  await tester.ensureVisible(_emailField);
  await tester.enterText(_emailField, email);
  await tester.pump();
}

Future<void> _tapSend(WidgetTester tester) async {
  await tester.ensureVisible(_sendButton);
  await tester.tap(_sendButton);
  await tester.pump();
}

Finder get _emailField => find.widgetWithText(TextFormField, 'Email');

Finder get _sendButton => find.byType(FilledButton);

class _Destination extends StatelessWidget {
  const _Destination(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}

class _ForgotHarness {
  const _ForgotHarness(this.auth, this.service);

  final AuthController auth;
  final _FakeAuthService service;
}

class _FakeAuthService extends AuthService {
  _FakeAuthService() {
    httpClient = MockClient((request) async {
      throw StateError('Unexpected real HTTP request: ${request.url}');
    });
  }

  ForgotPasswordResponse? forgotPasswordResult;
  Object? forgotPasswordError;
  Completer<void>? forgotPasswordGate;
  ForgotPasswordRequest? lastRequest;
  int forgotPasswordCallCount = 0;

  @override
  Future<ForgotPasswordResponse> forgotPassword(
    ForgotPasswordRequest request,
  ) async {
    forgotPasswordCallCount++;
    lastRequest = request;
    final Completer<void>? gate = forgotPasswordGate;
    if (gate != null) await gate.future;
    if (forgotPasswordError != null) throw forgotPasswordError!;
    return forgotPasswordResult ??
        const ForgotPasswordResponse(message: _genericInfo);
  }
}
