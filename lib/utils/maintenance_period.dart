import 'package:material_ui/material_ui.dart';

/// Formats a single instant as its date and time in the user's own time zone.
String formatMaintenanceInstant(
  MaterialLocalizations material,
  DateTime instant,
) {
  final DateTime local = instant.toLocal();
  return '${material.formatMediumDate(local)} · '
      '${material.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

/// Formats the period of a maintenance window for display in the user's own
/// time zone.
///
/// A window that opens and closes on the same local day is rendered as that
/// date plus a time range. A window crossing midnight repeats the date for the
/// end, because "22:00 – 02:00" on its own would be ambiguous.
String formatMaintenancePeriod(
  MaterialLocalizations material,
  DateTime startsAt,
  DateTime endsAt,
) {
  final DateTime start = startsAt.toLocal();
  final DateTime end = endsAt.toLocal();
  final bool sameDay =
      start.year == end.year &&
      start.month == end.month &&
      start.day == end.day;
  final String endTime = material.formatTimeOfDay(TimeOfDay.fromDateTime(end));
  if (sameDay) {
    return '${formatMaintenanceInstant(material, start)} – $endTime';
  }
  return '${formatMaintenanceInstant(material, start)} – '
      '${formatMaintenanceInstant(material, end)}';
}
