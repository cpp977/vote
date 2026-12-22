import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:vote/controllers/maintenance_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/main.dart';
import 'package:vote/pages/maintenance_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    MaintenanceController.resetMaintenanceTracker();
  });

  testWidgets('inactive gate leaves a named admin route visible', (
    tester,
  ) async {
    final controller = MaintenanceController();
    addTearDown(controller.dispose);
    await _pumpNamedRoute(tester, controller);

    expect(find.text('Admin secret'), findsOneWidget);
    expect(find.byType(MaintenanceScreen), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('active gate covers a named admin route', (tester) async {
    final controller = MaintenanceController()..registerAsMaintenanceTracker();
    addTearDown(controller.dispose);
    MaintenanceController.notifyServiceUnavailable();
    await _pumpNamedRoute(tester, controller);

    expect(find.byType(MaintenanceScreen), findsOneWidget);
    expect(find.text('Admin secret'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _pumpNamedRoute(
  WidgetTester tester,
  MaintenanceController controller,
) {
  return tester.pumpWidget(
    ChangeNotifierProvider<MaintenanceController>.value(
      value: controller,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MaintenanceGate(child: child),
        initialRoute: '/admin/users',
        routes: {
          '/': (context) => const Text('Public home'),
          '/admin/users': (context) => const Text('Admin secret'),
        },
      ),
    ),
  );
}
