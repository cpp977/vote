import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/pages/account_locked_page.dart';
import 'package:vote/pages/admin_user_detail_page.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/admin_service.dart';

const String _targetId = 'target-id';
const String _promotionLabel = 'Promote to question admin';

AdminUserListItem _listItem({
  String username = 'alice',
  UserRole? role = UserRole.user,
  bool isActive = true,
}) => AdminUserListItem(
  id: _targetId,
  username: username,
  role: role,
  isActive: isActive,
);

User _user({
  String username = 'alice',
  UserRole? role = UserRole.user,
  bool isActive = true,
}) => User(
  id: _targetId,
  username: username,
  email: 'alice@example.com',
  role: role,
  birthYear: 1990,
  gender: 'w',
  nationality: 'DE',
  region: 'BE',
  isActive: isActive,
);

User _userFromListItem(AdminUserListItem item) => User(
  id: item.id,
  username: item.username,
  email: 'alice@example.com',
  role: item.role,
  isActive: item.isActive,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('AdminUserDetailPage', () {
    for (final UserRole? role in <UserRole?>[
      UserRole.user,
      UserRole.questionAdmin,
      null,
    ]) {
      testWidgets(
        '${role?.wireName ?? 'missing'} operator is denied direct entry with zero requests',
        (tester) async {
          final _DetailHarness harness = await _pumpPage(
            tester,
            operatorRole: role,
          );

          expect(find.byType(NotAuthorizedPage), findsOneWidget);
          expect(find.text('alice'), findsNothing);
          expect(harness.admin.requestCount, 0);
          expect(harness.auth.sessionSyncCalls, 0);
          expect(harness.auth.loadUserDetailsCalls, 0);
          expect(harness.auth.refreshSessionCalls, 0);
          expect(harness.auth.role, role);
        },
      );
    }

    testWidgets('loads and displays the full target details', (tester) async {
      final _DetailHarness harness = await _pumpPage(
        tester,
        listItem: _listItem(username: 'list-name', isActive: false),
        loadOutcomes: <Object>[_user(isActive: true)],
      );

      expect(harness.admin.getUserRequests, <String>[_targetId]);
      expect(harness.auth.sessionSyncCalls, 1);
      expect(find.text('list-name'), findsNothing);
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('alice@example.com'), findsOneWidget);
      expect(find.text('1990'), findsOneWidget);
      expect(find.text('User'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Inactive'), findsNothing);
    });

    testWidgets(
      'activation requires confirmation and updates only the target',
      (tester) async {
        final _DetailHarness harness = await _pumpPage(
          tester,
          listItem: _listItem(isActive: false),
        );

        await tester.tap(find.text('Activate'));
        await tester.pumpAndSettle();

        expect(find.text('Activate alice?'), findsOneWidget);
        expect(harness.admin.activationRequests, isEmpty);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(harness.admin.activationRequests, isEmpty);
        expect(harness.updatedUsers, isEmpty);

        await tester.tap(find.text('Activate'));
        await tester.pumpAndSettle();
        await _confirm(tester, 'Activate');

        expect(harness.admin.activationRequests, <String>[_targetId]);
        expect(harness.admin.deactivationRequests, isEmpty);
        expect(harness.updatedUsers, hasLength(1));
        expect(harness.updatedUsers.single.id, _targetId);
        expect(harness.updatedUsers.single.isActive, isTrue);
        expect(harness.updatedUsers.single.role, UserRole.user);
        expect(harness.auth.role, UserRole.superAdmin);
        expect(find.text('Active'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Deactivate'), findsOneWidget);
        expect(find.text('User activated'), findsOneWidget);
        await _clearSnackBars(tester);
      },
    );

    testWidgets('deactivation requires confirmation and updates the target', (
      tester,
    ) async {
      final _DetailHarness harness = await _pumpPage(tester);

      await tester.tap(find.text('Deactivate'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Deactivate alice? They will receive account-locked responses on protected requests.',
        ),
        findsOneWidget,
      );
      expect(harness.admin.deactivationRequests, isEmpty);

      await _confirm(tester, 'Deactivate');

      expect(harness.admin.deactivationRequests, <String>[_targetId]);
      expect(harness.admin.activationRequests, isEmpty);
      expect(harness.updatedUsers, hasLength(1));
      expect(harness.updatedUsers.single.id, _targetId);
      expect(harness.updatedUsers.single.isActive, isFalse);
      expect(harness.auth.role, UserRole.superAdmin);
      expect(find.text('Inactive'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Activate'), findsOneWidget);
      expect(find.text('User deactivated'), findsOneWidget);
      await _clearSnackBars(tester);
    });

    for (final UserRole role in UserRole.values) {
      testWidgets(
        '${role.wireName} target exposes only permitted role actions',
        (tester) async {
          final _DetailHarness harness = await _pumpPage(
            tester,
            listItem: _listItem(role: role),
          );

          final Finder promote = find.widgetWithText(
            OutlinedButton,
            _promotionLabel,
          );
          expect(
            promote,
            role == UserRole.user ? findsOneWidget : findsNothing,
          );
          expect(
            find.byWidgetPredicate(
              (Widget widget) =>
                  widget is DropdownButton<dynamic> ||
                  widget is DropdownButtonFormField<dynamic>,
            ),
            findsNothing,
            reason: 'There must be no generic role editor',
          );
          expect(find.byType(TextFormField), findsNothing);
          expect(find.textContaining('Demote'), findsNothing);
          expect(find.text('Promote to super admin'), findsNothing);
          expect(harness.admin.promotionRequests, isEmpty);
        },
      );
    }

    testWidgets(
      'promotion confirmation updates the target callback but not the operator',
      (tester) async {
        final _DetailHarness harness = await _pumpPage(tester);

        await tester.tap(find.text(_promotionLabel));
        await tester.pumpAndSettle();

        expect(find.text('Promote alice to question admin?'), findsOneWidget);
        expect(harness.admin.promotionRequests, isEmpty);
        await _confirm(tester, _promotionLabel);

        expect(harness.admin.promotionRequests, <String>[_targetId]);
        expect(harness.admin.getUserRequests, <String>[_targetId]);
        expect(harness.updatedUsers, hasLength(1));
        expect(harness.updatedUsers.single.id, _targetId);
        expect(harness.updatedUsers.single.role, UserRole.questionAdmin);
        expect(harness.auth.role, UserRole.superAdmin);
        expect(harness.auth.loadUserDetailsCalls, 0);
        expect(harness.auth.refreshSessionCalls, 0);
        expect(find.text('Question admin'), findsOneWidget);
        expect(find.text(_promotionLabel), findsNothing);
        expect(
          find.text(
            'alice is now a question admin. They must log in again or refresh before the new permissions apply.',
          ),
          findsOneWidget,
        );
        await _clearSnackBars(tester);
      },
    );

    testWidgets('a missing detail invokes the list refresh callback', (
      tester,
    ) async {
      final _DetailHarness harness = await _pumpPage(
        tester,
        loadOutcomes: <Object>[const AdminException('Not found', 404)],
      );

      expect(harness.admin.getUserRequests, <String>[_targetId]);
      expect(harness.userRemovedCalls, 1);
      expect(harness.updatedUsers, isEmpty);
    });

    testWidgets('promotion 404 invokes the list refresh callback', (
      tester,
    ) async {
      final _DetailHarness harness = await _pumpPage(
        tester,
        promotionFailure: const AdminException('Not found', 404),
      );

      await tester.tap(find.text(_promotionLabel));
      await tester.pumpAndSettle();
      await _confirm(tester, _promotionLabel);

      expect(harness.admin.promotionRequests, <String>[_targetId]);
      expect(harness.admin.getUserRequests, <String>[_targetId]);
      expect(harness.userRemovedCalls, 1);
      expect(harness.updatedUsers, isEmpty);
      expect(harness.auth.role, UserRole.superAdmin);
    });

    testWidgets('promotion 409 reloads the target', (tester) async {
      final _DetailHarness harness = await _pumpPage(
        tester,
        loadOutcomes: <Object>[
          _user(),
          _user(role: UserRole.superAdmin),
        ],
        promotionFailure: const AdminException(
          'Super admins cannot change',
          409,
        ),
      );

      await tester.tap(find.text(_promotionLabel));
      await tester.pumpAndSettle();
      await _confirm(tester, _promotionLabel);

      expect(harness.admin.promotionRequests, <String>[_targetId]);
      expect(harness.admin.getUserRequests, <String>[_targetId, _targetId]);
      expect(harness.auth.sessionSyncCalls, 2);
      expect(harness.updatedUsers, hasLength(1));
      expect(harness.updatedUsers.single.id, _targetId);
      expect(harness.updatedUsers.single.role, UserRole.superAdmin);
      expect(harness.userRemovedCalls, 0);
      expect(find.text('Super admin'), findsOneWidget);
      expect(find.text(_promotionLabel), findsNothing);
      expect(
        find.text('This user cannot be promoted. Refreshing the user details.'),
        findsOneWidget,
      );
      await _clearSnackBars(tester);
    });

    testWidgets(
      'promotion 403 shows not authorized without changing the operator role',
      (tester) async {
        final _DetailHarness harness = await _pumpPage(
          tester,
          promotionFailure: const AdminException('Forbidden', 403),
        );

        await tester.tap(find.text(_promotionLabel));
        await tester.pumpAndSettle();
        await _confirm(tester, _promotionLabel);

        expect(find.byType(NotAuthorizedPage), findsOneWidget);
        expect(
          find.text('Your current role does not allow access to this area.'),
          findsOneWidget,
        );
        expect(harness.auth.role, UserRole.superAdmin);
        expect(harness.auth.isSuperAdmin, isTrue);
        expect(harness.auth.loadUserDetailsCalls, 1);
        expect(harness.auth.refreshSessionCalls, 0);
        expect(harness.auth.sessionSyncCalls, 1);
        expect(harness.admin.getUserRequests, <String>[_targetId]);
        expect(harness.updatedUsers, isEmpty);
        expect(harness.userRemovedCalls, 0);
      },
    );

    testWidgets('initial detail loading is visible before data arrives', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _DetailHarness harness = await _pumpPage(
        tester,
        loadGate: gate,
        settle: false,
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('alice'), findsNothing);
      expect(harness.admin.getUserRequests, <String>[_targetId]);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('alice@example.com'), findsOneWidget);
    });

    for (final Object failure in <Object>[
      const AdminException('Unavailable', 500),
      StateError('malformed response'),
    ]) {
      testWidgets('detail load failure $failure can be retried', (
        tester,
      ) async {
        final _DetailHarness harness = await _pumpPage(
          tester,
          loadOutcomes: <Object>[failure, _user()],
        );

        expect(find.text('Failed to load user details'), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);

        await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
        await tester.pumpAndSettle();

        expect(harness.admin.getUserRequests, <String>[_targetId, _targetId]);
        expect(find.text('Failed to load user details'), findsNothing);
        expect(find.text('alice@example.com'), findsOneWidget);
      });
    }

    testWidgets('detail 403 can reconcile the session and reload', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController()
        ..refreshResult = AuthRefreshResult.success;
      final _DetailHarness harness = await _pumpPage(
        tester,
        auth: auth,
        loadOutcomes: <Object>[const AdminException('Forbidden', 403), _user()],
      );

      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
      await tester.pumpAndSettle();

      expect(auth.refreshStatusCalls, 1);
      expect(harness.admin.getUserRequests, <String>[_targetId, _targetId]);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(find.text('alice@example.com'), findsOneWidget);
    });

    for (final int status in <int>[401, 423]) {
      testWidgets('detail load status $status follows its session outcome', (
        tester,
      ) async {
        final _FakeAuthController auth = _FakeAuthController();
        final _DetailHarness harness = await _pumpPage(
          tester,
          auth: auth,
          loadOutcomes: <Object>[AdminException('Stopped', status)],
        );

        expect(harness.admin.getUserRequests, <String>[_targetId]);
        expect(auth.sessionSyncCalls, 0);
        if (status == 401) {
          expect(auth.logoutCalls, 1);
          expect(auth.showLoginPage, isTrue);
          expect(find.byType(LoginPage), findsOneWidget);
        } else {
          expect(auth.logoutCalls, 0);
          expect(find.text('Failed to load user details'), findsNothing);
          expect(find.text('alice'), findsOneWidget);
        }
      });
    }

    testWidgets('a role rotated during detail loading fails closed', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController()
        ..reconcileRole = true
        ..roleAfterSync = UserRole.questionAdmin;
      final _DetailHarness harness = await _pumpPage(tester, auth: auth);

      expect(harness.admin.getUserRequests, <String>[_targetId]);
      expect(auth.role, UserRole.questionAdmin);
      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(find.text('alice@example.com'), findsNothing);
    });

    testWidgets('unauthenticated and locked operators fail closed', (
      tester,
    ) async {
      final _FakeAuthController loggedOut = _FakeAuthController()
        ..authenticated = false;
      final _DetailHarness loggedOutHarness = await _pumpPage(
        tester,
        auth: loggedOut,
      );
      expect(find.byType(LoginPage), findsOneWidget);
      expect(loggedOutHarness.admin.requestCount, 0);

      final _FakeAuthController locked = _FakeAuthController()
        ..accountLocked = true;
      final _DetailHarness lockedHarness = await _pumpPage(
        tester,
        auth: locked,
      );
      expect(find.byType(AccountLockedPage), findsOneWidget);
      expect(lockedHarness.admin.requestCount, 0);
    });

    for (final String action in <String>['activate', 'deactivate']) {
      for (final Object failure in <Object>[
        const AdminException('', 500),
        StateError('offline'),
      ]) {
        testWidgets('$action failure $failure keeps the target unchanged', (
          tester,
        ) async {
          final bool activate = action == 'activate';
          final String label = activate ? 'Activate' : 'Deactivate';
          final _DetailHarness harness = await _pumpPage(
            tester,
            listItem: _listItem(isActive: !activate),
            activationFailure: activate ? failure : null,
            deactivationFailure: activate ? null : failure,
          );

          await tester.tap(find.widgetWithText(FilledButton, label));
          await tester.pumpAndSettle();
          await _confirm(tester, label);

          final String message = activate
              ? 'Failed to activate user'
              : 'Failed to deactivate user';
          expect(find.text(message), findsOneWidget);
          expect(harness.updatedUsers, isEmpty);
          expect(harness.userRemovedCalls, 0);
          expect(harness.admin.activationRequests.length, activate ? 1 : 0);
          expect(harness.admin.deactivationRequests.length, activate ? 0 : 1);
          expect(
            tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, label))
                .onPressed,
            isNotNull,
            reason: 'the mutation lock is released after an error',
          );
          await _clearSnackBars(tester);
        });
      }
    }

    for (final int status in <int>[401, 423]) {
      testWidgets('activation status $status follows its session outcome', (
        tester,
      ) async {
        final _DetailHarness harness = await _pumpPage(
          tester,
          listItem: _listItem(isActive: false),
          activationFailure: AdminException('Stopped', status),
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Activate'));
        await tester.pumpAndSettle();
        await _confirm(tester, 'Activate');

        expect(harness.admin.activationRequests, <String>[_targetId]);
        expect(harness.updatedUsers, isEmpty);
        if (status == 401) {
          expect(harness.auth.logoutCalls, 1);
          expect(harness.auth.showLoginPage, isTrue);
          expect(find.byType(LoginPage), findsOneWidget);
        } else {
          expect(harness.auth.logoutCalls, 0);
          expect(find.text('Failed to activate user'), findsNothing);
          expect(find.widgetWithText(FilledButton, 'Activate'), findsOneWidget);
        }
      });
    }

    for (final Object failure in <Object>[
      const AdminException('', 500),
      StateError('offline'),
    ]) {
      testWidgets('promotion failure $failure shows the fallback', (
        tester,
      ) async {
        final _DetailHarness harness = await _pumpPage(
          tester,
          promotionFailure: failure,
        );

        await tester.tap(find.text(_promotionLabel));
        await tester.pumpAndSettle();
        await _confirm(tester, _promotionLabel);

        expect(find.text('Failed to promote user'), findsOneWidget);
        expect(harness.admin.promotionRequests, <String>[_targetId]);
        expect(harness.admin.getUserRequests, <String>[_targetId]);
        expect(harness.updatedUsers, isEmpty);
        expect(harness.auth.role, UserRole.superAdmin);
        await _clearSnackBars(tester);
      });
    }

    testWidgets('a pending activation disables duplicate mutations', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _DetailHarness harness = await _pumpPage(
        tester,
        listItem: _listItem(isActive: false),
        activationGate: gate,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Activate'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Activate'),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(harness.admin.activationRequests, <String>[_targetId]);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Activate'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, _promotionLabel),
            )
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(harness.updatedUsers, hasLength(1));
      expect(find.text('Active'), findsOneWidget);
      await _clearSnackBars(tester);
    });

    for (final MapEntry<String, String> gender in <MapEntry<String, String>>[
      const MapEntry('m', 'Male'),
      const MapEntry('d', 'Diverse'),
      const MapEntry('x', 'x'),
    ]) {
      testWidgets(
        'detail renders gender ${gender.key} and optional fallbacks',
        (tester) async {
          final _FakeAuthController auth = _FakeAuthController()
            ..regionsValue = <Region>[
              const Region(code: 'BE', name: 'Berlin', countryCode: 'DE'),
            ];
          await _pumpPage(
            tester,
            auth: auth,
            loadOutcomes: <Object>[
              User(
                id: _targetId,
                username: '',
                email: '',
                role: UserRole.user,
                gender: gender.key,
                region: 'BE',
              ),
            ],
          );

          expect(find.text('?'), findsOneWidget);
          expect(find.text(gender.value), findsOneWidget);
          expect(find.text('Berlin'), findsOneWidget);
          expect(find.text('Not available'), findsNWidgets(3));
        },
      );
    }
  });
}

Future<void> _confirm(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, label),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _clearSnackBars(WidgetTester tester) async {
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .clearSnackBars();
  await tester.pumpAndSettle();
}

class _DetailHarness {
  _DetailHarness(this.admin, this.auth);

  final _FakeAdminService admin;
  final _FakeAuthController auth;
  final List<User> updatedUsers = <User>[];
  int userRemovedCalls = 0;
}

Future<_DetailHarness> _pumpPage(
  WidgetTester tester, {
  AdminUserListItem? listItem,
  List<Object>? loadOutcomes,
  Object? activationFailure,
  Object? deactivationFailure,
  Object? promotionFailure,
  UserRole? operatorRole = UserRole.superAdmin,
  _FakeAuthController? auth,
  Completer<void>? loadGate,
  Completer<void>? activationGate,
  bool settle = true,
}) async {
  final AdminUserListItem item = listItem ?? _listItem();
  final _FakeAdminService admin =
      _FakeAdminService(
          item,
          loadOutcomes: loadOutcomes,
          activationFailure: activationFailure,
          deactivationFailure: deactivationFailure,
          promotionFailure: promotionFailure,
        )
        ..loadGate = loadGate
        ..activationGate = activationGate;
  final _FakeAuthController controller =
      auth ?? _FakeAuthController(role: operatorRole);
  final _DetailHarness harness = _DetailHarness(admin, controller);
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: controller),
        ChangeNotifierProvider<ConfigurationController>(
          create: (_) => ConfigurationController(),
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
        home: AdminUserDetailPage(
          user: item,
          adminService: admin,
          onUserUpdated: harness.updatedUsers.add,
          onUserRemoved: () => harness.userRemovedCalls++,
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  // Initial detail loads synchronize the parent too; record mutation callbacks separately.
  harness.updatedUsers.clear();
  return harness;
}

/// Operator-session double with explicit reconciliation and logout outcomes.
class _FakeAuthController extends AuthController {
  _FakeAuthController({this.role = UserRole.superAdmin});

  @override
  UserRole? role;
  bool authenticated = true;
  bool accountLocked = false;
  bool reconcileRole = false;
  UserRole? roleAfterSync;
  AuthRefreshResult refreshResult = AuthRefreshResult.retryable;
  List<Region> regionsValue = const <Region>[];

  int sessionSyncCalls = 0;
  int loadUserDetailsCalls = 0;
  int refreshSessionCalls = 0;
  int refreshStatusCalls = 0;
  int logoutCalls = 0;
  @override
  bool showLoginPage = false;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isAccountLocked => accountLocked;

  @override
  bool get isLoading => false;

  @override
  String? get username => 'operator';

  @override
  bool get canModerateQuestions =>
      !accountLocked &&
      (role == UserRole.questionAdmin || role == UserRole.superAdmin);

  @override
  bool get isSuperAdmin => !accountLocked && role == UserRole.superAdmin;

  @override
  List<Region> get regions => regionsValue;

  @override
  Future<bool> syncSessionFromStorage() async {
    sessionSyncCalls++;
    if (reconcileRole) {
      role = roleAfterSync;
      notifyListeners();
    }
    return true;
  }

  @override
  Future<bool> loadUserDetails() async {
    loadUserDetailsCalls++;
    notifyListeners();
    return true;
  }

  @override
  Future<bool> refreshSession() async {
    refreshSessionCalls++;
    return false;
  }

  @override
  Future<AuthRefreshResult> refreshSessionWithStatus() async {
    refreshStatusCalls++;
    return refreshResult;
  }

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    this.showLoginPage = showLoginPage;
    authenticated = false;
    notifyListeners();
  }
}

/// Target-service double with canned outcomes and no HTTP-capable call path.
class _FakeAdminService extends AdminService {
  _FakeAdminService(
    AdminUserListItem item, {
    this.loadOutcomes,
    this.activationFailure,
    this.deactivationFailure,
    this.promotionFailure,
  }) : _target = _userFromListItem(item);

  User _target;
  final List<Object>? loadOutcomes;
  final Object? activationFailure;
  final Object? deactivationFailure;
  final Object? promotionFailure;
  Completer<void>? loadGate;
  Completer<void>? activationGate;

  final List<String> listRequests = <String>[];
  final List<String> getUserRequests = <String>[];
  final List<String> activationRequests = <String>[];
  final List<String> deactivationRequests = <String>[];
  final List<String> promotionRequests = <String>[];

  int get requestCount =>
      listRequests.length +
      getUserRequests.length +
      activationRequests.length +
      deactivationRequests.length +
      promotionRequests.length;

  @override
  Future<List<AdminUserListItem>> getUsers() async {
    listRequests.add('list');
    throw StateError('Unexpected user-list request');
  }

  @override
  Future<User> getUser(String id) async {
    getUserRequests.add(id);
    final Completer<void>? gate = loadGate;
    if (gate != null) await gate.future;
    final List<Object>? outcomes = loadOutcomes;
    if (outcomes != null && outcomes.isNotEmpty) {
      final int requestIndex = getUserRequests.length - 1;
      final int outcomeIndex = requestIndex < outcomes.length
          ? requestIndex
          : outcomes.length - 1;
      final Object outcome = outcomes[outcomeIndex];
      if (outcome is! User) throw outcome;
      _target = outcome;
    }
    return _target;
  }

  @override
  Future<User> activateUser(String id) async {
    activationRequests.add(id);
    final Completer<void>? gate = activationGate;
    if (gate != null) await gate.future;
    final Object? failure = activationFailure;
    if (failure != null) throw failure;
    _target = _target.copyWith(isActive: true);
    return _target;
  }

  @override
  Future<User> deactivateUser(String id) async {
    deactivationRequests.add(id);
    final Object? failure = deactivationFailure;
    if (failure != null) throw failure;
    _target = _target.copyWith(isActive: false);
    return _target;
  }

  @override
  Future<AdminUserPromotion> promoteToQuestionAdmin(String id) async {
    promotionRequests.add(id);
    final Object? failure = promotionFailure;
    if (failure != null) throw failure;
    return AdminUserPromotion(
      id: id,
      username: _target.username,
      role: UserRole.questionAdmin,
      message: 'User promoted to question admin',
    );
  }
}
