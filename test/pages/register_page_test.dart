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
import 'package:vote/pages/register_page.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/widgets/configuration_menu.dart';

const List<Country> _defaultCountries = <Country>[
  Country(code: 'DE', name: 'Germany'),
  Country(code: 'US', name: 'United States'),
  Country(code: 'FR', name: 'France'),
];

const List<Region> _defaultRegions = <Region>[
  Region(code: 'BE', name: 'Berlin', countryCode: 'DE'),
  Region(code: 'CA', name: 'California', countryCode: 'US'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RegisterPage validation', () {
    testWidgets('required fields block submission and show their errors', (
      tester,
    ) async {
      final _RegisterHarness harness = await _pumpRegister(tester);

      expect(find.text('Create Account'), findsNWidgets(2));
      expect(find.byType(ConfigurationMenu), findsOneWidget);

      await _tapRegister(tester);

      expect(find.text('Please enter a username'), findsOneWidget);
      expect(find.text('Please enter your email'), findsOneWidget);
      expect(find.text('Please enter a password'), findsOneWidget);
      expect(find.text('Please confirm your password'), findsOneWidget);
      expect(harness.service.registerCallCount, 0);
      expect(find.byType(RegisterPage), findsOneWidget);
    });

    testWidgets(
      'invalid lengths, email, and mismatched passwords block submit',
      (tester) async {
        final _RegisterHarness harness = await _pumpRegister(tester);
        await _enterRequiredFields(
          tester,
          username: 'ab',
          email: 'not-an-email',
          password: '12345',
          confirmation: 'different',
        );

        await _tapRegister(tester);

        expect(
          find.text('Username must be at least 3 characters'),
          findsOneWidget,
        );
        expect(find.text('Please enter a valid email'), findsOneWidget);
        expect(
          find.text('Password must be at least 6 characters'),
          findsOneWidget,
        );
        expect(find.text('Passwords do not match'), findsOneWidget);
        expect(harness.service.registerCallCount, 0);
      },
    );
  });

  testWidgets('password visibility toggles independently', (tester) async {
    await _pumpRegister(tester);
    final Finder password = _field('Password');
    final Finder confirmation = _field('Confirm Password');
    final Finder passwordToggle = find.descendant(
      of: password,
      matching: find.byType(IconButton),
    );
    final Finder confirmationToggle = find.descendant(
      of: confirmation,
      matching: find.byType(IconButton),
    );

    expect(_isObscured(tester, 'Password'), isTrue);
    expect(_isObscured(tester, 'Confirm Password'), isTrue);

    await tester.ensureVisible(password);
    await tester.tap(passwordToggle);
    await tester.pump();

    expect(_isObscured(tester, 'Password'), isFalse);
    expect(_isObscured(tester, 'Confirm Password'), isTrue);
    expect(
      find.descendant(
        of: password,
        matching: find.byIcon(Icons.visibility_off_outlined),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(confirmation);
    await tester.tap(confirmationToggle);
    await tester.pump();

    expect(_isObscured(tester, 'Password'), isFalse);
    expect(_isObscured(tester, 'Confirm Password'), isFalse);
  });

  testWidgets('country loading starts disabled and refreshes after the delay', (
    tester,
  ) async {
    final _RegisterHarness harness = await _pumpRegister(
      tester,
      countries: <Country>[],
      regions: <Region>[],
      settle: false,
    );

    DropdownButtonFormField<String> nationality = _stringDropdown(
      tester,
      'Nationality',
    );
    DropdownButtonFormField<String> region = _stringDropdown(tester, 'Region');
    expect(nationality.onChanged, isNull);
    expect(_dropdownItems(tester, 'Nationality'), isEmpty);
    expect(_hintText(tester, 'Nationality'), 'Loading...');
    expect(region.onChanged, isNull);
    expect(_hintText(tester, 'Region'), 'Select a nationality first');

    harness.auth.countriesValue = <Country>[
      const Country(code: 'DE', name: 'Germany'),
    ];
    harness.auth.regionsValue = <Region>[
      const Region(code: 'BE', name: 'Berlin', countryCode: 'DE'),
    ];
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    nationality = _stringDropdown(tester, 'Nationality');
    region = _stringDropdown(tester, 'Region');
    expect(nationality.onChanged, isNotNull);
    expect(_dropdownItems(tester, 'Nationality'), hasLength(1));
    expect(region.onChanged, isNull);
    expect(_hintText(tester, 'Region'), 'Select a nationality first');
  });

  testWidgets('nationality filters regions and resets the selected region', (
    tester,
  ) async {
    await _pumpRegister(tester);

    DropdownButtonFormField<String> region = _stringDropdown(tester, 'Region');
    expect(region.onChanged, isNull);
    expect(_hintText(tester, 'Region'), 'Select a nationality first');

    await _selectStringDropdown(tester, 'Nationality', 'DE');
    region = _stringDropdown(tester, 'Region');
    expect(region.onChanged, isNotNull);
    expect(_dropdownValues(tester, 'Region'), ['BE']);

    await _selectStringDropdown(tester, 'Region', 'BE');
    expect(_stringDropdown(tester, 'Region').initialValue, 'BE');

    await _selectStringDropdown(tester, 'Nationality', 'US');
    region = _stringDropdown(tester, 'Region');
    expect(region.initialValue, isNull);
    expect(_dropdownValues(tester, 'Region'), ['CA']);

    await _selectStringDropdown(tester, 'Nationality', 'FR');
    region = _stringDropdown(tester, 'Region');
    expect(region.onChanged, isNull);
    expect(_dropdownItems(tester, 'Region'), isEmpty);
    expect(
      _hintText(tester, 'Region'),
      'No regions available for this nationality',
    );
  });

  testWidgets(
    'successful registration sends trimmed demographics, shows loading, and returns to login',
    (tester) async {
      final _FakeAuthService service = _FakeAuthService()
        ..registerGate = Completer<void>();
      final _RegisterHarness harness = await _pumpRegister(
        tester,
        service: service,
      );
      final int birthYear = DateTime.now().year - 20;
      await _selectBirthYear(tester, birthYear);
      await _selectStringDropdown(tester, 'Gender', 'd');
      await _selectStringDropdown(tester, 'Nationality', 'DE');
      await _selectStringDropdown(tester, 'Region', 'BE');
      await _enterRequiredFields(
        tester,
        username: '  newuser  ',
        email: '  new@example.com  ',
      );

      final Finder confirmation = _field('Confirm Password');
      await tester.ensureVisible(confirmation);
      await tester.showKeyboard(confirmation);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(service.registerCallCount, 1);
      expect(harness.auth.isLoading, isTrue);
      expect(tester.widget<FilledButton>(_registerButton).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(_registerButton);
      await tester.pump();
      expect(service.registerCallCount, 1, reason: 'disabled duplicate submit');

      service.registerGate!.complete();
      await tester.pumpAndSettle();

      final RegisterRequest? request = service.lastRegisterRequest;
      expect(request, isNotNull);
      expect(request!.username, 'newuser');
      expect(request.email, 'new@example.com');
      expect(request.password, 'secret123');
      expect(request.birthYear, birthYear);
      expect(request.gender, 'd');
      expect(request.nationality, 'DE');
      expect(request.region, 'BE');
      expect(request.toJson(), <String, Object?>{
        'username': 'newuser',
        'email': 'new@example.com',
        'password': 'secret123',
        'birth_year': birthYear,
        'gender': 'd',
        'nationality': 'DE',
        'region': 'BE',
      });
      expect(harness.auth.isLoading, isFalse);
      expect(harness.auth.error, isNull);
      expect(
        find.text('Registration successful! Please sign in.'),
        findsOneWidget,
      );
      expect(find.text('Login destination'), findsOneWidget);
      expect(find.byType(RegisterPage), findsNothing);
    },
  );

  for (final UserRole? role in <UserRole?>[
    UserRole.questionAdmin,
    UserRole.superAdmin,
    null,
  ]) {
    testWidgets(
      'registration rejects unexpected ${role?.wireName ?? 'missing'} role',
      (tester) async {
        final _FakeAuthService service = _FakeAuthService()
          ..registerResult = _userWithRole(role);
        final _RegisterHarness harness = await _pumpRegister(
          tester,
          service: service,
        );
        await _enterRequiredFields(tester);

        await _tapRegister(tester);
        await tester.pumpAndSettle();

        expect(service.registerCallCount, 1);
        expect(harness.auth.error?.code, 'registrationFailed');
        expect(harness.auth.isLoading, isFalse);
        expect(
          find.text(
            'Registration failed: The backend did not return the expected user role',
          ),
          findsOneWidget,
        );
        expect(find.byType(RegisterPage), findsOneWidget);
        expect(find.text('Login destination'), findsNothing);
        expect(
          find.text('Registration successful! Please sign in.'),
          findsNothing,
        );
        expect(
          tester.widget<FilledButton>(_registerButton).onPressed,
          isNotNull,
        );
      },
    );
  }

  testWidgets('API error is shown inline without navigating', (tester) async {
    final _FakeAuthService service = _FakeAuthService()
      ..registerError = const ApiException('Username already taken', 409);
    final _RegisterHarness harness = await _pumpRegister(
      tester,
      service: service,
    );
    await _enterRequiredFields(tester);

    await _tapRegister(tester);
    await tester.pumpAndSettle();

    expect(find.text('Username already taken'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(harness.auth.error?.code, 'server');
    expect(harness.auth.isLoading, isFalse);
    expect(find.byType(RegisterPage), findsOneWidget);
    expect(find.text('Login destination'), findsNothing);
  });

  testWidgets('empty API error response shows the localized status', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..registerError = const ApiException(
        'Request failed with status 500',
        500,
        'requestFailed',
      );
    await _pumpRegister(tester, service: service);
    await _enterRequiredFields(tester);

    await _tapRegister(tester);
    await tester.pumpAndSettle();

    expect(find.text('Request failed with status 500'), findsOneWidget);
    expect(find.byType(RegisterPage), findsOneWidget);
  });

  testWidgets('network failure shows a friendly connection error', (
    tester,
  ) async {
    final _FakeAuthService service = _FakeAuthService()
      ..registerError = const SocketException('Offline');
    final _RegisterHarness harness = await _pumpRegister(
      tester,
      service: service,
    );
    await _enterRequiredFields(tester);

    await _tapRegister(tester);
    await tester.pumpAndSettle();

    expect(find.text('No internet connection'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(harness.auth.error?.code, 'connectionFailed');
    expect(find.byType(RegisterPage), findsOneWidget);
  });

  testWidgets('app bar back button returns to login', (tester) async {
    final _RegisterHarness harness = await _pumpRegister(tester);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.text('Login destination'), findsOneWidget);
    expect(find.byType(RegisterPage), findsNothing);
    expect(harness.service.registerCallCount, 0);
  });

  testWidgets('sign-in link returns to login', (tester) async {
    final _RegisterHarness harness = await _pumpRegister(tester);
    final Finder signIn = find.widgetWithText(TextButton, 'Sign In');

    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(find.text('Login destination'), findsOneWidget);
    expect(find.byType(RegisterPage), findsNothing);
    expect(harness.service.registerCallCount, 0);
  });
}

Future<_RegisterHarness> _pumpRegister(
  WidgetTester tester, {
  _FakeAuthService? service,
  List<Country> countries = _defaultCountries,
  List<Region> regions = _defaultRegions,
  bool settle = true,
}) async {
  final _FakeAuthService fakeService = service ?? _FakeAuthService();
  final _RegisterAuthController auth = _RegisterAuthController(
    service: fakeService,
    countries: countries,
    regions: regions,
  );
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
        home: const _Destination('Login destination'),
        routes: <String, WidgetBuilder>{
          '/register': (_) => const RegisterPage(),
        },
      ),
    ),
  );

  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/register');
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  return _RegisterHarness(auth, fakeService);
}

Future<void> _enterRequiredFields(
  WidgetTester tester, {
  String username = 'newuser',
  String email = 'new@example.com',
  String password = 'secret123',
  String? confirmation,
}) async {
  final Map<String, String> values = <String, String>{
    'Username': username,
    'Email': email,
    'Password': password,
    'Confirm Password': confirmation ?? password,
  };
  for (final MapEntry<String, String> entry in values.entries) {
    final Finder field = _field(entry.key);
    await tester.ensureVisible(field);
    await tester.enterText(field, entry.value);
    await tester.pump();
  }
}

Future<void> _tapRegister(WidgetTester tester) async {
  await tester.ensureVisible(_registerButton);
  await tester.tap(_registerButton);
  await tester.pump();
}

Finder get _registerButton => find.byType(FilledButton);

Finder _field(String label) => find.widgetWithText(TextFormField, label);

bool _isObscured(WidgetTester tester, String label) {
  final Finder innerField = find.descendant(
    of: _field(label),
    matching: find.byType(TextField),
  );
  return tester.widget<TextField>(innerField).obscureText;
}

Finder _stringDropdownFinder(WidgetTester tester, String label) {
  for (final Element element
      in find.byType(DropdownButtonFormField<String>).evaluate()) {
    final DropdownButtonFormField<String> dropdown =
        element.widget as DropdownButtonFormField<String>;
    if (dropdown.decoration.labelText == label) {
      return find.byElementPredicate(
        (Element candidate) => candidate == element,
      );
    }
  }
  throw StateError('No string dropdown labelled $label');
}

DropdownButtonFormField<String> _stringDropdown(
  WidgetTester tester,
  String label,
) {
  return tester.widget<DropdownButtonFormField<String>>(
    _stringDropdownFinder(tester, label),
  );
}

DropdownButton<String> _innerStringDropdown(WidgetTester tester, String label) {
  return tester.widget<DropdownButton<String>>(
    find.descendant(
      of: _stringDropdownFinder(tester, label),
      matching: find.byType(DropdownButton<String>),
    ),
  );
}

List<DropdownMenuItem<String>> _dropdownItems(
  WidgetTester tester,
  String label,
) {
  return _innerStringDropdown(tester, label).items ??
      const <DropdownMenuItem<String>>[];
}

List<String?> _dropdownValues(WidgetTester tester, String label) {
  return _dropdownItems(
    tester,
    label,
  ).map((DropdownMenuItem<String> item) => item.value).toList();
}

Future<void> _selectStringDropdown(
  WidgetTester tester,
  String label,
  String value,
) async {
  _stringDropdown(tester, label).onChanged!(value);
  await tester.pump();
}

Future<void> _selectBirthYear(WidgetTester tester, int year) async {
  tester
      .widget<DropdownButtonFormField<int>>(
        find.byType(DropdownButtonFormField<int>),
      )
      .onChanged!(year);
  await tester.pump();
}

String? _hintText(WidgetTester tester, String label) {
  final Widget? hint = _innerStringDropdown(tester, label).hint;
  return hint is Text ? hint.data : null;
}

User _userWithRole(UserRole? role) => User(
  id: 'd4e5f6a7-b8c9-0123-defa-123456789012',
  username: 'newuser',
  email: 'new@example.com',
  role: role,
);

class _Destination extends StatelessWidget {
  const _Destination(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}

class _RegisterHarness {
  const _RegisterHarness(this.auth, this.service);

  final _RegisterAuthController auth;
  final _FakeAuthService service;
}

class _RegisterAuthController extends AuthController {
  _RegisterAuthController({
    required AuthService service,
    required List<Country> countries,
    required List<Region> regions,
  }) : countriesValue = countries,
       regionsValue = regions,
       super(authService: service);

  List<Country> countriesValue;
  List<Region> regionsValue;

  @override
  List<Country> get countries => countriesValue;

  @override
  List<Region> get regions => regionsValue;
}

class _FakeAuthService extends AuthService {
  _FakeAuthService() {
    httpClient = MockClient((request) async {
      throw StateError('Unexpected real HTTP request: ${request.url}');
    });
  }

  User? registerResult;
  Object? registerError;
  Completer<void>? registerGate;
  RegisterRequest? lastRegisterRequest;
  int registerCallCount = 0;

  @override
  Future<User> register(RegisterRequest request) async {
    registerCallCount++;
    lastRegisterRequest = request;
    final Completer<void>? gate = registerGate;
    if (gate != null) await gate.future;
    if (registerError != null) throw registerError!;
    return registerResult ?? _userWithRole(UserRole.user);
  }
}
