import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/widgets/maintenance_banner.dart';

String _json({required int id, required String startsAt}) => jsonEncode({
  'id': id,
  'starts_at': startsAt,
  'ends_at': '2999-01-01T11:00:00Z',
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MaintenanceScheduleController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    controller = MaintenanceScheduleController();
  });

  tearDown(() => controller.dispose());

  Widget wrap() {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<MaintenanceScheduleController>.value(
          value: controller,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: MaintenanceBanner()),
      ),
    );
  }

  testWidgets('shows the announcement for an upcoming window', (tester) async {
    controller.httpClient = MockClient(
      (request) async =>
          http.Response(_json(id: 3, startsAt: '2999-01-01T10:00:00Z'), 200),
    );
    await controller.refresh();

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(find.text('Maintenance planned'), findsOneWidget);
    expect(find.textContaining('Scheduled:'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Dismiss'), findsOneWidget);
  });

  testWidgets('renders nothing when no window is planned', (tester) async {
    controller.httpClient = MockClient(
      (request) async => http.Response('null', 200),
    );
    await controller.refresh();

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(find.text('Maintenance planned'), findsNothing);
  });

  testWidgets('dismissing removes the banner', (tester) async {
    controller.httpClient = MockClient(
      (request) async =>
          http.Response(_json(id: 3, startsAt: '2999-01-01T10:00:00Z'), 200),
    );
    await controller.refresh();

    await tester.pumpWidget(wrap());
    await tester.pump();
    expect(find.text('Maintenance planned'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Dismiss'));
    await tester.pump();

    expect(find.text('Maintenance planned'), findsNothing);
  });
}
