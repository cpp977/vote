import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/category_models.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/services/token_storage.dart';
import 'package:vote/widgets/user_details_dialog.dart';

/// Reference data the dropdowns of the edit mode are filled with.
const List<Country> _countries = <Country>[
  Country(code: 'DE', name: 'Germany'),
  Country(code: 'US', name: 'United States'),
];

const List<Region> _regions = <Region>[
  Region(code: 'DE-BE', name: 'Berlin', countryCode: 'DE'),
  Region(code: 'DE-HH', name: 'Hamburg', countryCode: 'DE'),
  Region(code: 'US-CA', name: 'California', countryCode: 'US'),
];

/// A profile as it is restored from the session and served by `/me`.
class _Profile {
  const _Profile({
    this.username,
    this.email,
    this.birthYear,
    this.gender,
    this.nationality,
    this.region,
    this.admin = false,
    this.countries = _countries,
    this.regions = _regions,
    this.detailsError,
    this.neverLoads = false,
    this.updateError,
  });

  final String? username;
  final String? email;
  final int? birthYear;
  final String? gender;
  final String? nationality;
  final String? region;
  final bool admin;
  final List<Country> countries;
  final List<Region> regions;

  /// Thrown by `GET /me`, so the dialog falls back to the stored values.
  final Object? detailsError;

  /// Whether `GET /me` never answers, so the dialog stays on its spinner.
  final bool neverLoads;

  /// Thrown by `PATCH /me`, which is what makes the update fail.
  final Object? updateError;

  User get user => User(
    id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
    username: username ?? '',
    email: email ?? '',
    birthYear: birthYear,
    gender: gender,
    nationality: nationality,
    region: region,
    isAdmin: admin,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('UserDetailsDialog', () {
    testWidgets('shows the profile of the signed-in user', (tester) async {
      await _pumpDialog(tester);

      expect(find.text('Account Details'), findsOneWidget);
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);
      expect(find.text('1990'), findsOneWidget);
      expect(find.text('Female'), findsOneWidget);
      // The stored codes are rendered as the names of the reference data.
      expect(find.text('Germany'), findsOneWidget);
      expect(find.text('Berlin'), findsOneWidget);
      expect(find.text('Administrator'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
    });

    testWidgets('falls back to a placeholder for an incomplete profile', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'bob',
          detailsError: ApiException('unauthorized', 401),
        ),
      );

      // Only the name is known from the session: birth year, gender,
      // nationality, region and email are not.
      expect(find.text('Not available'), findsNWidgets(5));
      expect(find.text('Administrator'), findsNothing);
    });

    testWidgets('shows the raw value when the reference data lacks it', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'carol',
          gender: 'x',
          nationality: 'XX',
          region: 'XX-YY',
        ),
      );

      expect(find.text('x'), findsOneWidget);
      expect(find.text('XX'), findsOneWidget);
      expect(find.text('XX-YY'), findsOneWidget);
    });

    testWidgets('shows a progress indicator while the profile is loading', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(username: 'dave', neverLoads: true),
        settle: false,
      );
      // A single frame: the dialog is pushed by the tap, and the profile never
      // completes, so settling would time out.
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Account Details'), findsNothing);
    });

    testWidgets('offers the reference data when editing', (tester) async {
      await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Account Details'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(3));
      // The administrator badge is only shown to administrators.
      expect(find.text('Administrator'), findsOneWidget);
      expect(find.text('New Password'), findsOneWidget);
      expect(find.text('Confirm New Password'), findsOneWidget);
    });

    testWidgets('asks for a nationality before the region can be picked', (
      tester,
    ) async {
      await _pumpDialog(tester, profile: const _Profile(username: 'erin'));

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Select a nationality first'), findsOneWidget);
    });

    testWidgets('explains when the nationality has no regions', (tester) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'frank',
          nationality: 'US',
          regions: <Region>[],
        ),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(
        find.text('No regions available for this nationality'),
        findsOneWidget,
      );
    });

    testWidgets('shows a loading hint while the countries are missing', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(username: 'gina', countries: <Country>[]),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Loading...'), findsOneWidget);
    });

    testWidgets('picks a nationality, which resets the region', (tester) async {
      final _FakeAuthService service = await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'henry',
          email: 'henry@example.com',
          nationality: 'US',
          region: 'US-CA',
        ),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _pickDropdown(tester, 1, 'Germany');
      await tester.pumpAndSettle();

      // The region of the previous nationality is dropped, so the region field
      // offers the German ones instead of the hint.
      expect(find.text('Select a nationality first'), findsNothing);
      await _pickDropdown(tester, 2, 'Berlin');
      await _save(tester);
      await tester.pumpAndSettle();

      expect(service.updates.single.nationality, 'DE');
      expect(service.updates.single.region, 'DE-BE');
    });

    testWidgets('requires an email address', (tester) async {
      final _FakeAuthService service = await _pumpDialog(
        tester,
        profile: const _Profile(username: 'helga', email: ''),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterEmail(tester, '');
      await _save(tester);

      expect(find.text('Please enter your email'), findsOneWidget);
      expect(service.updates, isEmpty);
    });

    testWidgets('rejects an email address that is not one', (tester) async {
      final _FakeAuthService service = await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterEmail(tester, 'not-an-email');
      await _save(tester);

      expect(find.text('Please enter a valid email'), findsOneWidget);
      expect(service.updates, isEmpty);
    });

    testWidgets('rejects a password that is too short', (tester) async {
      final _FakeAuthService service = await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterPassword(tester, 'short', 'short');
      await _save(tester);

      expect(
        find.text('Password must be at least 8 characters'),
        findsOneWidget,
      );
      expect(service.updates, isEmpty);
    });

    testWidgets('rejects a confirmation that differs', (tester) async {
      final _FakeAuthService service = await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterPassword(tester, 'longenough', 'different');
      await _save(tester);

      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(service.updates, isEmpty);
    });

    testWidgets('saves the profile and returns to the read-only view', (
      tester,
    ) async {
      final _FakeAuthService service = await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterEmail(tester, '  new@example.com  ');
      await _enterPassword(tester, 'longenough', 'longenough');
      await _save(tester);
      await tester.pumpAndSettle();

      expect(service.updates.single.email, 'new@example.com');
      expect(service.updates.single.password, 'longenough');
      expect(service.updates.single.gender, 'w');
      expect(service.updates.single.nationality, 'DE');
      expect(service.updates.single.region, 'DE-BE');
      expect(find.text('Profile updated successfully'), findsOneWidget);
      expect(find.text('Account Details'), findsOneWidget);
    });

    testWidgets('keeps the editor open when the update is rejected', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'ivy',
          email: 'ivy@example.com',
          updateError: ApiException('Email already in use', 409),
        ),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterEmail(tester, 'taken@example.com');
      await _save(tester);
      await tester.pumpAndSettle();

      expect(find.text('Edit Account Details'), findsOneWidget);
      expect(
        find.text('Failed to update profile: Email already in use'),
        findsOneWidget,
      );
    });

    testWidgets('explains an unexpected failure while updating', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        // Not const: the exception is not a constant expression.
        profile: _Profile(
          username: 'jack',
          email: 'jack@example.com',
          updateError: Exception('socket closed'),
        ),
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _save(tester);
      await tester.pumpAndSettle();

      expect(find.text('Edit Account Details'), findsOneWidget);
      expect(find.textContaining('socket closed'), findsOneWidget);
    });

    testWidgets('reveals the passwords on request', (tester) async {
      await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_outlined), findsNWidgets(2));

      await tester.tap(find.byIcon(Icons.visibility_outlined).first);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });

    testWidgets('leaves the editor without saving on cancel', (tester) async {
      final _FakeAuthService service = await _pumpDialog(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await _enterEmail(tester, 'discarded@example.com');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(service.updates, isEmpty);
      expect(find.text('Account Details'), findsOneWidget);
    });

    testWidgets('closes the read-only view', (tester) async {
      await _pumpDialog(tester);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(UserDetailsDialog), findsNothing);
    });
  });
}

/// Pumps the dialog over a host that opens it as a real route, so the dialog's
/// own navigation (Close, and the dropdown menus) has a [Navigator] to work
/// with, and returns the service the controller talks to.
///
/// [settle] is `false` for a profile that never finishes loading.
Future<_FakeAuthService> _pumpDialog(
  WidgetTester tester, {
  _Profile profile = const _Profile(
    username: 'alice',
    email: 'alice@example.com',
    birthYear: 1990,
    gender: 'w',
    nationality: 'DE',
    region: 'DE-BE',
    admin: true,
  ),
  bool settle = true,
}) async {
  final _FakeAuthService service = _FakeAuthService(profile);
  final AuthController controller = AuthController(
    authService: service,
    tokenStorage: _FakeTokenStorage(profile),
  );
  // The same two calls the app makes at startup: the session restores the
  // stored profile, `GET /me` completes it, and both public reference lists
  // are loaded. A profile that never answers is left pending, which is what
  // keeps the dialog on its progress indicator.
  await controller.checkAuthStatus();
  if (!profile.neverLoads) await controller.loadUserDetails();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: controller),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async => showDialog<void>(
                context: context,
                builder: (_) => UserDetailsDialog(authController: controller),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  if (settle) await tester.pumpAndSettle();

  return service;
}

/// Replaces the content of the email field with [text].
Future<void> _enterEmail(WidgetTester tester, String text) async {
  final Finder field = find.byType(TextFormField).first;
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

/// Fills the new-password and confirmation fields.
Future<void> _enterPassword(
  WidgetTester tester,
  String password,
  String confirmation,
) async {
  final Finder fields = find.byType(TextFormField);
  // Email, new password, confirmation.
  for (final int index in <int>[1, 2]) {
    final Finder field = fields.at(index);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, index == 1 ? password : confirmation);
    await tester.pumpAndSettle();
  }
}

/// Taps Save and lets the validation and the request settle.
Future<void> _save(WidgetTester tester) async {
  final Finder save = find.widgetWithText(FilledButton, 'Save');
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}

/// Picks [label] in the dropdown at [index] of the editor.
Future<void> _pickDropdown(WidgetTester tester, int index, String label) async {
  final Finder dropdown = find
      .byType(DropdownButtonFormField<String>)
      .at(index);
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// [TokenStorage] answering from a canned session.
class _FakeTokenStorage extends TokenStorage {
  _FakeTokenStorage(this.profile);

  final _Profile profile;

  @override
  Future<bool> hasTokens() async => true;

  @override
  Future<String?> getAccessToken() async => 'access-token';

  @override
  Future<String?> getUsername() async => profile.username;

  @override
  Future<String?> getEmail() async => profile.email;

  @override
  Future<int?> getBirthYear() async => profile.birthYear;

  @override
  Future<String?> getGender() async => profile.gender;

  @override
  Future<String?> getNationality() async => profile.nationality;

  @override
  Future<String?> getRegion() async => profile.region;

  @override
  Future<bool> getIsAdmin() async => profile.admin;

  @override
  Future<Map<int, String>> getCategories() async => <int, String>{};
}

/// [AuthService] serving the profile and recording the updates.
class _FakeAuthService extends AuthService {
  _FakeAuthService(this.profile);

  final _Profile profile;

  final List<UpdateUserRequest> updates = <UpdateUserRequest>[];

  @override
  Future<List<Country>> getCountries() async => profile.countries;

  @override
  Future<List<Region>> getRegions() async => profile.regions;

  @override
  Future<List<Category>> getCategories(
    String languageCode, {
    String? accessToken,
  }) async => <Category>[];

  @override
  Future<User> getCurrentUser(String accessToken) async {
    final Object? error = profile.detailsError;
    if (error != null) throw error;
    if (profile.neverLoads) return Completer<User>().future;
    return profile.user;
  }

  @override
  Future<User> updateCurrentUser(
    String accessToken,
    UpdateUserRequest request,
  ) async {
    updates.add(request);
    final Object? error = profile.updateError;
    if (error != null) throw error;
    return profile.user;
  }
}
