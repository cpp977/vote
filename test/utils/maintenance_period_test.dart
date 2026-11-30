import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vote/utils/maintenance_period.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('formatMaintenanceInstant', () {
    testWidgets('renders the date and the time of an instant', (tester) async {
      final MaterialLocalizations material = await _englishMaterial(tester);
      final DateTime instant = DateTime(2026, 3, 3, 22);

      expect(
        formatMaintenanceInstant(material, instant),
        '${material.formatMediumDate(instant)} · '
        '${material.formatTimeOfDay(TimeOfDay.fromDateTime(instant))}',
      );
    });
  });

  group('formatMaintenancePeriod', () {
    testWidgets('shows one date when the window ends on the same day', (
      tester,
    ) async {
      final MaterialLocalizations material = await _englishMaterial(tester);
      final DateTime startsAt = DateTime(2026, 3, 3, 22);
      final DateTime endsAt = DateTime(2026, 3, 3, 23, 30);

      final String rendered = formatMaintenancePeriod(
        material,
        startsAt,
        endsAt,
      );

      expect(rendered, startsWith(material.formatMediumDate(startsAt)));
      // The end repeats the time only, not the date.
      expect(
        rendered,
        endsWith(
          material.formatTimeOfDay(const TimeOfDay(hour: 23, minute: 30)),
        ),
      );
      expect(material.formatMediumDate(startsAt), isNot(contains('–')));
    });

    testWidgets('repeats the date when the window crosses midnight', (
      tester,
    ) async {
      final MaterialLocalizations material = await _englishMaterial(tester);
      // A window that closes in the early morning of another month: "10:00 PM
      // – 2:00 AM" on its own would not say which night.
      final DateTime startsAt = DateTime(2026, 3, 3, 22);
      final DateTime endsAt = DateTime(2026, 4, 1, 2);

      final String rendered = formatMaintenancePeriod(
        material,
        startsAt,
        endsAt,
      );

      expect(
        rendered,
        '${material.formatMediumDate(startsAt)} · '
        '${material.formatTimeOfDay(const TimeOfDay(hour: 22, minute: 0))} – '
        '${material.formatMediumDate(endsAt)} · '
        '${material.formatTimeOfDay(const TimeOfDay(hour: 2, minute: 0))}',
      );
    });

    testWidgets('renders the period in the local time zone', (tester) async {
      final MaterialLocalizations material = await _englishMaterial(tester);
      final DateTime startsAt = DateTime.now().toUtc().add(
        const Duration(days: 1),
      );

      final String rendered = formatMaintenancePeriod(
        material,
        startsAt,
        startsAt.add(const Duration(minutes: 30)),
      );

      expect(rendered, contains(material.formatMediumDate(startsAt.toLocal())));
    });
  });
}

/// The English [MaterialLocalizations], which the formatters need for the
/// locale's date and time patterns.
///
/// The same delegates the app installs, so the formats are the ones a user
/// sees.
Future<MaterialLocalizations> _englishMaterial(WidgetTester tester) async {
  late MaterialLocalizations material;

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const <Locale>[Locale('en')],
      home: Builder(
        builder: (BuildContext context) {
          material = MaterialLocalizations.of(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );

  return material;
}
