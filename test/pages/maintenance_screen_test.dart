import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:vote/controllers/maintenance_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/pages/maintenance_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MaintenanceController controller;

  setUp(() {
    MaintenanceController.resetMaintenanceTracker();
    controller = MaintenanceController();
  });

  Widget wrap() {
    return MultiProvider(
      providers: [ChangeNotifierProvider.value(value: controller)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MaintenanceScreen(),
      ),
    );
  }

  testWidgets('shows the maintenance message and a retry button', (
    tester,
  ) async {
    controller.httpClient = MockClient(
      (request) async => http.Response('true', 200),
    );
    await controller.refresh();

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(find.text('Maintenance in progress'), findsOneWidget);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    controller.dispose();
    MaintenanceController.resetMaintenanceTracker();
  });

  testWidgets('manual retry re-polls the status endpoint', (tester) async {
    var calls = 0;
    controller.httpClient = MockClient((request) async {
      calls++;
      return http.Response('true', 200);
    });
    await controller.refresh();
    final int afterFirst = calls;

    await tester.pumpWidget(wrap());
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
    await tester.pump();

    expect(calls, greaterThan(afterFirst));
    controller.dispose();
    MaintenanceController.resetMaintenanceTracker();
  });

  testWidgets('shows the paused hint when no attempt is scheduled', (
    tester,
  ) async {
    controller.httpClient = MockClient(
      (request) async => http.Response('true', 200),
    );
    await controller.refresh();
    controller.pause();

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(find.textContaining('Automatic retries are paused'), findsOneWidget);
    controller.dispose();
    MaintenanceController.resetMaintenanceTracker();
  });
}
