import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import '../controllers/configuration_controller.dart';
import '../controllers/maintenance_controller.dart';
import '../models/auth_models.dart';
import 'auth_service.dart';
import 'auth_session_events.dart';
import 'token_storage.dart';
import 'navigation_service.dart';

/// HTTP middleware that handles authentication token management.
///
/// Features:
/// - Automatically attaches Bearer token to requests
/// - Handles 401 responses by refreshing the token
/// - Retries failed requests with the new token
/// - Re-fetches categories on token refresh to prevent stale data
class AuthMiddleware {
  final AuthService _authService;
  final TokenStorage _tokenStorage;

  /// HTTP client used for requests. Can be overridden for testing.
  @visibleForTesting
  http.Client httpClient = http.Client();

  AuthMiddleware({AuthService? authService, TokenStorage? tokenStorage})
    : _authService = authService ?? AuthService(),
      _tokenStorage = tokenStorage ?? TokenStorage();

  /// Performs a GET request.
  Future<http.Response> _doGet(
    String url, {
    Map<String, String>? headers,
  }) async {
    return httpClient.get(Uri.parse(url), headers: headers);
  }

  /// Performs a POST request.
  Future<http.Response> _doPost(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return httpClient.post(Uri.parse(url), headers: headers, body: body);
  }

  /// Performs a PUT request.
  Future<http.Response> _doPut(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return httpClient.put(Uri.parse(url), headers: headers, body: body);
  }

  /// Performs a DELETE request.
  Future<http.Response> _doDelete(
    String url, {
    Map<String, String>? headers,
  }) async {
    return httpClient.delete(Uri.parse(url), headers: headers);
  }

  /// Performs a PATCH request.
  Future<http.Response> _doPatch(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return httpClient.patch(Uri.parse(url), headers: headers, body: body);
  }

  /// Performs an authenticated GET request.
  /// Automatically handles token refresh on 401 responses.
  Future<http.Response> get(String url, {Map<String, String>? headers}) async {
    return _makeRequest('GET', url, headers: headers);
  }

  /// Performs an authenticated POST request.
  /// Automatically handles token refresh on 401 responses.
  Future<http.Response> post(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return _makeRequest('POST', url, headers: headers, body: body);
  }

  /// Performs an authenticated PUT request.
  /// Automatically handles token refresh on 401 responses.
  Future<http.Response> put(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return _makeRequest('PUT', url, headers: headers, body: body);
  }

  /// Performs an authenticated DELETE request.
  /// Automatically handles token refresh on 401 responses.
  Future<http.Response> delete(
    String url, {
    Map<String, String>? headers,
  }) async {
    return _makeRequest('DELETE', url, headers: headers);
  }

  /// Performs an authenticated PATCH request.
  /// Automatically handles token refresh on 401 responses.
  Future<http.Response> patch(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    return _makeRequest('PATCH', url, headers: headers, body: body);
  }

  Future<http.Response> _makeRequest(
    String method,
    String url, {
    Map<String, String>? headers,
    Object? body,
    bool isRetry = false,
  }) async {
    final token = await _tokenStorage.getAccessToken();
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
      ...?headers,
    };

    http.Response response;
    switch (method) {
      case 'GET':
        response = await _doGet(url, headers: requestHeaders);
        break;
      case 'POST':
        response = await _doPost(url, headers: requestHeaders, body: body);
        break;
      case 'PUT':
        response = await _doPut(url, headers: requestHeaders, body: body);
        break;
      case 'PATCH':
        response = await _doPatch(url, headers: requestHeaders, body: body);
        break;
      case 'DELETE':
        response = await _doDelete(url, headers: requestHeaders);
        break;
      default:
        throw UnsupportedError('HTTP method $method not supported');
    }

    // Maintenance window: the reverse proxy answers 503 for every endpoint.
    // Report it so the maintenance gate takes over, and leave the token and
    // retry logic untouched - a 503 says nothing about the credentials.
    if (response.statusCode == MaintenanceController.serviceUnavailableStatus) {
      MaintenanceController.notifyServiceUnavailable();
      return response;
    }

    // A stale response must not clear a newer token generation.
    if (response.statusCode == 423) {
      if (await _clearIfAccessTokenCurrent(token)) {
        AuthSessionEvents.emit(AuthSessionEventType.locked);
        NavigationService.navigatorKey.currentState?.pushReplacementNamed(
          '/account-locked',
        );
      }
      return response;
    }

    // If unauthorized and not already retrying, attempt one token refresh.
    if (response.statusCode == 401 && !isRetry) {
      final refreshResult = await _refreshToken();
      if (refreshResult == AuthRefreshResult.success) {
        // A controller-owned refresh may have returned an inactive token.
        // Re-read the stored claims immediately before every protected retry.
        final storedResult = await _resultForStoredToken();
        if (storedResult == AuthRefreshResult.success) {
          return _makeRequest(
            method,
            url,
            headers: headers,
            body: body,
            isRetry: true,
          );
        }
        if (storedResult == AuthRefreshResult.accountLocked) {
          return http.Response('Account locked', 423);
        }
        return response;
      }
      if (refreshResult == AuthRefreshResult.accountLocked) {
        return http.Response('Account locked', 423);
      }
      if (refreshResult == AuthRefreshResult.maintenance) {
        return http.Response('Maintenance', 503);
      }
      if (refreshResult == AuthRefreshResult.retryable) {
        // Do not let callers mistake a transport failure for confirmed 401.
        return http.Response('Temporary authentication failure', 502);
      }
    }

    if (response.statusCode == 401 &&
        isRetry &&
        await _clearIfAccessTokenCurrent(token)) {
      AuthSessionEvents.emit(AuthSessionEventType.cleared);
    }
    return response;
  }

  /// Shares one in-flight rotation across controllers and HTTP clients.
  Future<AuthRefreshResult> _refreshToken() {
    return AuthRefreshCoordinator.run(_performRefresh);
  }

  /// Refreshes both tokens and validates the new role/active-state snapshots.
  Future<AuthRefreshResult> _performRefresh() async {
    String? refreshToken;
    try {
      refreshToken = await _tokenStorage.getRefreshToken();
      if (refreshToken == null) {
        if (!await _clearIfRefreshTokenCurrent(null)) {
          return await _resultForStoredToken();
        }
        AuthSessionEvents.emit(AuthSessionEventType.cleared);
        return AuthRefreshResult.invalidSession;
      }

      final response = await _authService.refresh(
        RefreshRequest(refreshToken: refreshToken),
      );
      if (await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _resultForStoredToken();
      }
      final claims = AccessTokenClaims.tryFromJwt(response.accessToken);
      if (claims == null || claims.isExpired()) {
        if (!await _clearIfRefreshTokenCurrent(refreshToken)) {
          return await _resultForStoredToken();
        }
        AuthSessionEvents.emit(AuthSessionEventType.cleared);
        return AuthRefreshResult.invalidSession;
      }

      final stored = await _tokenStorage.setTokenPairIfRefreshTokenCurrent(
        response,
        refreshToken,
      );
      if (!stored) return await _resultForStoredToken();
      await _tokenStorage.setAccessTokenClaims(claims);
      if (!claims.isActive) {
        if (!await _clearIfRefreshTokenCurrent(response.refreshToken)) {
          return await _resultForStoredToken();
        }
        _lockAccount();
        return AuthRefreshResult.accountLocked;
      }
      AuthSessionEvents.emit(AuthSessionEventType.changed);

      // Categories are public data, but refresh them with the new token just
      // like the other authenticated state. Failure does not undo rotation.
      try {
        final languageCode = ConfigurationController.currentLanguageCode;
        final cats = await _authService.getCategories(
          languageCode,
          accessToken: response.accessToken,
        );
        final map = <int, String>{for (final c in cats) c.id: c.name};
        await _tokenStorage.setCategories(map);
      } catch (_) {
        debugPrint(
          'Warning: Failed to refresh categories during token refresh',
        );
      }

      return AuthRefreshResult.success;
    } on ApiException catch (e) {
      if (refreshToken != null &&
          await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _resultForStoredToken();
      }
      if (e.statusCode == 423) {
        if (!await _clearIfRefreshTokenCurrent(refreshToken)) {
          return await _resultForStoredToken();
        }
        _lockAccount();
        return AuthRefreshResult.accountLocked;
      }
      if (e.statusCode == 400 || e.statusCode == 401 || e.statusCode == 403) {
        if (!await _clearIfRefreshTokenCurrent(refreshToken)) {
          return await _resultForStoredToken();
        }
        AuthSessionEvents.emit(AuthSessionEventType.cleared);
        return AuthRefreshResult.invalidSession;
      }
      // Maintenance 503 and transport failures preserve the current pair.
      if (e.statusCode == MaintenanceController.serviceUnavailableStatus) {
        return AuthRefreshResult.maintenance;
      }
      return AuthRefreshResult.retryable;
    } catch (_) {
      if (refreshToken != null &&
          await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _resultForStoredToken();
      }
      return AuthRefreshResult.retryable;
    }
  }

  /// Resolves the result after another concurrent request completed refresh.
  Future<AuthRefreshResult> _resultForStoredToken() async {
    final accessToken = await _tokenStorage.getAccessToken();
    final claims = accessToken == null
        ? null
        : AccessTokenClaims.tryFromJwt(accessToken);
    if (claims == null || claims.isExpired()) {
      return AuthRefreshResult.invalidSession;
    }
    if (!claims.isActive) {
      _lockAccount();
      return AuthRefreshResult.accountLocked;
    }
    return AuthRefreshResult.success;
  }

  Future<bool> _clearIfAccessTokenCurrent(String? accessToken) {
    return _tokenStorage.clearAllIfAccessTokenCurrent(accessToken);
  }

  Future<bool> _clearIfRefreshTokenCurrent(String? refreshToken) {
    return _tokenStorage.clearAllIfRefreshTokenCurrent(refreshToken);
  }

  void _lockAccount() {
    AuthSessionEvents.emit(AuthSessionEventType.locked);
    NavigationService.navigatorKey.currentState?.pushReplacementNamed(
      '/account-locked',
    );
  }
}
