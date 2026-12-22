import 'dart:async';

import 'package:flutter/widgets.dart';
import '../controllers/configuration_controller.dart';
import '../controllers/maintenance_controller.dart';
import '../models/auth_models.dart';
import '../l10n/auth_error_localization.dart';
import '../services/auth_service.dart';
import '../services/auth_session_events.dart';
import '../services/token_storage.dart';
import '../utils/error_handler.dart';

export '../services/auth_session_events.dart' show AuthRefreshResult;

/// Controller for managing authentication state.
///
/// Uses [ChangeNotifier] to notify listeners of state changes.
class AuthController extends ChangeNotifier {
  final AuthService _authService;
  final TokenStorage _tokenStorage;
  final MaintenanceController? maintenanceController;
  late final StreamSubscription<AuthSessionEvent> _sessionSubscription;

  bool _restoreAfterMaintenance = false;
  bool _restorationRetryPending = false;
  bool _isAuthenticated = false;
  bool _isLoading = false;
  bool _showLoginPage = false;
  AuthError? _error;
  String? _username;
  String? _email;
  int? _birthYear;
  String? _gender;
  String? _nationality;
  String? _region;
  UserRole? _role;
  bool _isActive = true;
  bool _isAccountLocked = false;
  Map<int, String> _categories = {};
  List<Country> _countries = [];
  List<Region> _regions = [];

  AuthController({
    AuthService? authService,
    TokenStorage? tokenStorage,
    this.maintenanceController,
  }) : _authService = authService ?? AuthService(),
       _tokenStorage = tokenStorage ?? TokenStorage() {
    _sessionSubscription = AuthSessionEvents.stream.listen(_onSessionEvent);
    maintenanceController?.addListener(_handleMaintenanceChanged);
  }

  void _handleMaintenanceChanged() {
    if (!_restoreAfterMaintenance ||
        maintenanceController?.status != MaintenanceStatus.off) {
      return;
    }
    if (_isLoading) {
      _restorationRetryPending = true;
      return;
    }
    unawaited(checkAuthStatus());
  }

  void _onSessionEvent(AuthSessionEvent event) {
    switch (event.type) {
      case AuthSessionEventType.changed:
        unawaited(syncSessionFromStorage());
      case AuthSessionEventType.locked:
        _markAccountLocked();
      case AuthSessionEventType.cleared:
        _clearAuthenticationState();
        _showLoginPage = true;
        notifyListeners();
    }
  }

  @override
  void dispose() {
    maintenanceController?.removeListener(_handleMaintenanceChanged);
    _sessionSubscription.cancel();
    super.dispose();
  }

  /// Whether a user is currently authenticated.
  bool get isAuthenticated => _isAuthenticated;

  /// Whether an authentication operation is in progress.
  bool get isLoading => _isLoading;

  /// Whether the login page should be shown instead of the home page
  /// for unauthenticated users (e.g. after a 401 on a restricted endpoint).
  bool get showLoginPage => _showLoginPage;

  /// The current authentication error, if any. UI code localizes it via the
  /// [localizedAuthError] helper using the [AuthError.code] and [detail].
  AuthError? get error => _error;

  /// The username of the currently logged-in user.
  String? get username => _username;

  /// The email address of the currently logged-in user.
  String? get email => _email;

  /// The birth year of the currently logged-in user.
  int? get birthYear => _birthYear;

  /// The gender of the currently logged-in user.
  String? get gender => _gender;

  /// The nationality of the currently logged-in user.
  String? get nationality => _nationality;

  /// The region of the currently logged-in user.
  String? get region => _region;

  /// The role snapshot carried by the current access token.
  ///
  /// A null role fails closed and never grants administrative navigation.
  UserRole? get role => _role;

  /// The active-state snapshot carried by the current access token.
  bool get isActive => _isActive;

  /// Whether the backend or token identified the account as inactive.
  bool get isAccountLocked => _isAccountLocked;

  /// Whether the current token may access question/answer moderation.
  bool get canModerateQuestions =>
      !_isAccountLocked &&
      (_role == UserRole.questionAdmin || _role == UserRole.superAdmin);

  /// Whether the current token may access user and maintenance administration.
  bool get isSuperAdmin => !_isAccountLocked && _role == UserRole.superAdmin;

  /// The available question categories as a mapping of category id to name.
  Map<int, String> get categories => _categories;

  /// The list of available countries for nationality selection.
  List<Country> get countries => _countries;

  /// The list of available regions for region selection.
  List<Region> get regions => _regions;

  /// Restores a session from valid token claims, refreshing legacy or expired
  /// access tokens before any administrative state is exposed.
  Future<void> checkAuthStatus() async {
    _setLoading(true);
    _showLoginPage = false;
    _restoreAfterMaintenance = false;
    _restorationRetryPending = false;
    try {
      if (await _tokenStorage.hasTokens()) {
        await _restoreCachedProfile();
        _categories = await _tokenStorage.getCategories();
        final result = await _restoreSessionFromTokens();
        switch (result) {
          case AuthRefreshResult.success:
            break;
          case AuthRefreshResult.invalidSession:
            await _tokenStorage.clearAll();
            _clearAuthenticationState();
          case AuthRefreshResult.retryable:
            // Transport failures are not authentication failures.
            _clearAuthenticationState();
          case AuthRefreshResult.maintenance:
            // Keep tokens and automatically restore when maintenance ends.
            _restoreAfterMaintenance = true;
            _clearAuthenticationState();
          case AuthRefreshResult.accountLocked:
            _markAccountLocked();
        }
      } else {
        await _tokenStorage.clearAll();
        _clearAuthenticationState();
      }

      // Public data remains available when restoration fails or no session exists.
      await _loadCountriesAndRegions();
      await reloadCategories(ConfigurationController.currentLanguageCode);
    } catch (_) {
      await _tokenStorage.clearAll();
      _clearAuthenticationState();
    } finally {
      _setLoading(false);
      if (_restorationRetryPending) {
        _restorationRetryPending = false;
        unawaited(checkAuthStatus());
      }
    }
  }

  /// Restores the access-token snapshot and cached non-authorization profile.
  Future<AuthRefreshResult> _restoreSessionFromTokens() async {
    final accessToken = await _tokenStorage.getAccessToken();
    if (accessToken == null) return AuthRefreshResult.invalidSession;

    var claims = AccessTokenClaims.tryFromJwt(accessToken);
    if (claims == null || claims.isExpired()) {
      // Legacy tokens have no role claim and must never be interpreted through
      // their old administration boolean.
      final result = await refreshSessionWithStatus();
      if (result != AuthRefreshResult.success) return result;
      final refreshedToken = await _tokenStorage.getAccessToken();
      claims = refreshedToken == null
          ? null
          : AccessTokenClaims.tryFromJwt(refreshedToken);
    }
    if (claims == null || claims.isExpired()) {
      return AuthRefreshResult.invalidSession;
    }

    _applyClaims(claims);
    await _tokenStorage.setAccessTokenClaims(claims);
    _isAuthenticated = true;
    _isAccountLocked = !claims.isActive;
    notifyListeners();
    return AuthRefreshResult.success;
  }

  /// Refreshes both tokens. A successful refresh can still contain an inactive
  /// token, so callers must also check [isAccountLocked] before retrying.
  Future<bool> refreshSession() async {
    final result = await refreshSessionWithStatus();
    return result == AuthRefreshResult.success;
  }

  /// Refreshes with explicit failure semantics and generation-safe cleanup.
  Future<AuthRefreshResult> refreshSessionWithStatus() {
    return AuthRefreshCoordinator.run(_performRefresh);
  }

  Future<AuthRefreshResult> _performRefresh() async {
    String? refreshToken;
    try {
      refreshToken = await _tokenStorage.getRefreshToken();
      if (refreshToken == null) {
        await _invalidateSession();
        return AuthRefreshResult.invalidSession;
      }
      final response = await _authService.refresh(
        RefreshRequest(refreshToken: refreshToken),
      );

      // Another request may have rotated the pair while this call was away.
      if (await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _storedSessionResult();
      }
      final claims = AccessTokenClaims.tryFromJwt(response.accessToken);
      if (claims == null || claims.isExpired()) {
        if (!await _clearSessionGeneration(refreshToken)) {
          return await _storedSessionResult();
        }
        return AuthRefreshResult.invalidSession;
      }

      final stored = await _tokenStorage.setTokenPairIfRefreshTokenCurrent(
        response,
        refreshToken,
      );
      if (!stored) return await _storedSessionResult();
      await _tokenStorage.setAccessTokenClaims(claims);
      _applyClaims(claims);
      _isAuthenticated = true;
      _isAccountLocked = !claims.isActive;
      _showLoginPage = false;
      notifyListeners();
      return AuthRefreshResult.success;
    } on ApiException catch (e) {
      if (refreshToken != null &&
          await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _storedSessionResult();
      }
      if (e.statusCode == 423) {
        if (refreshToken != null &&
            !await _clearSessionGeneration(refreshToken)) {
          return await _storedSessionResult();
        }
        _markAccountLocked();
        return AuthRefreshResult.accountLocked;
      }
      if (e.statusCode == 400 || e.statusCode == 401 || e.statusCode == 403) {
        if (refreshToken != null &&
            !await _clearSessionGeneration(refreshToken)) {
          return await _storedSessionResult();
        }
        return AuthRefreshResult.invalidSession;
      }
      // Maintenance and transport failures must never erase the session.
      if (e.statusCode == MaintenanceController.serviceUnavailableStatus) {
        return AuthRefreshResult.maintenance;
      }
      return AuthRefreshResult.retryable;
    } catch (_) {
      if (refreshToken != null &&
          await _tokenStorage.getRefreshToken() != refreshToken) {
        return await _storedSessionResult();
      }
      return AuthRefreshResult.retryable;
    }
  }

  /// Applies a token pair installed by a concurrent refresh.
  Future<AuthRefreshResult> _storedSessionResult() async {
    final accessToken = await _tokenStorage.getAccessToken();
    final claims = accessToken == null
        ? null
        : AccessTokenClaims.tryFromJwt(accessToken);
    if (claims == null || claims.isExpired()) {
      return AuthRefreshResult.invalidSession;
    }
    _applyClaims(claims);
    _isAuthenticated = true;
    _isAccountLocked = !claims.isActive;
    notifyListeners();
    return AuthRefreshResult.success;
  }

  /// Clears storage only if the failed refresh token is still current.
  Future<bool> _clearSessionGeneration(String refreshToken) async {
    final cleared = await _tokenStorage.clearAllIfRefreshTokenCurrent(
      refreshToken,
    );
    if (!cleared) return false;
    _clearAuthenticationState();
    notifyListeners();
    return true;
  }

  Future<void> _invalidateSession() async {
    await _tokenStorage.clearAll();
    _clearAuthenticationState();
    notifyListeners();
  }

  /// Reconciles in-memory navigation state after middleware rotated tokens.
  Future<bool> syncSessionFromStorage() async {
    final accessToken = await _tokenStorage.getAccessToken();
    final claims = accessToken == null
        ? null
        : AccessTokenClaims.tryFromJwt(accessToken);
    if (claims == null || claims.isExpired()) {
      _clearAuthenticationState();
      _showLoginPage = true;
      notifyListeners();
      return false;
    }
    _applyClaims(claims);
    _isAuthenticated = true;
    _isAccountLocked = !claims.isActive;
    await _tokenStorage.setAccessTokenClaims(claims);
    notifyListeners();
    return true;
  }

  void _applyClaims(AccessTokenClaims claims) {
    _username = claims.username;
    _role = claims.role;
    _isActive = claims.isActive;
  }

  Future<void> _restoreCachedProfile() async {
    _email = await _tokenStorage.getEmail();
    _birthYear = await _tokenStorage.getBirthYear();
    _gender = await _tokenStorage.getGender();
    _nationality = await _tokenStorage.getNationality();
    _region = await _tokenStorage.getRegion();
  }

  void _clearAuthenticationState() {
    _isAuthenticated = false;
    _username = null;
    _email = null;
    _birthYear = null;
    _gender = null;
    _nationality = null;
    _region = null;
    _role = null;
    _isActive = false;
    _isAccountLocked = false;
    _categories = {};
  }

  /// Loads countries and regions from the public endpoints.
  Future<void> _loadCountriesAndRegions() async {
    try {
      final countries = await _authService.getCountries();
      final regions = await _authService.getRegions();
      _countries = countries;
      _regions = regions;
      notifyListeners();
    } catch (_) {
      // Silently fail - countries/regions are optional for basic functionality
    }
  }

  /// Re-fetches the category id -> name mapping for [languageCode], updates
  /// [categories] and persists the new mapping.
  ///
  /// Pass [accessToken] when the request must be authenticated with a fresh
  /// token (e.g. right after a successful login). Failures are swallowed:
  /// the previous mapping stays in place, since browsing also works without
  /// a category filter.
  Future<void> reloadCategories(
    String languageCode, {
    String? accessToken,
  }) async {
    try {
      final cats = await _authService.getCategories(
        languageCode,
        accessToken: accessToken,
      );
      final map = <int, String>{for (final c in cats) c.id: c.name};
      _categories = map;
      await _tokenStorage.setCategories(map);
      notifyListeners();
    } catch (_) {
      // Category fetch failed — keep the previous mapping; the user can
      // still browse questions without a category filter.
    }
  }

  /// Registers a new user account.
  /// Returns true on success, false on failure.
  Future<bool> register({
    required String username,
    required String email,
    required String password,
    int? birthYear,
    String? gender,
    String? nationality,
    String? region,
  }) async {
    _setLoading(true);
    _clearError();

    try {
      final request = RegisterRequest(
        username: username,
        email: email,
        password: password,
        birthYear: birthYear,
        gender: gender,
        nationality: nationality,
        region: region,
      );

      final user = await _authService.register(request);
      if (user.role != UserRole.user) {
        _setError(
          const AuthError(
            'registrationFailed',
            'The backend did not return the expected user role',
          ),
        );
        _setLoading(false);
        return false;
      }
      _setLoading(false);
      return true;
    } on ApiException catch (e) {
      _setError(_errorFromApi(e));
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'registrationFailed'));
      _setLoading(false);
      return false;
    }
  }

  /// Logs in a user with the given credentials.
  /// Returns true on success, false on failure.
  Future<bool> login({
    required String username,
    required String password,
  }) async {
    _setLoading(true);
    _clearError();

    try {
      final response = await _authService.login(
        LoginRequest(username: username, password: password),
      );
      await _tokenStorage.setTokenPair(response);

      var claims = AccessTokenClaims.tryFromJwt(response.accessToken);
      if (claims == null || claims.isExpired()) {
        final refreshResult = await refreshSessionWithStatus();
        if ((refreshResult == AuthRefreshResult.retryable ||
            refreshResult == AuthRefreshResult.maintenance)) {
          _setError(
            const AuthError(
              'server',
              'Session refresh is temporarily unavailable',
            ),
          );
          _setLoading(false);
          return false;
        }
        if (refreshResult == AuthRefreshResult.accountLocked) {
          _setLoading(false);
          return true;
        }
        if (refreshResult != AuthRefreshResult.success) {
          throw const ApiException('Unable to restore the session', 401);
        }
        final refreshedToken = await _tokenStorage.getAccessToken();
        claims = refreshedToken == null
            ? null
            : AccessTokenClaims.tryFromJwt(refreshedToken);
      }
      if (claims == null || claims.isExpired()) {
        throw const ApiException('Invalid access token', 401);
      }

      final currentAccessToken =
          await _tokenStorage.getAccessToken() ?? response.accessToken;
      await _tokenStorage.setAccessTokenClaims(claims);
      await _tokenStorage.setUsername(claims.username);
      _applyClaims(claims);
      _isAuthenticated = true;
      _isAccountLocked = !claims.isActive;

      // An inactive account can log in, but protected requests are not usable.
      if (claims.isActive) {
        try {
          final user = await _authService.getCurrentUser(currentAccessToken);
          await _applyUserProfile(user);
          if (user.role != _role) {
            // `/me` reads the database while authorization uses the token
            // snapshot. Refresh before enabling navigation for the newer role.
            final refreshResult = await refreshSessionWithStatus();
            if ((refreshResult == AuthRefreshResult.retryable ||
                refreshResult == AuthRefreshResult.maintenance)) {
              _setError(
                const AuthError(
                  'server',
                  'Session refresh is temporarily unavailable',
                ),
              );
              _setLoading(false);
              return false;
            }
            if (refreshResult == AuthRefreshResult.accountLocked ||
                _isAccountLocked) {
              _setLoading(false);
              return true;
            }
            if (refreshResult != AuthRefreshResult.success) {
              throw const ApiException('Session refresh required', 401);
            }
          }
        } on ApiException catch (e) {
          if (e.statusCode == 423) {
            _markAccountLocked();
          } else if (e.statusCode == 401) {
            rethrow;
          }
          // Other profile failures leave demographics empty; token claims still
          // provide a fail-closed role for navigation.
        } catch (_) {
          // Transport and parsing failures likewise must not discard a valid login.
        }
      }

      await _loadCountriesAndRegions();
      final currentToken = await _tokenStorage.getAccessToken();
      await reloadCategories(
        ConfigurationController.currentLanguageCode,
        accessToken: currentToken,
      );

      _setLoading(false);
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 423) {
        _markAccountLocked();
        _setLoading(false);
        return true;
      }
      if (e.statusCode == 401) {
        await _tokenStorage.clearAll();
        _clearAuthenticationState();
      }
      _setError(_errorFromApi(e));
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'loginFailed'));
      _setLoading(false);
      return false;
    }
  }

  /// Applies profile fields without treating the database role as a token claim.
  Future<void> _applyUserProfile(User user) async {
    _username = user.username;
    _email = user.email;
    _birthYear = user.birthYear;
    _gender = user.gender;
    _nationality = user.nationality;
    _region = user.region;
    await _tokenStorage.setUsername(user.username);
    if (user.email.isNotEmpty) {
      await _tokenStorage.setEmail(user.email);
    }
    if (user.birthYear != null) {
      await _tokenStorage.setBirthYear(user.birthYear!);
    }
    if (user.gender != null) {
      await _tokenStorage.setGender(user.gender!);
    }
    if (user.nationality != null) {
      await _tokenStorage.setNationality(user.nationality!);
    }
    if (user.region != null) {
      await _tokenStorage.setRegion(user.region!);
    }
  }

  void _markAccountLocked() {
    _isActive = false;
    _isAccountLocked = true;
    _role = null;
    notifyListeners();
  }

  /// Logs out the current user.
  /// Clears all stored tokens regardless of API response.
  ///
  /// When [showLoginPage] is `true`, [AuthGate] will display the
  /// login screen instead of the home screen after logout. This is
  /// useful when an unauthenticated user hits a restricted endpoint
  /// and needs to be redirected to login.
  Future<void> logout({bool showLoginPage = false}) async {
    _setLoading(true);

    try {
      final refreshToken = await _tokenStorage.getRefreshToken();
      final accessToken = await _tokenStorage.getAccessToken();

      if (refreshToken != null && accessToken != null) {
        final request = LogoutRequest(refreshToken: refreshToken);
        await _authService.logout(request, accessToken);
      }
    } catch (e) {
      // Log the error but continue with local logout
      debugPrint('Logout API error: $e');
    } finally {
      await _tokenStorage.clearAll();
      _clearAuthenticationState();
      _showLoginPage = showLoginPage;
      _setLoading(false);
    }
  }

  /// Requests a password-reset link by submitting the user's [email] to the
  /// `/user/password/forgot` endpoint.
  ///
  /// The backend always returns a generic success response regardless of
  /// whether the email belongs to an account — preventing enumeration. This
  /// method always returns `true` on a 200 response so the UI can show the
  /// same informational message in every case.
  ///
  /// Returns `false` only when the request fails due to a client-side issue
  /// (e.g. missing email) or a network/server error.
  Future<bool> forgotPassword(String email) async {
    _setLoading(true);
    _clearError();

    try {
      final request = ForgotPasswordRequest(email: email);
      await _authService.forgotPassword(request);
      _setLoading(false);
      return true;
    } on ApiException catch (e) {
      if (e.code == 'requestFailed') {
        _setError(
          AuthError(
            'forgotPasswordFailed',
            'Request failed with status ${e.statusCode}',
          ),
        );
      } else {
        _setError(AuthError('forgotPasswordFailed', e.message));
      }
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'forgotPasswordFailed'));
      _setLoading(false);
      return false;
    }
  }

  /// Consumes a password-reset [token] together with a new [password] via
  /// the `/user/password/reset` endpoint.
  ///
  /// On success, all stored tokens are cleared (the backend revokes refresh
  /// tokens as part of the reset) and the user is marked as unauthenticated.
  ///
  /// Returns `true` on success, `false` on failure. On failure an [error] is
  /// set so the UI can localize it via [localizedAuthError].
  Future<bool> resetPassword(String token, String password) async {
    _setLoading(true);
    _clearError();

    try {
      await _authService.resetPassword(token, password);

      // The backend revokes all refresh tokens on password reset, so the
      // local session is no longer valid — clear everything.
      await _tokenStorage.clearAll();
      _clearAuthenticationState();

      _setLoading(false);
      return true;
    } on ApiException catch (e) {
      if (e.code == 'requestFailed') {
        _setError(
          AuthError(
            'passwordResetTokenInvalid',
            'Request failed with status ${e.statusCode}',
          ),
        );
      } else {
        // The backend returns a descriptive message for invalid/expired/used
        // tokens (e.g. "Invalid or expired token"), so surface it directly.
        _setError(AuthError('passwordResetTokenInvalid', e.message));
      }
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'passwordResetTokenInvalid'));
      _setLoading(false);
      return false;
    }
  }

  /// Deletes the authenticated user's account via the `/users/me/delete`
  /// endpoint.
  /// Returns `true` on success, `false` on failure. On failure an [error] is set
  /// so the UI can localize it via [localizedAuthError].
  Future<bool> deleteAccount() async {
    _setLoading(true);
    _clearError();

    try {
      final accessToken = await _tokenStorage.getAccessToken();
      debugPrint('AuthController.deleteAccount: accessToken=$accessToken');

      if (accessToken == null) {
        _setError(const AuthError('deleteAccountFailed', 'Not authenticated'));
        _setLoading(false);
        return false;
      }

      await _authService.deleteAccount(accessToken);
      // Account deleted - clear local state
      await _tokenStorage.clearAll();
      _clearAuthenticationState();
      _setLoading(false);
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.code == 'requestFailed') {
        _setError(
          AuthError(
            'deleteAccountFailed',
            'Request failed with status ${e.statusCode}',
          ),
        );
      } else {
        _setError(AuthError('deleteAccountFailed', e.message));
      }
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'deleteAccountFailed'));
      _setLoading(false);
      return false;
    }
  }

  /// Fetches the current user's profile from the backend (`/me`) and refreshes
  /// the locally cached details (username, email, birth year, gender, nationality
  /// and region).
  ///
  /// This is used by the account-details screen to populate fields that were
  /// not available when an older session was restored from storage (e.g. the
  /// email address).
  ///
  /// Returns `true` if the profile was successfully loaded, `false` otherwise.
  /// Errors are swallowed so the UI can fall back to already-stored values.
  Future<bool> loadUserDetails() async {
    try {
      final accessToken = await _tokenStorage.getAccessToken();
      if (accessToken == null) return false;

      User user;
      try {
        user = await _authService.getCurrentUser(accessToken);
      } on ApiException catch (e) {
        if (e.statusCode != 401) rethrow;
        final refreshResult = await refreshSessionWithStatus();
        if (refreshResult == AuthRefreshResult.invalidSession) rethrow;
        if (refreshResult != AuthRefreshResult.success || _isAccountLocked) {
          return false;
        }
        final refreshedToken = await _tokenStorage.getAccessToken();
        if (refreshedToken == null) return false;
        // Retry exactly once with the rotated, active access token.
        user = await _authService.getCurrentUser(refreshedToken);
      }

      await _applyUserProfile(user);
      if (user.role != _role) {
        final refreshResult = await refreshSessionWithStatus();
        if (refreshResult == AuthRefreshResult.invalidSession) {
          _showLoginPage = true;
          notifyListeners();
          return false;
        }
        if (refreshResult != AuthRefreshResult.success || _isAccountLocked) {
          return false;
        }
      }
      if (!user.isActive) _markAccountLocked();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 423) {
        await _tokenStorage.clearAll();
        _markAccountLocked();
      } else if (e.statusCode == 401) {
        await _tokenStorage.clearAll();
        _clearAuthenticationState();
        _showLoginPage = true;
      }
      notifyListeners();
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Updates the authenticated user's own profile (email, gender, password,
  /// nationality and/or region) via the `PATCH /me` endpoint.
  ///
  /// Returns `true` on success (the locally cached profile is refreshed from
  /// the server response) and `false` on failure. On failure an [error] is set
  /// so the UI can localize it via [localizedAuthError].
  Future<bool> updateUser(UpdateUserRequest request) async {
    _setLoading(true);
    _clearError();

    try {
      final accessToken = await _tokenStorage.getAccessToken();
      if (accessToken == null) {
        _setError(const AuthError('profileUpdateFailed', 'Not authenticated'));
        _setLoading(false);
        return false;
      }

      User user;
      try {
        user = await _authService.updateCurrentUser(accessToken, request);
      } on ApiException catch (e) {
        if (e.statusCode != 401) rethrow;
        final refreshResult = await refreshSessionWithStatus();
        if (refreshResult == AuthRefreshResult.invalidSession) rethrow;
        if (refreshResult != AuthRefreshResult.success || _isAccountLocked) {
          _setLoading(false);
          return false;
        }
        final refreshedToken = await _tokenStorage.getAccessToken();
        if (refreshedToken == null) {
          throw const ApiException('Not authenticated', 401);
        }
        user = await _authService.updateCurrentUser(refreshedToken, request);
      }
      await _applyUserProfile(user);
      // Role remains read-only and authorization still follows the token.
      if (user.role != _role) {
        final refreshResult = await refreshSessionWithStatus();
        if (refreshResult == AuthRefreshResult.invalidSession) {
          throw const ApiException('Session refresh required', 401);
        }
        if (refreshResult != AuthRefreshResult.success || _isAccountLocked) {
          _setLoading(false);
          return false;
        }
      }
      if (!user.isActive) _markAccountLocked();
      _setLoading(false);
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 423) {
        await _tokenStorage.clearAll();
        _markAccountLocked();
      } else if (e.statusCode == 401) {
        await _tokenStorage.clearAll();
        _clearAuthenticationState();
        _showLoginPage = true;
      }
      if (e.code == 'requestFailed') {
        _setError(
          AuthError(
            'profileUpdateFailed',
            'Request failed with status ${e.statusCode}',
          ),
        );
      } else {
        _setError(AuthError('profileUpdateFailed', e.message));
      }
      _setLoading(false);
      return false;
    } catch (e) {
      _setError(_errorFromException(e, 'profileUpdateFailed'));
      _setLoading(false);
      return false;
    }
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  /// Maps an [ApiException] to a localizable [AuthError].
  AuthError _errorFromApi(ApiException e) {
    if (e.code == 'requestFailed') {
      return AuthError('requestFailed', e.statusCode.toString());
    }
    return AuthError('server', e.message);
  }

  /// Maps a non-[ApiException] (typically a transport-level error such as
  /// [SocketException] or [TimeoutException]) to a localizable [AuthError].
  ///
  /// Network/transport errors receive a dedicated code so that
  /// [localizedAuthError] can render a friendly, localized message instead of
  /// leaking the raw Dart exception text. Everything else is surfaced as
  /// [fallbackCode] with the exception's own [toString] as the detail so that
  /// genuine server messages are still preserved.
  AuthError _errorFromException(Object error, String fallbackCode) {
    return switch (classifyError(error)) {
      ErrorType.noConnection => const AuthError('connectionFailed', null),
      ErrorType.timeout => const AuthError('connectionTimeout', null),
      ErrorType.sslError => const AuthError('sslError', null),
      ErrorType.malformedResponse ||
      ErrorType.unknown => AuthError(fallbackCode, error.toString()),
    };
  }

  void _setError(AuthError error) {
    _error = error;
    notifyListeners();
  }

  void _clearError() {
    _error = null;
  }

  /// Clears the current error message.
  void clearError() {
    _clearError();
    notifyListeners();
  }
}
