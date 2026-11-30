import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vote/models/maintenance_window.dart';

/// The JSON the backend sends for one window: RFC 3339 timestamps in UTC.
String _windowJson({int id = 3, String startsAt = '2999-01-01T10:00:00Z'}) =>
    jsonEncode({
      'id': id,
      'starts_at': startsAt,
      'ends_at': '2999-01-01T10:30:00Z',
      'created_at': '2999-01-01T09:00:00Z',
      'updated_at': '2999-01-01T09:00:00Z',
    });

void main() {
  group('MaintenanceWindow.fromJson', () {
    test('parses the timestamps the backend renders', () {
      final MaintenanceWindow? window = MaintenanceWindow.fromJson(
        jsonDecode(_windowJson(id: 9)),
      );

      expect(window?.id, 9);
      expect(window?.startsAt, DateTime.parse('2999-01-01T10:00:00Z'));
      expect(window?.endsAt, DateTime.parse('2999-01-01T10:30:00Z'));
    });

    test('answers null for the JSON null of "nothing planned"', () {
      expect(MaintenanceWindow.fromJson(jsonDecode('null')), isNull);
    });

    test('answers null for an inverted period', () {
      expect(
        MaintenanceWindow.fromJson(
          jsonDecode(
            jsonEncode({
              'id': 1,
              'starts_at': '2999-01-01T10:30:00Z',
              'ends_at': '2999-01-01T10:00:00Z',
            }),
          ),
        ),
        isNull,
      );
    });
  });

  group('MaintenanceWindow.listFromJson', () {
    test('keeps the well-formed entries and drops the broken ones', () {
      final List<MaintenanceWindow> windows = MaintenanceWindow.listFromJson(
        jsonDecode(
          jsonEncode(<dynamic>[
            jsonDecode(_windowJson(id: 1)),
            <String, dynamic>{'id': 2},
            jsonDecode(_windowJson(id: 3)),
          ]),
        ),
      );

      expect(windows.map((w) => w.id), <int>[1, 3]);
    });

    test('answers an empty list for anything that is not a list', () {
      expect(
        MaintenanceWindow.listFromJson(const <String, dynamic>{}),
        isEmpty,
      );
      expect(MaintenanceWindow.listFromJson(null), isEmpty);
    });
  });

  group('MaintenanceWindow.stateAt', () {
    final DateTime now = DateTime.utc(2026, 3, 3, 12);

    test('classifies a window that has not opened yet as upcoming', () {
      final MaintenanceWindow window = MaintenanceWindow(
        id: 1,
        startsAt: now.add(const Duration(hours: 1)),
        endsAt: now.add(const Duration(hours: 2)),
      );

      expect(window.stateAt(now), MaintenanceWindowState.upcoming);
      expect(window.isUpcoming(now), isTrue);
      expect(window.isRunning(now), isFalse);
      expect(window.hasEnded(now), isFalse);
    });

    test('classifies a window that is open now as running', () {
      final MaintenanceWindow window = MaintenanceWindow(
        id: 1,
        startsAt: now.subtract(const Duration(hours: 1)),
        endsAt: now.add(const Duration(hours: 1)),
      );

      expect(window.stateAt(now), MaintenanceWindowState.running);
      // A running window is no longer announced by the banner.
      expect(window.isUpcoming(now), isFalse);
    });

    test('classifies a window whose end has passed as past', () {
      final MaintenanceWindow window = MaintenanceWindow(
        id: 1,
        startsAt: now.subtract(const Duration(hours: 2)),
        endsAt: now.subtract(const Duration(hours: 1)),
      );

      expect(window.stateAt(now), MaintenanceWindowState.past);
      expect(window.hasEnded(now), isTrue);
    });
  });
}
