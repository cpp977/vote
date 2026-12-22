import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/maintenance_window.dart';
import 'package:vote/pages/admin_maintenance_page.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/admin_service.dart';
import 'package:vote/utils/maintenance_period.dart';
import 'package:vote/widgets/maintenance_window_dialog.dart';

/// A window that has not opened yet.
MaintenanceWindow _upcoming({int id = 1}) => MaintenanceWindow(
  id: id,
  startsAt: DateTime.now().add(const Duration(hours: 1)),
  endsAt: DateTime.now().add(const Duration(hours: 2)),
);

/// A window that is open right now.
MaintenanceWindow _running({int id = 2}) => MaintenanceWindow(
  id: id,
  startsAt: DateTime.now().subtract(const Duration(minutes: 30)),
  endsAt: DateTime.now().add(const Duration(minutes: 30)),
);

/// A window that is over.
MaintenanceWindow _past({int id = 3}) => MaintenanceWindow(
  id: id,
  startsAt: DateTime.now().subtract(const Duration(hours: 2)),
  endsAt: DateTime.now().subtract(const Duration(hours: 1)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AdminMaintenancePage', () {
    testWidgets('regular user is not authorized and makes no admin calls', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: _FakeAuthController(role: UserRole.user),
      );

      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(admin.callCount, 0);
    });

    testWidgets('question admin is not authorized and makes no admin calls', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: _FakeAuthController(role: UserRole.questionAdmin),
      );

      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(admin.callCount, 0);
    });

    testWidgets('missing session shows login and makes no admin calls', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        auth: _FakeAuthController(authenticated: false, role: null),
        textScale: 0.5,
      );

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(admin.callCount, 0);
    });

    testWidgets(
      'forbidden list shows not authorized without logout or refresh',
      (tester) async {
        final _FakeAuthController auth = _FakeAuthController();
        final _FakeAdminService admin = await _pumpPage(
          tester,
          loadFailure: const AdminException('Forbidden', 403),
          auth: auth,
        );
        await tester.pump();

        expect(find.byType(NotAuthorizedPage), findsOneWidget);
        expect(auth.logoutCalls, 0);
        expect(auth.refreshCalls, 0);
        expect(auth.sessionSyncCalls, 0);
        expect(auth.showLoginPage, isFalse);
        expect(admin.includePastRequests, <bool>[false]);
      },
    );

    testWidgets('shows every window with its status', (tester) async {
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(), _running(), _past()],
      );

      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Past'), findsOneWidget);
      // The period of each window is rendered in the user's time zone.
      expect(find.textContaining('Period:'), findsNWidgets(3));
    });

    testWidgets('offers to cancel only the windows that have not elapsed', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(), _running(), _past()],
      );

      // One cancel button per window that can still announce something.
      expect(
        find.widgetWithText(TextButton, 'Cancel window'),
        findsNWidgets(2),
      );
    });

    testWidgets('asks for the history when the toggle is tapped', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming()],
      );
      expect(admin.includePastRequests, <bool>[false]);

      await tester.tap(find.byIcon(Icons.history));
      await tester.pumpAndSettle();

      expect(admin.includePastRequests, <bool>[false, true]);
    });

    testWidgets('announces a window with the period the dialog returns', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(tester);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Plan maintenance'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(admin.created, hasLength(1));
      // The dialog proposes the next hour, so the window lies in the future.
      expect(admin.created.single.startsAt.isAfter(DateTime.now()), isTrue);
      expect(
        admin.created.single.endsAt.isAfter(admin.created.single.startsAt),
        isTrue,
      );
      expect(find.text('Maintenance window saved'), findsOneWidget);
    });

    testWidgets('corrects a window when its card is tapped', (tester) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 11)],
      );

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit window'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(admin.updated, hasLength(1));
      expect(admin.updated.single.id, 11);
    });

    testWidgets('withdraws a window after the confirmation', (tester) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 12)],
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel this window?'), findsOneWidget);

      // The confirmation's button carries the same label as the card's, so it
      // is looked up inside the dialog.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pumpAndSettle();

      expect(admin.cancelled, <int>[12]);
      expect(find.text('Maintenance window cancelled'), findsOneWidget);
    });

    testWidgets('keeps the window when the confirmation is dismissed', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 13)],
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(admin.cancelled, isEmpty);
    });

    testWidgets('reports the reason the backend refused the window', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        saveFailure: const AdminException(
          'an active maintenance window already covers this period',
          409,
        ),
      );

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('an active maintenance window already covers this period'),
        findsOneWidget,
      );
    });

    testWidgets(
      'reopens a rejected update with its values and accepts a correction',
      (tester) async {
        final DateTime now = DateTime.now();
        final DateTime rejectedStartsAt = DateTime(
          now.year,
          now.month,
          15,
          10,
          15,
        );
        final DateTime rejectedEndsAt = DateTime(
          now.year,
          now.month,
          16,
          12,
          45,
        );
        const String message = 'The backend rejected this period.';
        final _FakeAdminService admin = await _pumpPage(
          tester,
          windows: <MaintenanceWindow>[
            MaintenanceWindow(
              id: 31,
              startsAt: rejectedStartsAt.toUtc(),
              endsAt: rejectedEndsAt.toUtc(),
            ),
          ],
          saveFailureQueue: <AdminException>[
            const AdminException(message, 400),
          ],
        );

        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(admin.updated, hasLength(1));
        expect(
          admin.updated.single.startsAt.microsecondsSinceEpoch,
          rejectedStartsAt.microsecondsSinceEpoch,
        );
        expect(
          admin.updated.single.endsAt.microsecondsSinceEpoch,
          rejectedEndsAt.microsecondsSinceEpoch,
        );

        final Finder dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.text('Edit window')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dialog, matching: find.text(message)),
          findsOneWidget,
        );
        final MaterialLocalizations material = MaterialLocalizations.of(
          tester.element(dialog),
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              formatMaintenanceInstant(material, rejectedStartsAt),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              formatMaintenanceInstant(material, rejectedEndsAt),
            ),
          ),
          findsOneWidget,
        );

        // Correct only the start. Confirming the pickers keeps its time and
        // leaves the rejected end untouched.
        final Finder startRow = find.ancestor(
          of: find.text('Starts'),
          matching: find.byType(InkWell),
        );
        await tester.ensureVisible(startRow);
        await tester.pumpAndSettle();
        await tester.tap(startRow);
        await tester.pumpAndSettle();
        final Finder datePicker = find.byType(DatePickerDialog);
        await tester.tap(
          find.descendant(of: datePicker, matching: find.text('14')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: datePicker, matching: find.text('OK')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(TimePickerDialog),
            matching: find.text('OK'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        final DateTime correctedStartsAt = DateTime(
          now.year,
          now.month,
          14,
          rejectedStartsAt.hour,
          rejectedStartsAt.minute,
        );
        expect(admin.updated, hasLength(2));
        expect(admin.updated[1].id, 31);
        expect(
          admin.updated[1].startsAt.microsecondsSinceEpoch,
          correctedStartsAt.microsecondsSinceEpoch,
        );
        expect(
          admin.updated[1].endsAt.microsecondsSinceEpoch,
          rejectedEndsAt.microsecondsSinceEpoch,
        );
        expect(find.byType(AlertDialog), findsNothing);
      },
    );

    testWidgets(
      'cancelling the editor reopened after a 400 does not save again',
      (tester) async {
        const String message = 'Choose a future start.';
        final _FakeAdminService admin = await _pumpPage(
          tester,
          saveFailureQueue: <AdminException>[
            const AdminException(message, 400),
          ],
        );

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(admin.created, hasLength(1));
        final MaintenanceWindowPeriod rejected = admin.created.single;
        final Finder dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.text(message)),
          findsOneWidget,
        );
        final MaterialLocalizations material = MaterialLocalizations.of(
          tester.element(dialog),
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              formatMaintenanceInstant(material, rejected.startsAt),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.text(
              formatMaintenanceInstant(material, rejected.endsAt),
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: dialog,
            matching: find.widgetWithText(TextButton, 'Cancel'),
          ),
        );
        await tester.pumpAndSettle();

        expect(admin.created, hasLength(1));
        expect(admin.updated, isEmpty);
        expect(admin.includePastRequests, <bool>[false]);
        expect(find.byType(AlertDialog), findsNothing);
      },
    );

    testWidgets('explains when the list cannot be loaded', (tester) async {
      await _pumpPage(tester, loadFailure: const AdminException('boom', 500));

      expect(
        find.text('Failed to load the maintenance windows'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);
    });

    testWidgets('shows the empty placeholder when nothing is planned', (
      tester,
    ) async {
      await _pumpPage(tester);

      expect(find.text('No maintenance windows are planned.'), findsOneWidget);
    });

    testWidgets('logs the user out when the list is unauthorized', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController();

      await _pumpPage(
        tester,
        loadFailure: const AdminException('Unauthorized', 401),
        auth: auth,
        textScale: 0.5,
      );

      expect(auth.showLoginPage, isTrue);
    });

    testWidgets('refreshes the announcement after a change', (tester) async {
      final _FakeScheduleController schedule = _FakeScheduleController();
      await _pumpPage(tester, schedule: schedule);
      expect(schedule.refreshes, 0);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(schedule.refreshes, 1);
    });

    testWidgets('refreshes both lists after a create conflict', (tester) async {
      final _FakeScheduleController schedule = _FakeScheduleController();
      final _FakeAdminService admin = await _pumpPage(
        tester,
        saveFailure: const AdminException('Overlapping window', 409),
        schedule: schedule,
      );
      expect(admin.includePastRequests, <bool>[false]);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(admin.includePastRequests, <bool>[false, false]);
      expect(schedule.refreshes, 1);
      expect(find.text('Overlapping window'), findsOneWidget);
    });

    testWidgets('refreshes both lists after cancelling a missing window', (
      tester,
    ) async {
      final _FakeScheduleController schedule = _FakeScheduleController();
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 26)],
        cancelFailure: const AdminException('Already cancelled', 404),
        schedule: schedule,
      );
      expect(admin.includePastRequests, <bool>[false]);

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pumpAndSettle();

      expect(admin.includePastRequests, <bool>[false, false]);
      expect(schedule.refreshes, 1);
      expect(find.text('Already cancelled'), findsOneWidget);
    });

    testWidgets('opens the editor when the card itself is tapped', (
      tester,
    ) async {
      final _FakeAdminService admin = await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 21)],
      );

      await tester.tap(find.textContaining('Period:'));
      await tester.pumpAndSettle();

      expect(find.text('Edit window'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(admin.updated.single.id, 21);
    });

    testWidgets('shows progress while a cancellation is running', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 22)],
        cancelGate: gate,
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pump();

      // The card of the window being cancelled shows a progress indicator
      // instead of its buttons.
      expect(
        find.descendant(
          of: find.byType(Card),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Maintenance window cancelled'), findsOneWidget);
    });

    testWidgets('logs the user out when a cancellation is unauthorized', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController();
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 23)],
        cancelFailure: const AdminException('Unauthorized', 401),
        auth: auth,
        textScale: 0.5,
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pumpAndSettle();

      expect(auth.showLoginPage, isTrue);
    });

    testWidgets('reports the reason a cancellation failed', (tester) async {
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 24)],
        cancelFailure: const AdminException(
          'Maintenance window not found',
          404,
        ),
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Maintenance window not found'), findsOneWidget);
    });

    testWidgets('explains an unexpected cancellation failure', (tester) async {
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 25)],
        cancelThrow: Exception('socket closed'),
      );

      await tester.tap(find.text('Cancel window'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel window'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('The maintenance window could not be cancelled'),
        findsOneWidget,
      );
    });

    testWidgets('logs the user out when saving is unauthorized', (
      tester,
    ) async {
      final _FakeAuthController auth = _FakeAuthController();
      await _pumpPage(
        tester,
        saveFailure: const AdminException('Unauthorized', 401),
        auth: auth,
        textScale: 0.5,
      );

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(auth.showLoginPage, isTrue);
    });

    testWidgets('explains an unexpected failure while saving', (tester) async {
      await _pumpPage(tester, saveThrow: Exception('socket closed'));

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('The maintenance window could not be saved'),
        findsOneWidget,
      );
    });

    testWidgets('explains an unexpected failure while loading', (tester) async {
      await _pumpPage(tester, loadThrow: Exception('socket closed'));

      expect(
        find.text('Failed to load the maintenance windows'),
        findsOneWidget,
      );
    });
  });
}

/// Pumps the page and returns the [AdminService] the fake records calls in.
///
/// The default session is an authenticated super admin. [auth] can be supplied
/// to select another role or inspect logout and refresh behavior. Routing tests
/// reduce [textScale] to isolate them from LoginPage's registration-row overflow.
Future<_FakeAdminService> _pumpPage(
  WidgetTester tester, {
  List<MaintenanceWindow> windows = const <MaintenanceWindow>[],
  AdminException? loadFailure,
  AdminException? saveFailure,
  List<AdminException> saveFailureQueue = const <AdminException>[],
  AdminException? cancelFailure,
  Object? loadThrow,
  Object? saveThrow,
  Object? cancelThrow,
  Completer<void>? cancelGate,
  MaintenanceScheduleController? schedule,
  AuthController? auth,
  double textScale = 1.0,
}) async {
  final _FakeAdminService admin = _FakeAdminService(
    windows: windows,
    loadFailure: loadFailure,
    saveFailure: saveFailure,
    saveFailureQueue: saveFailureQueue,
    cancelFailure: cancelFailure,
    loadThrow: loadThrow,
    saveThrow: saveThrow,
    cancelThrow: cancelThrow,
    cancelGate: cancelGate,
  );
  final AuthController controller = auth ?? _FakeAuthController();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: controller),
        ChangeNotifierProvider<ConfigurationController>.value(
          value: ConfigurationController(),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AdminMaintenancePage(
          onNavigate: (_, _) {},
          adminService: admin,
          scheduleController: schedule,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return admin;
}

/// [AuthController] with an explicit session role and no backend session.
class _FakeAuthController extends AuthController {
  _FakeAuthController({
    this.role = UserRole.superAdmin,
    this.authenticated = true,
  });

  @override
  final UserRole? role;
  bool authenticated;
  bool _showLoginPage = false;

  int logoutCalls = 0;
  int refreshCalls = 0;
  int sessionSyncCalls = 0;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get showLoginPage => _showLoginPage;

  @override
  bool get canModerateQuestions =>
      role == UserRole.questionAdmin || role == UserRole.superAdmin;

  @override
  bool get isSuperAdmin => role == UserRole.superAdmin;

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    authenticated = false;
    _showLoginPage = showLoginPage;
    notifyListeners();
  }

  @override
  Future<bool> refreshSession() async {
    refreshCalls++;
    return false;
  }

  @override
  Future<bool> syncSessionFromStorage() async {
    sessionSyncCalls++;
    return authenticated;
  }
}

/// [AdminService] recording the maintenance calls it receives.
class _FakeAdminService extends AdminService {
  _FakeAdminService({
    this.windows = const <MaintenanceWindow>[],
    this.loadFailure,
    this.saveFailure,
    List<AdminException> saveFailureQueue = const <AdminException>[],
    this.cancelFailure,
    this.loadThrow,
    this.saveThrow,
    this.cancelThrow,
    this.cancelGate,
  }) : saveFailureQueue = List<AdminException>.of(saveFailureQueue);

  List<MaintenanceWindow> windows;
  AdminException? loadFailure;
  AdminException? saveFailure;
  final List<AdminException> saveFailureQueue;
  AdminException? cancelFailure;

  /// Non-[AdminException] errors, standing in for an unexpected failure such as
  /// a lost connection.
  Object? loadThrow;
  Object? saveThrow;
  Object? cancelThrow;

  /// When set, [cancelMaintenanceWindow] waits for it, so a test can observe
  /// the progress indicator of the window being cancelled.
  Completer<void>? cancelGate;

  final List<bool> includePastRequests = <bool>[];
  final List<MaintenanceWindowPeriod> created = <MaintenanceWindowPeriod>[];
  final List<_UpdatedWindow> updated = <_UpdatedWindow>[];
  final List<int> cancelled = <int>[];

  int get callCount =>
      includePastRequests.length +
      created.length +
      updated.length +
      cancelled.length;

  @override
  Future<List<MaintenanceWindow>> getMaintenanceWindows({
    bool includePast = false,
  }) async {
    includePastRequests.add(includePast);
    final Object? thrown = loadThrow;
    if (thrown != null) throw thrown;
    final AdminException? failure = loadFailure;
    if (failure != null) throw failure;
    return windows;
  }

  @override
  Future<MaintenanceWindow> createMaintenanceWindow({
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final MaintenanceWindowPeriod period = MaintenanceWindowPeriod(
      startsAt: startsAt,
      endsAt: endsAt,
    );
    created.add(period);
    final Object? thrown = saveThrow;
    if (thrown != null) throw thrown;
    if (saveFailureQueue.isNotEmpty) throw saveFailureQueue.removeAt(0);
    final AdminException? failure = saveFailure;
    if (failure != null) throw failure;
    return MaintenanceWindow(id: 90, startsAt: startsAt, endsAt: endsAt);
  }

  @override
  Future<MaintenanceWindow> updateMaintenanceWindow(
    int id, {
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    updated.add(_UpdatedWindow(id, startsAt, endsAt));
    final Object? thrown = saveThrow;
    if (thrown != null) throw thrown;
    if (saveFailureQueue.isNotEmpty) throw saveFailureQueue.removeAt(0);
    final AdminException? failure = saveFailure;
    if (failure != null) throw failure;
    return MaintenanceWindow(id: id, startsAt: startsAt, endsAt: endsAt);
  }

  @override
  Future<void> cancelMaintenanceWindow(int id) async {
    cancelled.add(id);
    final Completer<void>? gate = cancelGate;
    if (gate != null) await gate.future;
    final Object? thrown = cancelThrow;
    if (thrown != null) throw thrown;
    final AdminException? failure = cancelFailure;
    if (failure != null) throw failure;
    windows = windows
        .where((MaintenanceWindow w) => w.id != id)
        .toList(growable: false);
  }
}

/// The arguments of one [AdminService.updateMaintenanceWindow] call.
class _UpdatedWindow {
  const _UpdatedWindow(this.id, this.startsAt, this.endsAt);

  final int id;
  final DateTime startsAt;
  final DateTime endsAt;
}

/// [MaintenanceScheduleController] counting the refreshes it is asked for.
class _FakeScheduleController extends MaintenanceScheduleController {
  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;
}
