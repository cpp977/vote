import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/maintenance_window.dart';
import '../utils/maintenance_period.dart';

/// The period an administrator confirmed in the editor.
///
/// Both instants are in the device's local time zone; turning them into the
/// RFC 3339 UTC the backend expects is the service's job.
class MaintenanceWindowPeriod {
  final DateTime startsAt;
  final DateTime endsAt;

  const MaintenanceWindowPeriod({required this.startsAt, required this.endsAt});

  /// Whether the period can be announced: the window has to close after it
  /// opens. The backend rejects an inverted period as well, so it is not even
  /// offered here.
  bool get isValid => endsAt.isAfter(startsAt);
}

/// Shows the dialog that announces a new maintenance window, or corrects the
/// period of the [window] passed in.
///
/// Returns the confirmed period, or `null` when the administrator dismissed
/// the dialog. The period is validated here so an inverted one never reaches
/// the backend, which would only reject it with a `400`.
Future<MaintenanceWindowPeriod?> showMaintenanceWindowDialog(
  BuildContext context, {
  MaintenanceWindow? window,
  MaintenanceWindowPeriod? initialPeriod,
  String? errorMessage,
}) {
  return showDialog<MaintenanceWindowPeriod>(
    context: context,
    builder: (dialogContext) => _MaintenanceWindowDialog(
      window: window,
      initialPeriod: initialPeriod,
      errorMessage: errorMessage,
    ),
  );
}

/// Dialog collecting the start and the end of a maintenance window.
///
/// A [StatefulWidget] rather than a `StatefulBuilder` inside the route builder,
/// so the picked instants live as long as the dialog.
class _MaintenanceWindowDialog extends StatefulWidget {
  final MaintenanceWindow? window;
  final MaintenanceWindowPeriod? initialPeriod;
  final String? errorMessage;

  const _MaintenanceWindowDialog({
    this.window,
    this.initialPeriod,
    this.errorMessage,
  });

  @override
  State<_MaintenanceWindowDialog> createState() =>
      _MaintenanceWindowDialogState();
}

class _MaintenanceWindowDialogState extends State<_MaintenanceWindowDialog> {
  /// The window opens an hour from now and lasts half an hour, which is the
  /// period an administrator corrects rather than types from scratch.
  late MaintenanceWindowPeriod _period;

  @override
  void initState() {
    super.initState();
    final MaintenanceWindowPeriod? initialPeriod = widget.initialPeriod;
    if (initialPeriod != null) {
      _period = MaintenanceWindowPeriod(
        startsAt: initialPeriod.startsAt.toLocal(),
        endsAt: initialPeriod.endsAt.toLocal(),
      );
      return;
    }
    final MaintenanceWindow? window = widget.window;
    if (window == null) {
      final DateTime startsAt = DateTime.now().add(const Duration(hours: 1));
      _period = MaintenanceWindowPeriod(
        startsAt: startsAt,
        endsAt: startsAt.add(const Duration(minutes: 30)),
      );
      return;
    }
    // The stored instants are UTC; the pickers work in local time.
    _period = MaintenanceWindowPeriod(
      startsAt: window.startsAt.toLocal(),
      endsAt: window.endsAt.toLocal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final MaterialLocalizations material = MaterialLocalizations.of(context);
    final bool isValid = _period.isValid;

    return AlertDialog(
      title: Text(
        widget.window == null
            ? l10n.adminMaintenanceNew
            : l10n.adminMaintenanceEditTitle,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.errorMessage != null) ...[
              Text(
                widget.errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
            ],
            _PeriodTile(
              label: l10n.adminMaintenanceStarts,
              value: formatMaintenanceInstant(material, _period.startsAt),
              onTap: () => _pick(periodStart: true),
            ),
            const SizedBox(height: 8),
            _PeriodTile(
              label: l10n.adminMaintenanceEnds,
              value: formatMaintenanceInstant(material, _period.endsAt),
              onTap: () => _pick(periodStart: false),
            ),
            if (!isValid) ...[
              const SizedBox(height: 12),
              Text(
                l10n.adminMaintenanceInvalidPeriod,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          // An inverted period is rejected by the backend as well, so it is
          // not offered here; the message above says why.
          onPressed: isValid ? () => Navigator.of(context).pop(_period) : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }

  /// Lets the administrator pick a new date and time for the start or the end.
  ///
  /// Cancelling either picker keeps the current value, so a half-finished
  /// correction never lands in the state.
  Future<void> _pick({required bool periodStart}) async {
    final DateTime current = periodStart ? _period.startsAt : _period.endsAt;
    final DateTime? picked = await _pickDateTime(current);
    if (picked == null || !mounted) return;
    setState(() {
      _period = periodStart
          ? MaintenanceWindowPeriod(startsAt: picked, endsAt: _period.endsAt)
          : MaintenanceWindowPeriod(startsAt: _period.startsAt, endsAt: picked);
    });
  }

  /// Picks a date and a time, defaulting to the ones of [current].
  Future<DateTime?> _pickDateTime(DateTime current) async {
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: current,
      // A window may legitimately be corrected after it has elapsed, so the
      // past is not excluded; the last date is far enough out for any
      // announcement an administrator would plan today.
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (date == null || !mounted) return null;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }
}

/// One of the two rows of the editor, showing its label and current value.
class _PeriodTile extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const _PeriodTile({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.schedule),
        ),
        child: Text(value, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
