import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vote/controllers/maintenance_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MaintenanceController', () {
    late MaintenanceController controller;

    setUp(() {
      MaintenanceController.resetMaintenanceTracker();
      controller = MaintenanceController();
      controller.registerAsMaintenanceTracker();
    });

    tearDown(() {
      controller.dispose();
      MaintenanceController.resetMaintenanceTracker();
    });

    test('starts in the unknown state', () {
      expect(controller.status, MaintenanceStatus.unknown);
      expect(controller.isUnknown, isTrue);
      expect(controller.isActive, isFalse);
    });

    test('polls the status endpoint and reports off for false', () async {
      controller.httpClient = MockClient((request) async {
        expect(request.url.toString(), MaintenanceController.statusUrl);
        return http.Response('false', 200);
      });

      await controller.refresh();
      expect(controller.status, MaintenanceStatus.off);
    });

    test('reports active for a bare true body', () async {
      controller.httpClient = MockClient((request) async {
        return http.Response('true', 200);
      });

      await controller.refresh();
      expect(controller.status, MaintenanceStatus.active);
      expect(controller.isActive, isTrue);
    });

    test('keeps the last known state when the poll fails', () async {
      controller.httpClient = MockClient((request) async {
        return http.Response('true', 200);
      });
      await controller.refresh();
      expect(controller.status, MaintenanceStatus.active);

      controller.httpClient = MockClient(
        (request) async => throw http.ClientException('offline'),
      );
      await controller.refresh();
      expect(controller.status, MaintenanceStatus.active);
    });

    test('notifies listeners when the state changes', () async {
      controller.httpClient = MockClient((request) async {
        return http.Response('true', 200);
      });
      var notifications = 0;
      controller.addListener(() => notifications++);

      await controller.refresh();
      expect(controller.status, MaintenanceStatus.active);
      expect(notifications, greaterThan(0));
    });

    test('a 503 from any request marks maintenance active', () {
      MaintenanceController.notifyServiceUnavailable();
      expect(controller.status, MaintenanceStatus.active);
    });

    test('registered tracker receives 503 notifications', () {
      controller.registerAsMaintenanceTracker();
      expect(MaintenanceController.registered, same(controller));

      MaintenanceController.notifyServiceUnavailable();
      expect(controller.status, MaintenanceStatus.active);
    });

    test('pause clears the scheduled attempt and resume polls again', () async {
      controller.httpClient = MockClient((request) async {
        return http.Response('false', 200);
      });
      controller.start();
      expect(controller.nextAttemptAt, isNotNull);

      controller.pause();
      expect(controller.nextAttemptAt, isNull);

      await controller.resume();
      expect(controller.status, MaintenanceStatus.off);
    });

    test('schedules the next attempt while active', () async {
      controller.httpClient = MockClient((request) async {
        return http.Response('true', 200);
      });
      controller.start();
      await controller.refresh();

      final DateTime? next = controller.nextAttemptAt;
      expect(next, isNotNull);
      expect(
        next!.difference(DateTime.now()),
        lessThanOrEqualTo(MaintenanceController.pollInterval),
      );
    });

    test('decode of a non-boolean body counts as off', () async {
      expect(jsonDecode('false'), isNot(true));
      controller.httpClient = MockClient((request) async {
        return http.Response('"unexpected"', 200);
      });
      await controller.refresh();
      expect(controller.status, MaintenanceStatus.off);
    });
  });
}
