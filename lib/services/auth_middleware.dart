import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import '../controllers/configuration_controller.dart';
import '../controllers/maintenance_controller.dart';
import '../models/auth_models.dart';
import 'auth_service.dart';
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
  bool _isRefreshing = false;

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

    // Handle account locked (423) immediately: clear stored tokens and navigate to the account-locked page.
    if (response.statusCode == 423) {
      await _tokenStorage.clearAll();
      // Navigate to the account locked screen using the global navigator key.
      NavigationService.navigatorKey.currentState?.pushReplacementNamed(
        '/account-locked',
      );
      // Return the response so callers can still inspect it if needed.
      return response;
    }

    // If unauthorized and not already retrying, attempt token refresh
    if (response.statusCode == 401 && !isRetry) {
      final refreshed = await _refreshToken();
      if (refreshed) {
        // Retry the request with the new token
        return _makeRequest(
          method,
          url,
          headers: headers,
          body: body,
          isRetry: true,
        );
      }
    }

    return response;
  }

  /// Attempts to refresh the access token using the stored refresh token.
  /// Also re-fetches categories with the new token to prevent stale data.
  /// Returns true if successful, false otherwise.
  Future<bool> _refreshToken() async {
    if (_isRefreshing) {
      // Wait for the ongoing refresh to complete
      while (_isRefreshing) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      return await _tokenStorage.hasTokens();
    }

    _isRefreshing = true;
    try {
      final refreshToken = await _tokenStorage.getRefreshToken();
      if (refreshToken == null) {
        return false;
      }

      final request = RefreshRequest(refreshToken: refreshToken);
      final response = await _authService.refresh(request);

      await _tokenStorage.setAccessToken(response.accessToken);
      await _tokenStorage.setRefreshToken(response.refreshToken);

      // Re-fetch categories with the new token to ensure they stay up-to-date
      try {
        final languageCode = ConfigurationController.currentLanguageCode;
        final cats = await _authService.getCategories(
          languageCode,
          accessToken: response.accessToken,
        );
        final map = <int, String>{for (final c in cats) c.id: c.name};
        await _tokenStorage.setCategories(map);
      } catch (_) {
        // Category fetch failed but token refresh succeeded.
        // User can still browse questions without category filter.
        debugPrint(
          'Warning: Failed to refresh categories during token refresh',
        );
      }

      return true;
    } on ApiException catch (e) {
      // If refresh fails with 401, tokens are invalid - clear them
      if (e.statusCode == 401) {
        await _tokenStorage.clearAll();
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _isRefreshing = false;
    }
  }
}
