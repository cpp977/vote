import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// The maintenance state of the backend as seen by the client.
enum MaintenanceStatus {
  /// Not determined yet — the first poll is still in flight.
  unknown,

  /// A maintenance window is active; the backend answers 503.
  active,

  /// No maintenance window; the backend serves requests normally.
  off,
}

/// Tracks whether the backend is currently in a maintenance window.
///
/// The reverse proxy answers every endpoint with `503` while maintenance is
/// active, except `GET /maintenance/status`, which reports the state. This
/// controller polls that endpoint and exposes the result as
/// [MaintenanceStatus], so the UI can block interaction and retry
/// automatically instead of surfacing a generic server error.
///
/// Polling backs off while maintenance is active (up to [_maxPollInterval])
/// and stops entirely while the app is backgrounded; it resumes on
/// [AppLifecycleState.resumed] and after a failed request reported through
/// [reportServiceUnavailable].
///
/// Register the app instance with [registerAsMaintenanceTracker] so services
/// that observe a `503` can notify this controller without a [BuildContext].
class MaintenanceController extends ChangeNotifier with WidgetsBindingObserver {
  /// Endpoint reporting the maintenance state (never gated by the proxy).
  static final String statusUrl = '${ApiConfig.baseUrl}/maintenance/status';

  /// Interval between polls while maintenance is off.
  static const Duration pollInterval = Duration(seconds: 30);

  /// Longest interval between polls while maintenance is active.
  static const Duration maxPollInterval = Duration(minutes: 2);

  /// HTTP status the reverse proxy returns while maintenance is active.
  static const int serviceUnavailableStatus = 503;

  static MaintenanceController? _registered;

  /// Registers [controller] as the process-wide tracker.
  void registerAsMaintenanceTracker() => _registered = this;

  /// Clears the process-wide tracker (used by tests).
  static void resetMaintenanceTracker() => _registered = null;

  /// The registered tracker, if any.
  static MaintenanceController? get registered => _registered;

  /// Marks the registered tracker as being in maintenance.
  ///
  /// Called from the HTTP layers when a request comes back with `503`, so the
  /// maintenance screen appears without waiting for the next poll.
  static void notifyServiceUnavailable() {
    _registered?._markActive();
  }

  http.Client _httpClient = http.Client();

  @visibleForTesting
  set httpClient(http.Client client) => _httpClient = client;

  MaintenanceStatus _status = MaintenanceStatus.unknown;
  Timer? _timer;
  bool _isPolling = false;
  Completer<void>? _pollCompleter;
  bool _isPaused = false;
  int _activeStreak = 0;
  DateTime? _nextAttemptAt;

  /// Current maintenance state.
  MaintenanceStatus get status => _status;

  /// Whether a maintenance window is currently active.
  bool get isActive => _status == MaintenanceStatus.active;

  /// Whether the state is still unknown (first poll in flight).
  bool get isUnknown => _status == MaintenanceStatus.unknown;

  /// When the next automatic poll is scheduled to run.
  ///
  /// `null` while polling is paused (app backgrounded) or no attempt is
  /// scheduled yet. The UI uses this for its "retrying in …" hint.
  DateTime? get nextAttemptAt => _nextAttemptAt;

  /// Starts polling and registers lifecycle handling.
  ///
  /// Safe to call more than once; subsequent calls are ignored.
  void start() {
    WidgetsBinding.instance.addObserver(this);
    registerAsMaintenanceTracker();
    if (_timer != null) return;
    _schedule(pollInterval);
  }

  /// Forces an immediate poll, e.g. from the manual retry button.
  Future<void> refresh() async {
    _timer?.cancel();
    _timer = null;
    await _poll();
    if (!_isPaused) _scheduleNext();
  }

  /// Pauses polling, e.g. while the app is in the background.
  void pause() {
    _isPaused = true;
    _timer?.cancel();
    _timer = null;
    _nextAttemptAt = null;
    notifyListeners();
  }

  /// Resumes polling after a pause and polls right away.
  Future<void> resume() async {
    if (!_isPaused) return;
    _isPaused = false;
    await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      pause();
    } else if (state == AppLifecycleState.resumed) {
      resume();
    }
  }

  void _markActive() {
    _activeStreak = 0;
    _setStatus(MaintenanceStatus.active);
    // A 503 is a definitive answer, so retry on the (shorter) active cadence.
    if (!_isPaused) _scheduleNext();
  }

  Future<void> _poll() async {
    if (_isPolling) {
      await _pollCompleter?.future;
      return;
    }
    _isPolling = true;
    final Completer<void> completer = Completer<void>();
    _pollCompleter = completer;
    _nextAttemptAt = null;
    try {
      final http.Response response = await _httpClient
          .get(Uri.parse(statusUrl))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        // Unreachable gate: keep the last known state rather than guessing.
        notifyListeners();
        return;
      }
      // The endpoint answers a bare JSON boolean.
      final dynamic decoded = jsonDecode(response.body);
      if (decoded == true) {
        if (_status == MaintenanceStatus.active) _activeStreak++;
        _setStatus(MaintenanceStatus.active);
      } else {
        _activeStreak = 0;
        _setStatus(MaintenanceStatus.off);
      }
    } catch (_) {
      // Network failure: keep the last known state and try again later.
      notifyListeners();
    } finally {
      _isPolling = false;
      _pollCompleter = null;
      completer.complete();
      notifyListeners();
    }
  }

  void _setStatus(MaintenanceStatus value) {
    if (_status == value) return;
    _status = value;
    notifyListeners();
  }

  void _scheduleNext() {
    if (_isPaused) return;
    final Duration delay = _status == MaintenanceStatus.active
        ? _activeDelay()
        : pollInterval;
    _schedule(delay);
  }

  Duration _activeDelay() {
    // 30s, 60s, 120s, 120s, … while a window stays open.
    final int seconds =
        pollInterval.inSeconds * (1 << _activeStreak.clamp(0, 8));
    return Duration(
      seconds: seconds > maxPollInterval.inSeconds
          ? maxPollInterval.inSeconds
          : seconds,
    );
  }

  void _schedule(Duration delay) {
    _nextAttemptAt = DateTime.now().add(delay);
    _timer = Timer(delay, () async {
      await _poll();
      _scheduleNext();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_registered == this) _registered = null;
    super.dispose();
  }
}
