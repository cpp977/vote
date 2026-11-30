import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vote/controllers/maintenance_schedule_controller.dart';
import 'package:vote/models/maintenance_window.dart';

/// A window that has not opened yet, so the banner is due to show.
String _upcomingJson({int id = 7}) => jsonEncode({
  'id': id,
  'starts_at': '2999-01-01T10:00:00Z',
  'ends_at': '2999-01-01T10:30:00Z',
});

String _runningJson({int id = 8}) => jsonEncode({
  'id': id,
  'starts_at': '2020-01-01T10:00:00Z',
  'ends_at': '2999-01-01T10:30:00Z',
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MaintenanceScheduleController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    controller = MaintenanceScheduleController();
  });

  tearDown(() => controller.dispose());

  test('parses the announced window', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response(_upcomingJson(), 200),
    );

    await controller.refresh();

    final MaintenanceWindow? window = controller.window;
    expect(window, isNotNull);
    expect(window!.id, 7);
    expect(window.startsAt, DateTime.utc(2999, 1, 1, 10));
    expect(window.endsAt, DateTime.utc(2999, 1, 1, 10, 30));
  });

  test('a null answer means nothing is planned', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response('null', 200),
    );

    await controller.refresh();

    expect(controller.window, isNull);
    expect(controller.bannerWindow, isNull);
  });

  test('an already running window is not announced', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response(_runningJson(), 200),
    );

    await controller.refresh();

    expect(controller.window, isNotNull);
    // While the window runs, the maintenance screen is what the user sees.
    expect(controller.bannerWindow, isNull);
  });

  test('a failed poll keeps the previous announcement', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response(_upcomingJson(), 200),
    );
    await controller.refresh();

    controller.httpClient = MockClient(
      (request) async => throw http.ClientException('offline'),
    );
    await controller.refresh();

    expect(controller.bannerWindow, isNotNull);
  });

  test('dismissing hides the banner and is persisted', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response(_upcomingJson(), 200),
    );
    await controller.refresh();
    expect(controller.bannerWindow, isNotNull);

    await controller.dismiss(controller.bannerWindow!);
    expect(controller.bannerWindow, isNull);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(MaintenanceScheduleController.dismissedWindowKey), 7);
  });

  test('a newly announced window is shown again after a dismissal', () async {
    controller.httpClient = MockClient(
      (request) async => http.Response(_upcomingJson(id: 7), 200),
    );
    await controller.refresh();
    await controller.dismiss(controller.bannerWindow!);

    controller.httpClient = MockClient(
      (request) async => http.Response(_upcomingJson(id: 9), 200),
    );
    await controller.refresh();

    expect(controller.bannerWindow?.id, 9);
  });
}
