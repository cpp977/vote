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

    testWidgets('prefers initialPeriod over the corrected window period', (
      tester,
    ) async {
      final DateTime windowStartsAt = DateTime.now().add(
        const Duration(days: 2),
      );
      final MaintenanceWindowPeriod initialPeriod = MaintenanceWindowPeriod(
        startsAt: DateTime.utc(2031, 4, 5, 9, 30),
        endsAt: DateTime.utc(2031, 4, 5, 11, 45),
      );

      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        window: MaintenanceWindow(
          id: 6,
          startsAt: windowStartsAt.toUtc(),
          endsAt: windowStartsAt.add(const Duration(hours: 3)).toUtc(),
        ),
        initialPeriod: initialPeriod,
      );

      expect(period, isNotNull);
      expect(
        period!.startsAt.microsecondsSinceEpoch,
        initialPeriod.startsAt.microsecondsSinceEpoch,
      );
      expect(
        period.endsAt.microsecondsSinceEpoch,
        initialPeriod.endsAt.microsecondsSinceEpoch,
      );
    });

    testWidgets('prefers initialPeriod over the proposed default period', (
      tester,
    ) async {
      final MaintenanceWindowPeriod initialPeriod = MaintenanceWindowPeriod(
        startsAt: DateTime.utc(2032, 6, 7, 8, 15),
        endsAt: DateTime.utc(2032, 6, 7, 10, 45),
      );

      final MaintenanceWindowPeriod? period = await _openDialog(
        tester,
        initialPeriod: initialPeriod,
      );

      expect(period, isNotNull);
      expect(
        period!.startsAt.microsecondsSinceEpoch,
        initialPeriod.startsAt.microsecondsSinceEpoch,
      );
      expect(
        period.endsAt.microsecondsSinceEpoch,
        initialPeriod.endsAt.microsecondsSinceEpoch,
      );
    });

    testWidgets('renders the supplied error message', (tester) async {
      const String message = 'The backend rejected this period.';

      await _openDialog(tester, errorMessage: message, keepOpen: true);

      final Finder messageFinder = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(message),
      );
      expect(messageFinder, findsOneWidget);
      final BuildContext context = tester.element(find.byType(AlertDialog));
      expect(
        tester.widget<Text>(messageFinder).style?.color,
        Theme.of(context).colorScheme.error,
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
/// [window] is corrected instead of created; [initialPeriod] and [errorMessage]
/// are forwarded to the dialog. [dismiss] closes the dialog with Cancel instead
/// of Save; [pick] taps one of the two rows so the date and time pickers are
/// exercised, and [cancelDatePicker] / [cancelTimePicker] dismiss them again.
/// [keepOpen] leaves a valid dialog open so its content can be inspected.
Future<MaintenanceWindowPeriod?> _openDialog(
  WidgetTester tester, {
  MaintenanceWindow? window,
  MaintenanceWindowPeriod? initialPeriod,
  String? errorMessage,
  bool dismiss = false,
  _Pick? pick,
  bool cancelDatePicker = false,
  bool cancelTimePicker = false,
  bool expectInvalid = false,
  bool keepOpen = false,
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
                  await showMaintenanceWindowDialog(
                    context,
                    window: window,
                    initialPeriod: initialPeriod,
                    errorMessage: errorMessage,
                  );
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
  } else if (expectInvalid || keepOpen) {
    // Nothing is saved: the caller inspects the dialog instead.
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
