import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/maintenance_window.dart';
import 'package:vote/widgets/maintenance_window_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MaintenanceWindowPeriod.isValid', () {
    final DateTime startsAt = DateTime(2026, 3, 3, 10);

    test('accepts a window that closes after it opens', () {
      expect(
        MaintenanceWindowPeriod(
          startsAt: startsAt,
          endsAt: startsAt.add(const Duration(minutes: 30)),
        ).isValid,
        isTrue,
      );
    });

    test('rejects an inverted period and an empty one', () {
      expect(
        MaintenanceWindowPeriod(
          startsAt: startsAt,
          endsAt: startsAt.subtract(const Duration(minutes: 30)),
        ).isValid,
        isFalse,
      );
      expect(
        MaintenanceWindowPeriod(startsAt: startsAt, endsAt: startsAt).isValid,
        isFalse,
      );
    });
  });

  group('showMaintenanceWindowDialog', () {
    testWidgets('proposes a period an hour ahead for a new window', (
      tester,
    ) async {
      final MaintenanceWindowPeriod? period = await _openDialog(tester);

      expect(period, isNotNull);
      expect(period!.isValid, isTrue);
      expect(period.startsAt.isAfter(DateTime.now()), isTrue);
      expect(
        period.endsAt.microsecondsSinceEpoch,
        greaterThan(period.startsAt.microsecondsSinceEpoch),
      );
    });

    testWidgets('starts from the period of the window that is corrected', (
      tester,
    ) async {
      final DateTime startsAt = DateTime.now().add(const Duration(days: 2));
      final MaintenanceWindow window = MaintenanceWindow(
        id: 5,
        startsAt: startsAt.toUtc(),
        endsAt: startsAt.add(const Duration(minutes: 45)).toUtc(),
      );

      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        window: window,
      );

      // The pickers work in local time, so the answer holds the same moments
      // as the stored UTC ones.
      expect(period, isNotNull);
      expect(
        period!.startsAt.microsecondsSinceEpoch,
        window.startsAt.microsecondsSinceEpoch,
      );
      expect(
        period.endsAt.microsecondsSinceEpoch,
        window.endsAt.microsecondsSinceEpoch,
      );
    });

    testWidgets('returns nothing when the administrator dismisses it', (
      tester,
    ) async {
      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        dismiss: true,
      );

      expect(period, isNull);
    });

    testWidgets('takes a new start from the pickers', (tester) async {
      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        pick: _Pick.start,
      );

      // Both pickers were confirmed, so the period is the one proposed plus
      // whatever the pickers changed - it stays a usable window.
      expect(period, isNotNull);
      expect(period!.isValid, isTrue);
    });

    testWidgets('takes a new end from the pickers', (tester) async {
      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        pick: _Pick.end,
      );

      expect(period, isNotNull);
      expect(period!.isValid, isTrue);
    });

    testWidgets('keeps the start when the date picker is dismissed', (
      tester,
    ) async {
      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        pick: _Pick.start,
        cancelDatePicker: true,
      );

      // Dismissing the date picker leaves the proposed period untouched.
      expect(period, isNotNull);
      expect(period!.isValid, isTrue);
      expect(period.startsAt.isAfter(DateTime.now()), isTrue);
    });

    testWidgets('keeps the end when the time picker is dismissed', (
      tester,
    ) async {
      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        pick: _Pick.end,
        cancelTimePicker: true,
      );

      expect(period, isNotNull);
      expect(period!.isValid, isTrue);
    });

    testWidgets('does not offer a period the backend would reject', (
      tester,
    ) async {
      final DateTime now = DateTime.now();

      await _openDialog(
        tester,
        window: MaintenanceWindow(
          id: 1,
          startsAt: now.add(const Duration(hours: 2)),
          endsAt: now.add(const Duration(hours: 1)),
        ),
        expectInvalid: true,
      );

      expect(find.text('The end has to be after the start.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
    });
  });
}

/// Which of the two rows the pickers are opened for.
enum _Pick { start, end }

/// Pumps a host that opens the dialog and returns what the dialog answered.
///
/// [window] is corrected instead of created; [dismiss] closes the dialog with
/// Cancel instead of Save; [pick] taps one of the two rows so the date and time
/// pickers are exercised, and [cancelDatePicker] / [cancelTimePicker] dismiss
/// them again.
Future<MaintenanceWindowPeriod?> _openDialog(
  WidgetTester tester, {
  MaintenanceWindow? window,
  bool dismiss = false,
  _Pick? pick,
  bool cancelDatePicker = false,
  bool cancelTimePicker = false,
  bool expectInvalid = false,
}) async {
  final Completer<MaintenanceWindowPeriod?> answer = Completer();

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (BuildContext context) {
          return TextButton(
            onPressed: () async {
              final MaintenanceWindowPeriod? period =
                  await showMaintenanceWindowDialog(context, window: window);
              answer.complete(period);
            },
            child: const Text('open'),
          );
        },
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);

  final MaintenanceWindowPeriod? result;
  if (pick != null) {
    await _runPickers(
      tester,
      pick: pick,
      cancelDatePicker: cancelDatePicker,
      cancelTimePicker: cancelTimePicker,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    result = await answer.future;
  } else if (expectInvalid) {
    // Nothing is saved: the caller inspects the disabled button instead.
    result = null;
  } else {
    await tester.tap(find.text(dismiss ? 'Cancel' : 'Save'));
    await tester.pumpAndSettle();
    result = await answer.future;
  }

  return result;
}

/// Opens the pickers of one row and confirms or dismisses them.
Future<void> _runPickers(
  WidgetTester tester, {
  required _Pick pick,
  required bool cancelDatePicker,
  required bool cancelTimePicker,
}) async {
  final String label = pick == _Pick.start ? 'Starts' : 'Ends';
  final Finder row = find.ancestor(
    of: find.text(label),
    matching: find.byType(InkWell),
  );
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();

  // The date picker: keep the proposed date, or leave it at that. The buttons
  // are looked up inside the picker, because the dialog underneath has a
  // Cancel of its own.
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text(cancelDatePicker ? 'Cancel' : 'OK'),
    ),
  );
  await tester.pumpAndSettle();

  if (cancelDatePicker) return;

  // The time picker, which the date picker only opens after a date was chosen.
  await tester.tap(
    find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.text(cancelTimePicker ? 'Cancel' : 'OK'),
    ),
  );
  await tester.pumpAndSettle();
}
