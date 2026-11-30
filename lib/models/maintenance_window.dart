/// Where a maintenance window stands relative to a point in time.
enum MaintenanceWindowState {
  /// The window has not opened yet.
  upcoming,

  /// The window is open right now.
  running,

  /// The window is over.
  past,
}

/// A maintenance window announced by an administrator.
///
/// The window is only an announcement: what actually blocks the app is the
/// maintenance flag behind the `503`, tracked separately by
/// `MaintenanceController`. This class exists so the user can be warned before
/// that happens, and so an administrator can manage the announcements.
class MaintenanceWindow {
  /// Identifier of the announced window, used to remember a dismissal and to
  /// address the window when correcting or cancelling it.
  final int id;

  /// When the window opens, in UTC.
  final DateTime startsAt;

  /// When the window closes, in UTC.
  final DateTime endsAt;

  const MaintenanceWindow({
    required this.id,
    required this.startsAt,
    required this.endsAt,
  });

  /// Parses the schedule endpoint's answer, or `null` when it reports none.
  static MaintenanceWindow? fromJson(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return null;
    final int? id = (decoded['id'] as num?)?.toInt();
    final String? starts = decoded['starts_at'] as String?;
    final String? ends = decoded['ends_at'] as String?;
    if (id == null || starts == null || ends == null) return null;
    final DateTime start = DateTime.parse(starts);
    final DateTime end = DateTime.parse(ends);
    if (end.isBefore(start)) return null;
    return MaintenanceWindow(id: id, startsAt: start, endsAt: end);
  }

  /// Parses a list of windows as returned by the admin endpoint, skipping
  /// entries that are malformed rather than failing the whole answer.
  static List<MaintenanceWindow> listFromJson(dynamic decoded) {
    if (decoded is! List) return <MaintenanceWindow>[];
    return decoded
        .map(MaintenanceWindow.fromJson)
        .whereType<MaintenanceWindow>()
        .toList();
  }

  /// Whether the window has not opened yet at [now].
  ///
  /// Only a future window is announced; while a window is running the
  /// maintenance screen is already showing, so a banner would be noise.
  bool isUpcoming(DateTime now) => startsAt.isAfter(now);

  /// Whether the window is open at [now].
  bool isRunning(DateTime now) => !startsAt.isAfter(now) && endsAt.isAfter(now);

  /// Whether the window is over at [now].
  bool hasEnded(DateTime now) => !endsAt.isAfter(now);

  /// Classifies the window at [now], which is what the admin list shows.
  MaintenanceWindowState stateAt(DateTime now) {
    if (isRunning(now)) return MaintenanceWindowState.running;
    if (hasEnded(now)) return MaintenanceWindowState.past;
    return MaintenanceWindowState.upcoming;
  }
}
