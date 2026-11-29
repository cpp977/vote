import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

/// A maintenance window announced by an administrator.
///
/// The window is only an announcement: what actually blocks the app is the
/// maintenance flag behind the `503`, tracked separately by
/// `MaintenanceController`. This class exists so the user can be warned before
/// that happens.
class MaintenanceWindow {
  /// Identifier of the announced window, used to remember a dismissal.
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

  /// Whether the window has not opened yet at [now].
  ///
  /// Only a future window is announced; while a window is running the
  /// maintenance screen is already showing, so a banner would be noise.
  bool isUpcoming(DateTime now) => startsAt.isAfter(now);
}

/// Polls the announced maintenance windows and tracks which one the user
/// dismissed.
///
/// The schedule endpoint answers the current or next window, or `null`. It is
/// exempt from the maintenance `503`, so this keeps working while the
/// deployment is gated. Polling is deliberately slow: an announcement is
/// planned days ahead, so a few minutes of staleness is irrelevant.
class MaintenanceScheduleController extends ChangeNotifier {
  /// Endpoint reporting the announced window (never gated by the proxy).
  static final String scheduleUrl = '${ApiConfig.baseUrl}/maintenance/schedule';

  /// Interval between polls.
  static const Duration pollInterval = Duration(minutes: 5);

  /// Shared-preferences key holding the id of the dismissed window.
  @visibleForTesting
  static const String dismissedWindowKey = 'maintenance_dismissed_window';

  http.Client _httpClient = http.Client();
  MaintenanceWindow? _window;
  int _dismissedId = 0;
  bool _isLoading = false;
  Timer? _timer;

  @visibleForTesting
  set httpClient(http.Client client) => _httpClient = client;

  /// The announced window, or `null` when none is planned.
  MaintenanceWindow? get window => _window;

  /// Whether the first load has not completed yet.
  bool get isLoading => _isLoading;

  /// The window the banner should show, or `null` when there is nothing to
  /// announce: none planned, the window has already opened, or the user
  /// dismissed this one.
  MaintenanceWindow? get bannerWindow {
    final MaintenanceWindow? current = _window;
    if (current == null) return null;
    if (!current.isUpcoming(DateTime.now())) return null;
    if (current.id == _dismissedId) return null;
    return current;
  }

  /// Starts polling and loads the persisted dismissal.
  void start() {
    if (_timer != null) return;
    _loadDismissed();
    refresh();
    _timer = Timer.periodic(pollInterval, (_) => refresh());
  }

  /// Polls the schedule once.
  Future<void> refresh() async {
    _isLoading = true;
    notifyListeners();
    try {
      final http.Response response = await _httpClient
          .get(Uri.parse(scheduleUrl))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        _window = MaintenanceWindow.fromJson(
          response.body.isEmpty ? null : jsonDecode(response.body),
        );
      }
      // Any other status keeps the previous answer: a transient failure must
      // not silently withdraw an announcement.
    } catch (_) {
      // Offline or timed out; try again on the next tick.
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Hides the banner for [window] until a different one is announced.
  Future<void> dismiss(MaintenanceWindow window) async {
    _dismissedId = window.id;
    notifyListeners();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(dismissedWindowKey, window.id);
  }

  Future<void> _loadDismissed() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _dismissedId = prefs.getInt(dismissedWindowKey) ?? 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
