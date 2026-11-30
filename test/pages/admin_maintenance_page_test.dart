import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/maintenance_window.dart';
import 'package:vote/pages/admin_maintenance_page.dart';
import 'package:vote/services/admin_service.dart';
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
      final AuthController auth = AuthController();

      await _pumpPage(
        tester,
        loadFailure: const AdminException('Unauthorized', 401),
        auth: auth,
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
      final AuthController auth = AuthController();
      await _pumpPage(
        tester,
        windows: <MaintenanceWindow>[_upcoming(id: 23)],
        cancelFailure: const AdminException('Unauthorized', 401),
        auth: auth,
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
      final AuthController auth = AuthController();
      await _pumpPage(
        tester,
        saveFailure: const AdminException('Unauthorized', 401),
        auth: auth,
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
/// [auth] can be supplied so the caller can inspect it, which the test for the
/// unauthorized answer needs.
Future<_FakeAdminService> _pumpPage(
  WidgetTester tester, {
  List<MaintenanceWindow> windows = const <MaintenanceWindow>[],
  AdminException? loadFailure,
  AdminException? saveFailure,
  AdminException? cancelFailure,
  Object? loadThrow,
  Object? saveThrow,
  Object? cancelThrow,
  Completer<void>? cancelGate,
  MaintenanceScheduleController? schedule,
  AuthController? auth,
}) async {
  final _FakeAdminService admin = _FakeAdminService(
    windows: windows,
    loadFailure: loadFailure,
    saveFailure: saveFailure,
    cancelFailure: cancelFailure,
    loadThrow: loadThrow,
    saveThrow: saveThrow,
    cancelThrow: cancelThrow,
    cancelGate: cancelGate,
  );
  final AuthController controller = auth ?? AuthController();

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

/// [AdminService] recording the maintenance calls it receives.
class _FakeAdminService extends AdminService {
  _FakeAdminService({
    this.windows = const <MaintenanceWindow>[],
    this.loadFailure,
    this.saveFailure,
    this.cancelFailure,
    this.loadThrow,
    this.saveThrow,
    this.cancelThrow,
    this.cancelGate,
  });

  List<MaintenanceWindow> windows;
  AdminException? loadFailure;
  AdminException? saveFailure;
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
