import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/category_models.dart';
import 'package:vote/services/auth_service.dart';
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
    this.role = UserRole.user,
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
  final UserRole? role;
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
    role: role,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
      expect(find.text('Role'), findsOneWidget);
      expect(find.text('Super admin'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
    });

    testWidgets('shows localized read-only labels for the whole role matrix', (
      tester,
    ) async {
      final Map<UserRole?, String> roleLabels = <UserRole?, String>{
        UserRole.user: 'User',
        UserRole.questionAdmin: 'Question admin',
        UserRole.superAdmin: 'Super admin',
        null: 'Unknown',
      };

      for (final MapEntry<UserRole?, String> entry in roleLabels.entries) {
        await _pumpDialog(
          tester,
          profile: _Profile(username: 'role-user', role: entry.key),
        );

        expect(find.text('Role'), findsOneWidget);
        expect(
          find.text(entry.value),
          findsOneWidget,
          reason: 'role ${entry.key?.wireName ?? 'missing'}',
        );
        expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);
        expect(find.text('Promote to question admin'), findsNothing);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('shows Unknown for an unrecognized role', (tester) async {
      await _pumpDialog(
        tester,
        profile: _Profile(
          username: 'unknown-role',
          role: UserRole.tryParse('unknown'),
        ),
      );

      expect(find.text('Role'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('User'), findsNothing);
      expect(find.text('Question admin'), findsNothing);
      expect(find.text('Super admin'), findsNothing);
      expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);
    });

    testWidgets('falls back to a placeholder for an incomplete profile', (
      tester,
    ) async {
      await _pumpDialog(
        tester,
        profile: const _Profile(
          username: 'bob',
          role: null,
          detailsError: ApiException('unauthorized', 401),
        ),
      );

      // Only the name is known from the session: birth year, gender,
      // nationality, region and email are not. A missing role fails closed.
      expect(find.text('Not available'), findsNWidgets(5));
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('Super admin'), findsNothing);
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
      // The role remains a read-only badge, not another form control.
      expect(find.text('Super admin'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<UserRole>), findsNothing);
      expect(find.text('Promote to question admin'), findsNothing);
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
    role: UserRole.superAdmin,
  ),
  bool settle = true,
}) async {
  final _FakeAuthService service = _FakeAuthService(profile);
  final _FakeAuthController controller = _FakeAuthController(
    profile: profile,
    service: service,
  );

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

/// [AuthController] exposing a canned profile without restoring a real session.
class _FakeAuthController extends AuthController {
  _FakeAuthController({
    required _Profile profile,
    required _FakeAuthService service,
  }) : _profile = profile,
       _service = service,
       _username = profile.username,
       _email = profile.email,
       _birthYear = profile.birthYear,
       _gender = profile.gender,
       _nationality = profile.nationality,
       _region = profile.region,
       _role = profile.role,
       super(authService: service);

  final _Profile _profile;
  final _FakeAuthService _service;
  final UserRole? _role;

  String? _username;
  String? _email;
  int? _birthYear;
  String? _gender;
  String? _nationality;
  String? _region;
  AuthError? _error;
  bool _isLoading = false;

  @override
  String? get username => _username;

  @override
  String? get email => _email;

  @override
  int? get birthYear => _birthYear;

  @override
  String? get gender => _gender;

  @override
  String? get nationality => _nationality;

  @override
  String? get region => _region;

  @override
  UserRole? get role => _role;

  @override
  List<Country> get countries => _profile.countries;

  @override
  List<Region> get regions => _profile.regions;

  @override
  AuthError? get error => _error;

  @override
  bool get isLoading => _isLoading;

  @override
  Future<bool> loadUserDetails() async {
    try {
      final User user = await _service.getCurrentUser('access-token');
      _applyProfile(user);
      notifyListeners();
      return true;
    } catch (_) {
      // The dialog falls back to the profile values restored from the session.
      return false;
    }
  }

  @override
  Future<bool> updateUser(UpdateUserRequest request) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final User user = await _service.updateCurrentUser(
        'access-token',
        request,
      );
      _applyProfile(user);
      _email = request.email;
      _gender = request.gender;
      _nationality = request.nationality;
      _region = request.region;
      return true;
    } on ApiException catch (error) {
      _error = AuthError('profileUpdateFailed', error.message);
      return false;
    } catch (error) {
      _error = AuthError('profileUpdateFailed', error.toString());
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Applies mutable profile fields but keeps the role snapshot read-only.
  void _applyProfile(User user) {
    _username = user.username;
    _email = user.email;
    _birthYear = user.birthYear;
    _gender = user.gender;
    _nationality = user.nationality;
    _region = user.region;
  }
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
