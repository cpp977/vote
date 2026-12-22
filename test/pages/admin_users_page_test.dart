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
import 'package:vote/pages/admin_users_page.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/admin_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('AdminUsersPage', () {
    testWidgets('parses and displays username, role, and active state', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController();
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: auth,
        responseJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'user-1',
            'username': 'alice',
            'role': 'user',
            'is_active': true,
          },
          <String, dynamic>{
            'id': 'user-2',
            'username': 'bob',
            'role': 'question_admin',
            'is_active': false,
          },
          <String, dynamic>{
            'id': 'user-3',
            'username': 'carol',
            'role': 'super_admin',
            'is_active': true,
          },
        ],
      );

      expect(admin.requests, <String>['list']);
      expect(admin.parsedUsers, hasLength(3));
      expect(admin.parsedUsers[0].id, 'user-1');
      expect(admin.parsedUsers[0].username, 'alice');
      expect(admin.parsedUsers[0].role, UserRole.user);
      expect(admin.parsedUsers[0].isActive, isTrue);
      expect(admin.parsedUsers[1].role, UserRole.questionAdmin);
      expect(admin.parsedUsers[1].isActive, isFalse);
      expect(admin.parsedUsers[2].role, UserRole.superAdmin);

      expect(find.text('alice'), findsOneWidget);
      expect(find.text('bob'), findsOneWidget);
      expect(find.text('carol'), findsOneWidget);
      expect(find.text('Role: User'), findsOneWidget);
      expect(find.text('Role: Question admin'), findsOneWidget);
      expect(find.text('Role: Super admin'), findsOneWidget);
      expect(find.text('Active'), findsNWidgets(2));
      expect(find.text('Inactive'), findsOneWidget);
      expect(auth.role, UserRole.superAdmin);
      expect(auth.sessionSyncCalls, 1);
    });

    testWidgets('loading, empty, and manual reload states are visible', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final List<Map<String, dynamic>> responseJson = <Map<String, dynamic>>[];
      final _FakeAdminService admin = await _pumpPage(
        tester,
        responseJson: responseJson,
        loadGate: gate,
        settle: false,
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find
                  .ancestor(
                    of: find.byIcon(Icons.refresh).first,
                    matching: find.byType(IconButton),
                  )
                  .first,
            )
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('There are no users to display.'), findsOneWidget);
      expect(admin.requests, <String>['list']);

      responseJson.add(<String, dynamic>{
        'id': 'user-1',
        'username': 'alice',
        'role': 'user',
        'is_active': true,
      });
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();

      expect(admin.requests, <String>['list', 'list']);
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('There are no users to display.'), findsNothing);
    });

    for (final Object failure in <Object>[
      const AdminException('Unavailable', 500),
      StateError('malformed response'),
    ]) {
      testWidgets('load failure $failure shows an error and retries', (
        tester,
      ) async {
        final _FakeAdminService admin = await _pumpPage(
          tester,
          responseJson: <Map<String, dynamic>>[],
          loadOutcomes: <Object>[
            failure,
            <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'user-1',
                'username': 'alice',
                'role': 'user',
                'is_active': true,
              },
            ],
          ],
        );

        expect(find.text('Failed to load users'), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);
        expect(find.text('alice'), findsNothing);

        await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
        await tester.pumpAndSettle();

        expect(admin.requests, <String>['list', 'list']);
        expect(find.text('Failed to load users'), findsNothing);
        expect(find.text('alice'), findsOneWidget);
      });
    }

    testWidgets('a forbidden response can refresh the session and retry', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController()
        ..refreshResult = AuthRefreshResult.success;
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: auth,
        responseJson: <Map<String, dynamic>>[],
        loadOutcomes: <Object>[
          const AdminException('Forbidden', 403),
          <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'user-1',
              'username': 'alice',
              'role': 'user',
              'is_active': true,
            },
          ],
        ],
      );

      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(
        find.text('Your current role does not allow access to this area.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
      await tester.pumpAndSettle();

      expect(auth.refreshStatusCalls, 1);
      expect(admin.requests, <String>['list', 'list']);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(find.text('alice'), findsOneWidget);
    });

    for (final int status in <int>[401, 423]) {
      testWidgets('load status $status follows its session outcome', (
        tester,
      ) async {
        final _FakeAuthController auth = _FakeAuthController();
        final _FakeAdminService admin = await _pumpPage(
          tester,
          auth: auth,
          responseJson: <Map<String, dynamic>>[],
          loadOutcomes: <Object>[AdminException('Stopped', status)],
        );

        expect(admin.requests, <String>['list']);
        expect(auth.sessionSyncCalls, 0);
        if (status == 401) {
          expect(auth.logoutCalls, 1);
          expect(auth.lastLogoutShowLoginPage, isTrue);
          expect(find.byType(LoginPage), findsOneWidget);
        } else {
          expect(auth.logoutCalls, 0);
          expect(find.text('There are no users to display.'), findsOneWidget);
          expect(find.text('Failed to load users'), findsNothing);
        }
      });
    }

    testWidgets('a role rotated during loading is reconciled before display', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController()
        ..reconcileRole = true
        ..roleAfterSync = UserRole.user;
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: auth,
        responseJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'user-1',
            'username': 'alice',
            'role': 'user',
            'is_active': true,
          },
        ],
      );

      expect(admin.requests, <String>['list']);
      expect(auth.sessionSyncCalls, 1);
      expect(auth.role, UserRole.user);
      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(find.text('alice'), findsNothing);
    });

    testWidgets('unauthenticated and locked sessions fail closed', (
      tester,
    ) async {
      final _FakeAuthController loggedOut = _FakeAuthController()
        ..authenticated = false;
      final _FakeAdminService loggedOutAdmin = await _pumpPage(
        tester,
        auth: loggedOut,
        responseJson: <Map<String, dynamic>>[],
      );
      expect(find.byType(LoginPage), findsOneWidget);
      expect(loggedOutAdmin.requests, isEmpty);

      final _FakeAuthController locked = _FakeAuthController()
        ..accountLocked = true;
      final _FakeAdminService lockedAdmin = await _pumpPage(
        tester,
        auth: locked,
        responseJson: <Map<String, dynamic>>[],
      );
      expect(find.byType(AccountLockedPage), findsOneWidget);
      expect(lockedAdmin.requests, isEmpty);
    });

    testWidgets('detail activation updates the originating list row', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        responseJson: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'user-1',
            'username': 'alice',
            'role': 'user',
            'is_active': false,
          },
        ],
      );

      await tester.tap(find.text('alice'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminUserDetailPage), findsOneWidget);
      expect(admin.requests, <String>['list', 'detail:user-1']);

      await tester.tap(find.widgetWithText(FilledButton, 'Activate'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Activate'),
        ),
      );
      await tester.pumpAndSettle();
      expect(admin.requests, contains('activate:user-1'));

      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.byType(AdminUserDetailPage), findsNothing);
      expect(find.byType(AdminUsersPage), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Inactive'), findsNothing);
    });

    for (final UserRole? role in <UserRole?>[
      UserRole.user,
      UserRole.questionAdmin,
      null,
    ]) {
      testWidgets(
        '${role?.wireName ?? 'missing'} role is denied direct entry with zero requests',
        (tester) async {
          final _FakeAuthController auth = _FakeAuthController(role: role);
          final _FakeAdminService admin = await _pumpPage(
            tester,
            auth: auth,
            responseJson: <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'user-1',
                'username': 'alice',
                'role': 'user',
                'is_active': true,
              },
            ],
          );

          expect(find.byType(NotAuthorizedPage), findsOneWidget);
          expect(find.text('alice'), findsNothing);
          expect(admin.requests, isEmpty);
          expect(auth.sessionSyncCalls, 0);
          expect(auth.loadUserDetailsCalls, 0);
          expect(auth.refreshSessionCalls, 0);
          expect(auth.role, role);
        },
      );
    }
  });
}

Future<_FakeAdminService> _pumpPage(
  WidgetTester tester, {
  required List<Map<String, dynamic>> responseJson,
  _FakeAuthController? auth,
  List<Object>? loadOutcomes,
  Completer<void>? loadGate,
  bool settle = true,
}) async {
  final _FakeAdminService admin = _FakeAdminService(
    responseJson,
    loadOutcomes: loadOutcomes,
  )..loadGate = loadGate;
  final _FakeAuthController controller = auth ?? _FakeAuthController();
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
        home: AdminUsersPage(onNavigate: (_, _) {}, adminService: admin),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return admin;
}

/// Session double with mutable reconciliation outcomes and no backend access.
class _FakeAuthController extends AuthController {
  _FakeAuthController({this.role = UserRole.superAdmin});

  @override
  UserRole? role;
  bool authenticated = true;
  bool accountLocked = false;
  bool reconcileRole = false;
  UserRole? roleAfterSync;
  AuthRefreshResult refreshResult = AuthRefreshResult.retryable;

  int sessionSyncCalls = 0;
  int loadUserDetailsCalls = 0;
  int refreshSessionCalls = 0;
  int refreshStatusCalls = 0;
  int logoutCalls = 0;
  bool? lastLogoutShowLoginPage;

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
  List<Region> get regions => const <Region>[];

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
    lastLogoutShowLoginPage = showLoginPage;
    authenticated = false;
    notifyListeners();
  }
}

/// User-service double with canned list outcomes and offline detail actions.
class _FakeAdminService extends AdminService {
  _FakeAdminService(this.responseJson, {List<Object>? loadOutcomes})
    : loadOutcomes = loadOutcomes ?? <Object>[responseJson];

  final List<Map<String, dynamic>> responseJson;
  final List<Object> loadOutcomes;
  final List<String> requests = <String>[];
  List<AdminUserListItem> parsedUsers = <AdminUserListItem>[];
  Completer<void>? loadGate;

  @override
  Future<List<AdminUserListItem>> getUsers() async {
    requests.add('list');
    final Completer<void>? gate = loadGate;
    if (gate != null) await gate.future;
    final int requestIndex =
        requests.where((String r) => r == 'list').length - 1;
    final Object outcome =
        loadOutcomes[requestIndex < loadOutcomes.length
            ? requestIndex
            : loadOutcomes.length - 1];
    if (outcome is! List<Map<String, dynamic>>) throw outcome;
    parsedUsers = outcome
        .map((Map<String, dynamic> json) => AdminUserListItem.fromJson(json))
        .toList(growable: false);
    return parsedUsers;
  }

  AdminUserListItem _item(String id) => parsedUsers.firstWhere(
    (AdminUserListItem item) => item.id == id,
    orElse: () => AdminUserListItem(
      id: id,
      username: 'missing',
      role: UserRole.user,
      isActive: false,
    ),
  );

  User _detail(AdminUserListItem item) => User(
    id: item.id,
    username: item.username,
    email: '${item.username}@example.com',
    role: item.role,
    isActive: item.isActive,
  );

  @override
  Future<User> getUser(String id) async {
    requests.add('detail:$id');
    return _detail(_item(id));
  }

  @override
  Future<User> activateUser(String id) async {
    requests.add('activate:$id');
    return _detail(_item(id).copyWith(isActive: true));
  }

  @override
  Future<User> deactivateUser(String id) async {
    requests.add('deactivate:$id');
    return _detail(_item(id).copyWith(isActive: false));
  }

  @override
  Future<AdminUserPromotion> promoteToQuestionAdmin(String id) async {
    requests.add('promote:$id');
    final AdminUserListItem item = _item(id);
    return AdminUserPromotion(
      id: id,
      username: item.username,
      role: UserRole.questionAdmin,
      message: 'Promoted',
    );
  }
}
