import 'dart:async';

/// Session transitions emitted by HTTP middleware for the active auth controller.
enum AuthSessionEventType { changed, locked, cleared }

/// Shared result of an application-wide token refresh.
enum AuthRefreshResult {
  success,
  invalidSession,
  retryable,
  maintenance,
  accountLocked,
}

/// Serializes refreshes across controllers and independent HTTP clients.
abstract final class AuthRefreshCoordinator {
  static Future<AuthRefreshResult>? _ongoing;

  static Future<AuthRefreshResult> run(
    Future<AuthRefreshResult> Function() action,
  ) async {
    final ongoing = _ongoing;
    if (ongoing != null) return await ongoing;

    final refresh = action();
    _ongoing = refresh;
    try {
      return await refresh;
    } finally {
      if (identical(_ongoing, refresh)) _ongoing = null;
    }
  }
}

/// A process-wide session transition. Tokens remain in persistent storage; this
/// channel only tells interested controllers to reconcile memory from storage.
class AuthSessionEvent {
  const AuthSessionEvent(this.type);

  final AuthSessionEventType type;
}

/// Application-scoped session notifications shared by independent HTTP clients.
abstract final class AuthSessionEvents {
  static final StreamController<AuthSessionEvent> _controller =
      StreamController<AuthSessionEvent>.broadcast();

  static Stream<AuthSessionEvent> get stream => _controller.stream;

  static void emit(AuthSessionEventType type) {
    _controller.add(AuthSessionEvent(type));
  }
}
