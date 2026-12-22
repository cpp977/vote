import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/maintenance_controller.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/category_models.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/services/auth_session_events.dart';
import 'package:vote/services/token_storage.dart';

String _encodeJwtPart(Map<String, Object?> value) =>
    base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

String _createJwt(Map<String, Object?> payload) {
  final header = _encodeJwtPart(const {'alg': 'none', 'typ': 'JWT'});
  return '$header.${_encodeJwtPart(payload)}.signature';
}

String _createAccessToken({
  String subject = 'user-id',
  String username = 'alice',
  UserRole role = UserRole.user,
  bool isActive = true,
  DateTime? expiresAt,
  Map<String, Object?> additionalClaims = const {},
}) {
  final expiration =
      (expiresAt ?? DateTime.now().add(const Duration(hours: 1)))
          .millisecondsSinceEpoch ~/
      1000;
  return _createJwt({
    'sub': subject,
    'username': username,
    'role': role.wireName,
    'is_active': isActive,
    'type': 'access',
    'exp': expiration,
    ...additionalClaims,
  });
}

String _createLegacyAccessToken({
  String username = 'alice',
  bool legacyAdmin = true,
  DateTime? expiresAt,
}) {
  final expiration =
      (expiresAt ?? DateTime.now().add(const Duration(hours: 1)))
          .millisecondsSinceEpoch ~/
      1000;
  return _createJwt({
    'sub': 'user-id',
    'username': username,
    'is_admin': legacyAdmin,
    'type': 'access',
    'exp': expiration,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthController', () {
    late FakeAuthService authService;
    late FakeTokenStorage tokenStorage;
    late AuthController controller;

    setUp(() {
      authService = FakeAuthService();
      tokenStorage = FakeTokenStorage();
      controller = AuthController(
        authService: authService,
        tokenStorage: tokenStorage,
      );
    });

    tearDown(() {
      controller.dispose();
    });

    void seedSession({
      String username = 'alice',
      UserRole role = UserRole.user,
      bool isActive = true,
      String? accessToken,
      String refreshToken = 'refresh-token',
    }) {
      tokenStorage.accessTokenResult =
          accessToken ??
          _createAccessToken(
            username: username,
            role: role,
            isActive: isActive,
          );
      tokenStorage.refreshTokenResult = refreshToken;
      tokenStorage.hasTokensResult = true;
    }

    Future<void> restoreSession({
      String username = 'alice',
      UserRole role = UserRole.user,
      bool isActive = true,
    }) async {
      seedSession(username: username, role: role, isActive: isActive);
      final restored = await controller.syncSessionFromStorage();
      expect(restored, isTrue);
    }

    // ── checkAuthStatus ──────────────────────

    group('checkAuthStatus', () {
      test('sets isAuthenticated when valid tokens exist', () async {
        seedSession(username: 'alice');
        tokenStorage.usernameResult = 'alice';
        tokenStorage.emailResult = 'alice@example.com';
        tokenStorage.birthYearResult = 1990;
        tokenStorage.genderResult = 'f';
        tokenStorage.nationalityResult = 'US';
        // checkAuthStatus refreshes the categories from the backend, so the
        // service result (not the stored copy) determines the mapping.
        authService.categoriesResult = [
          const Category(id: 1, name: 'General', language: 'en'),
        ];
        tokenStorage.categoriesResult = {1: 'General'};

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isTrue);
        expect(controller.username, 'alice');
        expect(controller.email, 'alice@example.com');
        expect(controller.birthYear, 1990);
        expect(controller.gender, 'f');
        expect(controller.nationality, 'US');
        expect(controller.role, UserRole.user);
        expect(controller.isActive, isTrue);
        expect(controller.isAccountLocked, isFalse);
        expect(controller.categories, {1: 'General'});
        expect(controller.isLoading, isFalse);
        expect(authService.refreshCallCount, 0);
      });

      test('restores every valid role with explicit role getters', () async {
        for (final role in UserRole.values) {
          final service = FakeAuthService();
          final storage = FakeTokenStorage()
            ..accessTokenResult = _createAccessToken(
              username: role.wireName,
              role: role,
            )
            ..refreshTokenResult = 'refresh-token';
          final authController = AuthController(
            authService: service,
            tokenStorage: storage,
          );
          addTearDown(authController.dispose);

          await authController.checkAuthStatus();

          expect(
            authController.role,
            role,
            reason: 'role restoration for ${role.wireName}',
          );
          expect(
            authController.canModerateQuestions,
            role != UserRole.user,
            reason: 'moderation getter for ${role.wireName}',
          );
          expect(
            authController.isSuperAdmin,
            role == UserRole.superAdmin,
            reason: 'super-admin getter for ${role.wireName}',
          );
          expect(storage.roleStored, role);
          expect(storage.isActiveStored, isTrue);
        }
      });

      test(
        'refreshes a legacy admin token without inferring its role',
        () async {
          final refreshedAccessToken = _createAccessToken(
            username: 'alice',
            role: UserRole.questionAdmin,
          );
          seedSession(
            accessToken: _createLegacyAccessToken(legacyAdmin: true),
            refreshToken: 'legacy-refresh',
          );
          authService.refreshResult = AuthResponse(
            accessToken: refreshedAccessToken,
            refreshToken: 'rotated-refresh',
          );

          await controller.checkAuthStatus();

          expect(controller.isAuthenticated, isTrue);
          expect(controller.role, UserRole.questionAdmin);
          expect(controller.canModerateQuestions, isTrue);
          expect(controller.isSuperAdmin, isFalse);
          expect(authService.refreshCallCount, 1);
          expect(
            authService.lastRefreshRequest?.refreshToken,
            'legacy-refresh',
          );
          expect(tokenStorage.accessTokenResult, refreshedAccessToken);
          expect(tokenStorage.refreshTokenResult, 'rotated-refresh');
          expect(tokenStorage.roleStored, UserRole.questionAdmin);
        },
      );

      test('refreshes an expired access token during restoration', () async {
        final refreshedAccessToken = _createAccessToken(
          role: UserRole.superAdmin,
        );
        seedSession(
          accessToken: _createAccessToken(
            expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
          ),
          refreshToken: 'expired-session-refresh',
        );
        authService.refreshResult = AuthResponse(
          accessToken: refreshedAccessToken,
          refreshToken: 'new-refresh',
        );

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isTrue);
        expect(controller.role, UserRole.superAdmin);
        expect(authService.refreshCallCount, 1);
        expect(
          authService.lastRefreshRequest?.refreshToken,
          'expired-session-refresh',
        );
        expect(tokenStorage.accessTokenResult, refreshedAccessToken);
        expect(tokenStorage.refreshTokenResult, 'new-refresh');
      });

      for (final tokenKind in const ['legacy', 'expired']) {
        test(
          'preserves both tokens and fails closed on refresh 503: $tokenKind token',
          () async {
            final accessToken = tokenKind == 'legacy'
                ? _createLegacyAccessToken(legacyAdmin: true)
                : _createAccessToken(
                    role: UserRole.superAdmin,
                    expiresAt: DateTime.now().subtract(
                      const Duration(hours: 1),
                    ),
                  );
            seedSession(
              accessToken: accessToken,
              refreshToken: 'preserved-refresh',
            );
            authService.refreshThrows = true;
            authService.refreshException = const ApiException(
              'Unavailable',
              503,
            );

            await controller.checkAuthStatus();

            expect(tokenStorage.accessTokenResult, accessToken);
            expect(tokenStorage.refreshTokenResult, 'preserved-refresh');
            expect(tokenStorage.clearedAll, isFalse);
            expect(controller.isAuthenticated, isFalse);
            expect(controller.role, isNull);
            expect(controller.isActive, isFalse);
            expect(controller.canModerateQuestions, isFalse);
            expect(controller.isSuperAdmin, isFalse);
            expect(authService.refreshCallCount, 1);
          },
        );
      }

      test('clears a legacy session when refresh fails', () async {
        seedSession(accessToken: _createLegacyAccessToken(legacyAdmin: true));
        authService.refreshThrows = true;
        authService.refreshException = const ApiException('Expired', 401);

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isFalse);
        expect(controller.role, isNull);
        expect(controller.isActive, isFalse);
        expect(controller.canModerateQuestions, isFalse);
        expect(controller.isSuperAdmin, isFalse);
        expect(tokenStorage.clearedAll, isTrue);
        expect(authService.refreshCallCount, 1);
      });

      test('restores an inactive token as authenticated but locked', () async {
        seedSession(role: UserRole.questionAdmin, isActive: false);

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isTrue);
        expect(controller.role, UserRole.questionAdmin);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(tokenStorage.isActiveStored, isFalse);
        expect(authService.refreshCallCount, 0);
      });

      test('sets isAuthenticated to false when no tokens exist', () async {
        tokenStorage.hasTokensResult = false;

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isFalse);
        expect(controller.isLoading, isFalse);
      });

      test('sets isAuthenticated to false when token check throws', () async {
        tokenStorage.hasTokensResult = true;
        tokenStorage.hasTokensThrows = true;

        await controller.checkAuthStatus();

        expect(controller.isAuthenticated, isFalse);
        expect(controller.isLoading, isFalse);
      });

      test('keeps empty categories when fetch fails', () async {
        tokenStorage.hasTokensResult = false;
        authService.categoriesThrows = true;

        await controller.checkAuthStatus();

        expect(controller.categories, isEmpty);
      });

      test('sets isLoading during the operation', () async {
        tokenStorage.hasTokensResult = false;
        authService.categoriesResult = [
          const Category(id: 1, name: 'General', language: 'en'),
        ];

        final future = controller.checkAuthStatus();
        expect(controller.isLoading, isTrue);
        await future;
        expect(controller.isLoading, isFalse);
      });
    });

    // ── refreshSession ───────────────────────

    group('refreshSession', () {
      test('rotates both tokens and updates role and active state', () async {
        seedSession(refreshToken: 'old-refresh');
        final rotatedAccessToken = _createAccessToken(
          role: UserRole.superAdmin,
        );
        authService.refreshResult = AuthResponse(
          accessToken: rotatedAccessToken,
          refreshToken: 'new-refresh',
        );

        final result = await controller.refreshSession();

        expect(result, isTrue);
        expect(controller.isAuthenticated, isTrue);
        expect(controller.role, UserRole.superAdmin);
        expect(controller.isActive, isTrue);
        expect(controller.isSuperAdmin, isTrue);
        expect(authService.refreshCallCount, 1);
        expect(authService.lastRefreshRequest?.refreshToken, 'old-refresh');
        expect(tokenStorage.accessTokenResult, rotatedAccessToken);
        expect(tokenStorage.accessTokenStored, rotatedAccessToken);
        expect(tokenStorage.refreshTokenResult, 'new-refresh');
        expect(tokenStorage.refreshTokenStored, 'new-refresh');
        expect(tokenStorage.roleStored, UserRole.superAdmin);
        expect(tokenStorage.isActiveStored, isTrue);
      });

      test('does not treat an inactive refreshed token as usable', () async {
        seedSession(refreshToken: 'old-refresh');
        authService.refreshResult = AuthResponse(
          accessToken: _createAccessToken(
            role: UserRole.questionAdmin,
            isActive: false,
          ),
          refreshToken: 'new-refresh',
        );

        final result = await controller.refreshSession();

        expect(result, isTrue);
        expect(controller.isAuthenticated, isTrue);
        expect(controller.role, UserRole.questionAdmin);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(tokenStorage.refreshTokenResult, 'new-refresh');
        expect(tokenStorage.isActiveStored, isFalse);
      });

      test(
        'clears authentication state when no refresh token exists',
        () async {
          await restoreSession(role: UserRole.superAdmin);
          tokenStorage.refreshTokenResult = null;

          final result = await controller.refreshSession();

          expect(result, isFalse);
          expect(controller.isAuthenticated, isFalse);
          expect(controller.role, isNull);
          expect(controller.isActive, isFalse);
          expect(tokenStorage.clearedAll, isTrue);
          expect(authService.refreshCallCount, 0);
        },
      );
    });

    group('refreshSessionWithStatus', () {
      test('returns maintenance and preserves tokens on 503', () async {
        seedSession(refreshToken: 'old-refresh');
        final accessToken = tokenStorage.accessTokenResult;
        authService.refreshThrows = true;
        authService.refreshException = const ApiException('Unavailable', 503);

        final result = await controller.refreshSessionWithStatus();

        expect(result, AuthRefreshResult.maintenance);
        expect(tokenStorage.accessTokenResult, accessToken);
        expect(tokenStorage.refreshTokenResult, 'old-refresh');
        expect(tokenStorage.clearedAll, isFalse);
      });

      test('returns retryable on a network failure', () async {
        seedSession(refreshToken: 'old-refresh');
        final accessToken = tokenStorage.accessTokenResult;
        authService.refreshThrows = true;
        authService.refreshException = const SocketException('Offline');

        final result = await controller.refreshSessionWithStatus();

        expect(result, AuthRefreshResult.retryable);
        expect(tokenStorage.accessTokenResult, accessToken);
        expect(tokenStorage.refreshTokenResult, 'old-refresh');
        expect(tokenStorage.clearedAll, isFalse);
      });

      test('returns invalidSession on 401', () async {
        await restoreSession(role: UserRole.superAdmin);
        authService.refreshThrows = true;
        authService.refreshException = const ApiException('Expired', 401);

        final result = await controller.refreshSessionWithStatus();

        expect(result, AuthRefreshResult.invalidSession);
        expect(tokenStorage.clearedAll, isTrue);
        expect(controller.isAuthenticated, isFalse);
        expect(controller.role, isNull);
      });

      test(
        'does not clear a newer token generation after a stale failure',
        () async {
          seedSession(refreshToken: 'stale-refresh');
          final refreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          authService.refreshStarted = refreshStarted;
          authService.refreshGate = refreshGate;
          authService.refreshThrows = true;
          authService.refreshException = const ApiException('Expired', 401);

          final pendingResult = controller.refreshSessionWithStatus();
          await refreshStarted.future;

          final newAccessToken = _createAccessToken(role: UserRole.superAdmin);
          await tokenStorage.setTokenPair(
            AuthResponse(
              accessToken: newAccessToken,
              refreshToken: 'new-refresh',
            ),
          );
          refreshGate.complete();
          final result = await pendingResult;

          expect(result, AuthRefreshResult.success);
          expect(tokenStorage.accessTokenResult, newAccessToken);
          expect(tokenStorage.refreshTokenResult, 'new-refresh');
          expect(tokenStorage.clearedAll, isFalse);
          expect(controller.isAuthenticated, isTrue);
          expect(controller.role, UserRole.superAdmin);
        },
      );
    });

    group('maintenance restoration', () {
      late FakeMaintenanceController maintenanceController;
      late AuthController maintenanceAuthController;
      var authControllerDisposed = false;

      setUp(() {
        maintenanceController = FakeMaintenanceController(
          MaintenanceStatus.active,
        );
        maintenanceAuthController = AuthController(
          authService: authService,
          tokenStorage: tokenStorage,
          maintenanceController: maintenanceController,
        );
        authControllerDisposed = false;
      });

      tearDown(() {
        if (!authControllerDisposed) maintenanceAuthController.dispose();
        maintenanceController.dispose();
      });

      String seedFailedRestoration() {
        final accessToken = _createAccessToken(
          role: UserRole.superAdmin,
          expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
        );
        seedSession(
          accessToken: accessToken,
          refreshToken: 'preserved-refresh',
        );
        authService.refreshThrows = true;
        authService.refreshException = const ApiException('Maintenance', 503);
        return accessToken;
      }

      test(
        'preserves tokens and fails closed on restoration-time 503',
        () async {
          final accessToken = seedFailedRestoration();

          await maintenanceAuthController.checkAuthStatus();

          expect(maintenanceController.hasObservers, isTrue);
          expect(tokenStorage.accessTokenResult, accessToken);
          expect(tokenStorage.refreshTokenResult, 'preserved-refresh');
          expect(tokenStorage.clearedAll, isFalse);
          expect(maintenanceAuthController.isAuthenticated, isFalse);
          expect(maintenanceAuthController.username, isNull);
          expect(maintenanceAuthController.role, isNull);
          expect(maintenanceAuthController.isActive, isFalse);
          expect(maintenanceAuthController.canModerateQuestions, isFalse);
          expect(maintenanceAuthController.isSuperAdmin, isFalse);
          expect(maintenanceAuthController.isLoading, isFalse);
          expect(authService.refreshCallCount, 1);
          expect(tokenStorage.hasTokensCallCount, 1);
        },
      );

      test('restores once when maintenance turns off', () async {
        seedFailedRestoration();
        await maintenanceAuthController.checkAuthStatus();
        final restoredAccessToken = _createAccessToken(
          role: UserRole.superAdmin,
        );
        authService.refreshThrows = false;
        authService.refreshResult = AuthResponse(
          accessToken: restoredAccessToken,
          refreshToken: 'restored-refresh',
        );

        maintenanceController.emit(MaintenanceStatus.off);
        await pumpEventQueue();

        expect(tokenStorage.hasTokensCallCount, 2);
        expect(authService.refreshCallCount, 2);
        expect(
          authService.lastRefreshRequest?.refreshToken,
          'preserved-refresh',
        );
        expect(maintenanceAuthController.isAuthenticated, isTrue);
        expect(maintenanceAuthController.role, UserRole.superAdmin);
        expect(maintenanceAuthController.isActive, isTrue);
        expect(maintenanceAuthController.canModerateQuestions, isTrue);
        expect(maintenanceAuthController.isSuperAdmin, isTrue);
        expect(tokenStorage.accessTokenResult, restoredAccessToken);
        expect(tokenStorage.refreshTokenResult, 'restored-refresh');
        expect(tokenStorage.roleStored, UserRole.superAdmin);
        expect(tokenStorage.clearedAll, isFalse);
        expect(maintenanceAuthController.isLoading, isFalse);

        maintenanceController.emit(MaintenanceStatus.off);
        maintenanceController.emit(MaintenanceStatus.off);
        await pumpEventQueue();

        expect(tokenStorage.hasTokensCallCount, 2);
        expect(authService.refreshCallCount, 2);
      });

      test(
        'defers one restoration when maintenance turns off while loading',
        () async {
          seedFailedRestoration();
          final refreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          final categoriesStarted = Completer<void>();
          final categoriesGate = Completer<void>();
          authService.refreshStarted = refreshStarted;
          authService.refreshGate = refreshGate;
          authService.categoriesStarted = categoriesStarted;
          authService.categoriesGate = categoriesGate;

          final initialCheck = maintenanceAuthController.checkAuthStatus();
          await refreshStarted.future;
          refreshGate.complete();
          await categoriesStarted.future;

          expect(maintenanceAuthController.isLoading, isTrue);
          expect(authService.refreshCallCount, 1);
          expect(tokenStorage.hasTokensCallCount, 1);

          final restoredAccessToken = _createAccessToken(
            role: UserRole.superAdmin,
          );
          authService.refreshStarted = null;
          authService.refreshGate = null;
          authService.categoriesStarted = null;
          authService.categoriesGate = null;
          authService.refreshThrows = false;
          authService.refreshResult = AuthResponse(
            accessToken: restoredAccessToken,
            refreshToken: 'restored-refresh',
          );

          maintenanceController.emit(MaintenanceStatus.off);
          await pumpEventQueue();

          expect(maintenanceAuthController.isLoading, isTrue);
          expect(authService.refreshCallCount, 1);
          expect(tokenStorage.hasTokensCallCount, 1);

          categoriesGate.complete();
          await initialCheck;
          await pumpEventQueue();

          expect(tokenStorage.hasTokensCallCount, 2);
          expect(authService.refreshCallCount, 2);
          expect(
            authService.lastRefreshRequest?.refreshToken,
            'preserved-refresh',
          );
          expect(maintenanceAuthController.isAuthenticated, isTrue);
          expect(maintenanceAuthController.role, UserRole.superAdmin);
          expect(maintenanceAuthController.isActive, isTrue);
          expect(maintenanceAuthController.canModerateQuestions, isTrue);
          expect(maintenanceAuthController.isSuperAdmin, isTrue);
          expect(tokenStorage.accessTokenResult, restoredAccessToken);
          expect(tokenStorage.refreshTokenResult, 'restored-refresh');
          expect(tokenStorage.roleStored, UserRole.superAdmin);
          expect(tokenStorage.clearedAll, isFalse);
          expect(maintenanceAuthController.isLoading, isFalse);

          maintenanceController.emit(MaintenanceStatus.off);
          maintenanceController.emit(MaintenanceStatus.off);
          await pumpEventQueue();

          expect(tokenStorage.hasTokensCallCount, 2);
          expect(authService.refreshCallCount, 2);
        },
      );

      test('does not restore while maintenance is active', () async {
        final accessToken = seedFailedRestoration();
        await maintenanceAuthController.checkAuthStatus();

        maintenanceController.emit(MaintenanceStatus.active);
        await pumpEventQueue();

        expect(tokenStorage.hasTokensCallCount, 1);
        expect(authService.refreshCallCount, 1);
        expect(tokenStorage.accessTokenResult, accessToken);
        expect(tokenStorage.refreshTokenResult, 'preserved-refresh');
        expect(maintenanceAuthController.isAuthenticated, isFalse);
        expect(maintenanceAuthController.role, isNull);
      });

      test('disposal removes the maintenance listener', () async {
        final accessToken = seedFailedRestoration();
        await maintenanceAuthController.checkAuthStatus();
        expect(maintenanceController.hasObservers, isTrue);

        maintenanceAuthController.dispose();
        authControllerDisposed = true;
        expect(maintenanceController.hasObservers, isFalse);

        authService.refreshThrows = false;
        authService.refreshResult = AuthResponse(
          accessToken: _createAccessToken(role: UserRole.superAdmin),
          refreshToken: 'unused-refresh',
        );
        maintenanceController.emit(MaintenanceStatus.off);
        await pumpEventQueue();

        expect(tokenStorage.hasTokensCallCount, 1);
        expect(authService.refreshCallCount, 1);
        expect(tokenStorage.accessTokenResult, accessToken);
        expect(tokenStorage.refreshTokenResult, 'preserved-refresh');
      });
    });

    // ── reloadCategories ─────────────────────

    group('reloadCategories', () {
      test('updates and persists the category mapping', () async {
        authService.categoriesResult = [
          const Category(id: 1, name: 'Allgemein', language: 'de'),
          const Category(id: 2, name: 'Umwelt', language: 'de'),
        ];

        await controller.reloadCategories('de');

        expect(controller.categories, {1: 'Allgemein', 2: 'Umwelt'});
        expect(tokenStorage.categoriesStored, {1: 'Allgemein', 2: 'Umwelt'});
      });

      test('notifies listeners on success', () async {
        int notifications = 0;
        controller.addListener(() => notifications++);

        await controller.reloadCategories('en');

        expect(notifications, 1);
      });

      test('keeps the previous mapping when the fetch fails', () async {
        authService.categoriesResult = [
          const Category(id: 1, name: 'General', language: 'en'),
        ];
        await controller.reloadCategories('en');
        final previous = controller.categories;

        authService.categoriesThrows = true;
        await controller.reloadCategories('de');

        expect(controller.categories, previous);
      });
    });

    // ── login ────────────────────────────────

    group('login', () {
      test('returns true on successful login', () async {
        final accessToken = _createAccessToken(username: 'alice');
        authService.loginResult = AuthResponse(
          accessToken: accessToken,
          refreshToken: 'refresh-token',
        );
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.user,
          birthYear: 1990,
          gender: 'f',
          nationality: 'US',
          isActive: true,
        );
        authService.categoriesResult = [
          const Category(id: 1, name: 'General', language: 'en'),
        ];

        final result = await controller.login(
          username: 'alice',
          password: 'secret',
        );

        expect(result, isTrue);
        expect(controller.isAuthenticated, isTrue);
        expect(controller.username, 'alice');
        expect(controller.email, 'alice@example.com');
        expect(controller.birthYear, 1990);
        expect(controller.gender, 'f');
        expect(controller.nationality, 'US');
        expect(controller.role, UserRole.user);
        expect(controller.isActive, isTrue);
        expect(controller.canModerateQuestions, isFalse);
        expect(controller.isSuperAdmin, isFalse);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
        expect(authService.refreshCallCount, 0);
        expect(authService.currentUserAccessTokens, [accessToken]);
      });

      test('returns false on ApiException', () async {
        authService.loginThrows = true;
        authService.loginException = const ApiException(
          'Invalid credentials',
          401,
        );

        final result = await controller.login(
          username: 'alice',
          password: 'wrong',
        );

        expect(result, isFalse);
        expect(controller.isAuthenticated, isFalse);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNotNull);
      });

      test('returns false on unexpected exception', () async {
        authService.loginThrows = true;
        authService.loginException = Exception('Network error');

        final result = await controller.login(
          username: 'alice',
          password: 'secret',
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'loginFailed');
      });

      test('sets connectionFailed code on SocketException', () async {
        authService.loginThrows = true;
        authService.loginException = const SocketException(
          'Failed to connect to 10.0.2.2',
        );

        final result = await controller.login(
          username: 'alice',
          password: 'secret',
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'connectionFailed');
        expect(controller.error?.detail, isNull);
      });

      test(
        'stores tokens, username, role, and active state on login',
        () async {
          final accessToken = _createAccessToken(
            username: 'bob',
            role: UserRole.questionAdmin,
          );
          authService.loginResult = AuthResponse(
            accessToken: accessToken,
            refreshToken: 'refresh-token',
          );
          authService.currentUserResult = const User(
            id: 'b2c3d4e5-f6a7-8901-bcde-f12345678901',
            username: 'bob',
            email: 'bob@example.com',
            role: UserRole.questionAdmin,
            isActive: true,
          );
          authService.categoriesResult = [];

          await controller.login(username: 'bob', password: 'secret');

          expect(tokenStorage.accessTokenStored, accessToken);
          expect(tokenStorage.refreshTokenStored, 'refresh-token');
          expect(tokenStorage.usernameStored, 'bob');
          expect(tokenStorage.roleStored, UserRole.questionAdmin);
          expect(tokenStorage.isActiveStored, isTrue);
        },
      );

      test('handles missing profile data gracefully', () async {
        authService.loginResult = AuthResponse(
          accessToken: _createAccessToken(username: 'minimal'),
          refreshToken: 'refresh-token',
        );
        authService.currentUserResult = const User(
          id: 'c3d4e5f6-a7b8-9012-cdef-123456789012',
          username: 'minimal',
          email: '',
          role: UserRole.user,
        );
        authService.currentUserThrows = true;
        authService.currentUserException = Exception('Profile unavailable');

        final result = await controller.login(
          username: 'minimal',
          password: 'secret',
        );

        expect(result, isTrue);
        expect(controller.isAuthenticated, isTrue);
        expect(controller.username, 'minimal');
        expect(controller.email, isNull);
        expect(controller.birthYear, isNull);
      });

      test('refreshes when the /me role differs from the token role', () async {
        final originalAccessToken = _createAccessToken(
          username: 'alice',
          role: UserRole.user,
        );
        final rotatedAccessToken = _createAccessToken(
          username: 'alice',
          role: UserRole.questionAdmin,
        );
        authService.loginResult = AuthResponse(
          accessToken: originalAccessToken,
          refreshToken: 'old-refresh',
        );
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.questionAdmin,
        );
        authService.refreshResult = AuthResponse(
          accessToken: rotatedAccessToken,
          refreshToken: 'new-refresh',
        );

        final result = await controller.login(
          username: 'alice',
          password: 'secret',
        );

        expect(result, isTrue);
        expect(authService.refreshCallCount, 1);
        expect(authService.lastRefreshRequest?.refreshToken, 'old-refresh');
        expect(authService.currentUserAccessTokens, [originalAccessToken]);
        expect(controller.role, UserRole.questionAdmin);
        expect(controller.canModerateQuestions, isTrue);
        expect(controller.isSuperAdmin, isFalse);
        expect(tokenStorage.accessTokenResult, rotatedAccessToken);
        expect(tokenStorage.refreshTokenResult, 'new-refresh');
        expect(tokenStorage.roleStored, UserRole.questionAdmin);
      });

      test('logs in an inactive token without fetching /me', () async {
        authService.loginResult = AuthResponse(
          accessToken: _createAccessToken(isActive: false),
          refreshToken: 'refresh-token',
        );

        final result = await controller.login(
          username: 'alice',
          password: 'secret',
        );

        expect(result, isTrue);
        expect(controller.isAuthenticated, isTrue);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(authService.currentUserAccessTokens, isEmpty);
      });

      test('sets isLoading during login', () async {
        authService.loginResult = AuthResponse(
          accessToken: _createAccessToken(username: 'alice'),
          refreshToken: 'refresh-token',
        );
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.user,
        );
        authService.categoriesResult = [
          const Category(id: 1, name: 'General', language: 'en'),
        ];

        final future = controller.login(username: 'alice', password: 'secret');
        expect(controller.isLoading, isTrue);
        await future;
        expect(controller.isLoading, isFalse);
      });
    });

    // ── register ─────────────────────────────

    group('register', () {
      test('returns true on successful registration', () async {
        authService.registerResult = const User(
          id: 'd4e5f6a7-b8c9-0123-defa-123456789012',
          username: 'newuser',
          email: 'new@example.com',
          role: UserRole.user,
        );

        final result = await controller.register(
          username: 'newuser',
          email: 'new@example.com',
          password: 'secret123',
        );

        expect(result, isTrue);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
      });

      test('rejects a registration response with a non-user role', () async {
        authService.registerResult = const User(
          id: 'd4e5f6a7-b8c9-0123-defa-123456789012',
          username: 'newuser',
          email: 'new@example.com',
          role: UserRole.questionAdmin,
        );

        final result = await controller.register(
          username: 'newuser',
          email: 'new@example.com',
          password: 'secret123',
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'registrationFailed');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException', () async {
        authService.registerThrows = true;
        authService.registerException = const ApiException(
          'Username already taken',
          409,
        );

        final result = await controller.register(
          username: 'existing',
          email: 'existing@example.com',
          password: 'secret123',
        );

        expect(result, isFalse);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNotNull);
      });

      test('returns false on unexpected exception', () async {
        authService.registerThrows = true;
        authService.registerException = Exception('Network error');

        final result = await controller.register(
          username: 'newuser',
          email: 'new@example.com',
          password: 'secret123',
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'registrationFailed');
      });

      test('sets connectionFailed code on SocketException', () async {
        authService.registerThrows = true;
        authService.registerException = const SocketException(
          'Failed to connect to 10.0.2.2',
        );

        final result = await controller.register(
          username: 'newuser',
          email: 'new@example.com',
          password: 'secret123',
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'connectionFailed');
        expect(controller.error?.detail, isNull);
      });

      test('passes optional fields to RegisterRequest', () async {
        authService.registerResult = const User(
          id: 'd4e5f6a7-b8c9-0123-defa-123456789012',
          username: 'fulluser',
          email: 'full@example.com',
          role: UserRole.user,
        );

        await controller.register(
          username: 'fulluser',
          email: 'full@example.com',
          password: 'secret123',
          birthYear: 1995,
          gender: 'm',
          nationality: 'DE',
        );

        final request = authService.lastRegisterRequest!;
        expect(request.birthYear, 1995);
        expect(request.gender, 'm');
        expect(request.nationality, 'DE');
      });

      test('sets isLoading during registration', () async {
        authService.registerResult = const User(
          id: 'd4e5f6a7-b8c9-0123-defa-123456789012',
          username: 'newuser',
          email: 'new@example.com',
          role: UserRole.user,
        );

        final future = controller.register(
          username: 'newuser',
          email: 'new@example.com',
          password: 'secret123',
        );
        expect(controller.isLoading, isTrue);
        await future;
        expect(controller.isLoading, isFalse);
      });
    });

    // ── logout ───────────────────────────────

    group('logout', () {
      test('clears all tokens and resets role and profile state', () async {
        await restoreSession(role: UserRole.superAdmin);
        tokenStorage.emailResult = 'alice@example.com';

        await controller.logout();

        expect(controller.isAuthenticated, isFalse);
        expect(controller.username, isNull);
        expect(controller.email, isNull);
        expect(controller.birthYear, isNull);
        expect(controller.gender, isNull);
        expect(controller.nationality, isNull);
        expect(controller.role, isNull);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isFalse);
        expect(controller.categories, isEmpty);
        expect(controller.isLoading, isFalse);
        expect(tokenStorage.clearedAll, isTrue);
        expect(tokenStorage.accessTokenResult, isNull);
        expect(tokenStorage.refreshTokenResult, isNull);
      });

      test('continues logout when API call throws', () async {
        seedSession();
        authService.logoutThrows = true;

        await controller.logout();

        expect(controller.isAuthenticated, isFalse);
        expect(tokenStorage.clearedAll, isTrue);
      });

      test('sets showLoginPage when requested', () async {
        tokenStorage.accessTokenResult = null;
        tokenStorage.refreshTokenResult = null;

        await controller.logout(showLoginPage: true);

        expect(controller.showLoginPage, isTrue);
      });

      test('sets isLoading during logout', () async {
        tokenStorage.accessTokenResult = null;
        tokenStorage.refreshTokenResult = null;

        final future = controller.logout();
        expect(controller.isLoading, isTrue);
        await future;
        expect(controller.isLoading, isFalse);
      });
    });

    // ── forgotPassword ───────────────────────

    group('forgotPassword', () {
      test('returns true on successful request', () async {
        authService.forgotPasswordResult = const ForgotPasswordResponse(
          message: 'If the email exists, a reset link has been sent.',
        );

        final result = await controller.forgotPassword('test@example.com');

        expect(result, isTrue);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
      });

      test('returns false on ApiException with requestFailed code', () async {
        authService.forgotPasswordThrows = true;
        authService.forgotPasswordException = const ApiException(
          'Request failed with status 500',
          500,
          'requestFailed',
        );

        final result = await controller.forgotPassword('test@example.com');

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'forgotPasswordFailed');
        expect(controller.error!.detail, 'Request failed with status 500');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException with server message', () async {
        authService.forgotPasswordThrows = true;
        authService.forgotPasswordException = const ApiException(
          'Invalid email format',
          400,
        );

        final result = await controller.forgotPassword('invalid-email');

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'forgotPasswordFailed');
        expect(controller.error!.detail, 'Invalid email format');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on unexpected exception', () async {
        authService.forgotPasswordThrows = true;
        authService.forgotPasswordException = Exception('Network error');

        final result = await controller.forgotPassword('test@example.com');

        expect(result, isFalse);
        expect(controller.error?.code, 'forgotPasswordFailed');
      });
    });

    // ── resetPassword ────────────────────────

    group('resetPassword', () {
      test('returns true on successful reset', () async {
        final result = await controller.resetPassword(
          'valid-token',
          'newpassword123',
        );

        expect(result, isTrue);
        expect(controller.isAuthenticated, isFalse);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
        expect(tokenStorage.clearedAll, isTrue);
      });

      test('returns false on ApiException with requestFailed code', () async {
        authService.resetPasswordThrows = true;
        authService.resetPasswordException = const ApiException(
          'Request failed with status 500',
          500,
          'requestFailed',
        );

        final result = await controller.resetPassword('token', 'newpassword');

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'passwordResetTokenInvalid');
        expect(controller.error!.detail, 'Request failed with status 500');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException with server message', () async {
        authService.resetPasswordThrows = true;
        authService.resetPasswordException = const ApiException(
          'Invalid or expired token',
          400,
        );

        final result = await controller.resetPassword(
          'invalid-token',
          'newpassword',
        );

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'passwordResetTokenInvalid');
        expect(controller.error!.detail, 'Invalid or expired token');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on unexpected exception', () async {
        authService.resetPasswordThrows = true;
        authService.resetPasswordException = Exception('Network error');

        final result = await controller.resetPassword('token', 'newpassword');

        expect(result, isFalse);
        expect(controller.error?.code, 'passwordResetTokenInvalid');
      });
    });

    // ── deleteAccount ────────────────────────

    group('deleteAccount', () {
      test('returns true on successful deletion', () async {
        tokenStorage.accessTokenResult = _createAccessToken();

        final result = await controller.deleteAccount();

        expect(result, isTrue);
        expect(controller.isAuthenticated, isFalse);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
        expect(tokenStorage.clearedAll, isTrue);
      });

      test('returns false when not authenticated', () async {
        tokenStorage.accessTokenResult = null;

        final result = await controller.deleteAccount();

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'deleteAccountFailed');
        expect(controller.error!.detail, 'Not authenticated');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException with requestFailed code', () async {
        authService.deleteAccountThrows = true;
        authService.deleteAccountException = const ApiException(
          'Request failed with status 500',
          500,
          'requestFailed',
        );
        tokenStorage.accessTokenResult = _createAccessToken();

        final result = await controller.deleteAccount();

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'deleteAccountFailed');
        expect(controller.error!.detail, 'Request failed with status 500');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException with server message', () async {
        authService.deleteAccountThrows = true;
        authService.deleteAccountException = const ApiException(
          'Cannot delete admin account',
          400,
        );
        tokenStorage.accessTokenResult = _createAccessToken();

        final result = await controller.deleteAccount();

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.error!.code, 'deleteAccountFailed');
        expect(controller.error!.detail, 'Cannot delete admin account');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on unexpected exception', () async {
        authService.deleteAccountThrows = true;
        authService.deleteAccountException = Exception('Network error');
        tokenStorage.accessTokenResult = _createAccessToken();

        final result = await controller.deleteAccount();

        expect(result, isFalse);
        expect(controller.error?.code, 'deleteAccountFailed');
      });
    });

    // ── updateUser ───────────────────────────

    group('updateUser', () {
      test('returns true on successful update', () async {
        await restoreSession();
        authService.updateCurrentUserResult = const User(
          id: 'e5f6a7b8-c9d0-1234-ef56-a7b8c9d0e1f2',
          username: 'alice',
          email: 'updated@example.com',
          role: UserRole.user,
          gender: 'f',
        );

        final result = await controller.updateUser(
          const UpdateUserRequest(email: 'updated@example.com', gender: 'f'),
        );

        expect(result, isTrue);
        expect(controller.email, 'updated@example.com');
        expect(controller.gender, 'f');
        expect(controller.role, UserRole.user);
        expect(controller.isLoading, isFalse);
        expect(controller.error, isNull);
        expect(authService.refreshCallCount, 0);
      });

      test('returns false when not authenticated', () async {
        tokenStorage.accessTokenResult = null;

        final result = await controller.updateUser(
          const UpdateUserRequest(email: 'new@example.com'),
        );

        expect(result, isFalse);
        expect(controller.error?.code, 'profileUpdateFailed');
        expect(controller.isLoading, isFalse);
      });

      test('returns false on ApiException', () async {
        await restoreSession();
        authService.updateCurrentUserThrows = true;
        authService.updateCurrentUserException = const ApiException(
          'Invalid email',
          400,
        );

        final result = await controller.updateUser(
          const UpdateUserRequest(email: 'bad-email'),
        );

        expect(result, isFalse);
        expect(controller.error, isNotNull);
        expect(controller.isLoading, isFalse);
      });

      test('persists profile fields without changing the token role', () async {
        await restoreSession(role: UserRole.questionAdmin);
        authService.updateCurrentUserResult = const User(
          id: 'f6a7b8c9-d0e1-2345-6a7b-8c9d0e1f2a3b',
          username: 'alice',
          email: 'persisted@example.com',
          role: UserRole.questionAdmin,
          gender: 'm',
        );

        await controller.updateUser(
          const UpdateUserRequest(email: 'persisted@example.com', gender: 'm'),
        );

        expect(tokenStorage.emailStored, 'persisted@example.com');
        expect(tokenStorage.genderStored, 'm');
        expect(controller.role, UserRole.questionAdmin);
        expect(tokenStorage.roleStored, UserRole.questionAdmin);
        expect(tokenStorage.isActiveStored, isTrue);
        expect(authService.refreshCallCount, 0);
      });

      test(
        'does not retry the mutation when refresh returns an inactive token',
        () async {
          await restoreSession();
          final originalAccessToken = tokenStorage.accessTokenResult;
          authService.updateCurrentUserThrows = true;
          authService.updateCurrentUserException = const ApiException(
            'Expired',
            401,
          );
          authService.refreshResult = AuthResponse(
            accessToken: _createAccessToken(
              role: UserRole.questionAdmin,
              isActive: false,
            ),
            refreshToken: 'inactive-refresh',
          );

          final result = await controller.updateUser(
            const UpdateUserRequest(email: 'updated@example.com'),
          );

          expect(result, isFalse);
          expect(authService.updateCurrentUserAccessTokens, [
            originalAccessToken,
          ]);
          expect(authService.refreshCallCount, 1);
          expect(controller.isAccountLocked, isTrue);
          expect(controller.isActive, isFalse);
          expect(controller.isLoading, isFalse);
        },
      );
    });

    // ── loadUserDetails ──────────────────────

    group('loadUserDetails', () {
      test('returns true and updates fields on success', () async {
        await restoreSession();
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.user,
          birthYear: 1990,
          gender: 'f',
          nationality: 'US',
        );

        final result = await controller.loadUserDetails();

        expect(result, isTrue);
        expect(controller.username, 'alice');
        expect(controller.email, 'alice@example.com');
        expect(controller.birthYear, 1990);
        expect(controller.gender, 'f');
        expect(controller.nationality, 'US');
        expect(controller.role, UserRole.user);
        expect(authService.refreshCallCount, 0);
      });

      test('returns false when no access token', () async {
        tokenStorage.accessTokenResult = null;

        final result = await controller.loadUserDetails();

        expect(result, isFalse);
      });

      test('returns false when API call fails', () async {
        await restoreSession();
        authService.currentUserThrows = true;
        authService.currentUserException = const ApiException('Not found', 404);

        final result = await controller.loadUserDetails();

        expect(result, isFalse);
      });

      test(
        'does not retry /me when refresh returns an inactive token',
        () async {
          await restoreSession();
          final originalAccessToken = tokenStorage.accessTokenResult;
          authService.currentUserThrows = true;
          authService.currentUserException = const ApiException('Expired', 401);
          authService.refreshResult = AuthResponse(
            accessToken: _createAccessToken(
              role: UserRole.questionAdmin,
              isActive: false,
            ),
            refreshToken: 'inactive-refresh',
          );

          final result = await controller.loadUserDetails();

          expect(result, isFalse);
          expect(authService.currentUserAccessTokens, [originalAccessToken]);
          expect(authService.refreshCallCount, 1);
          expect(controller.isAccountLocked, isTrue);
          expect(controller.isActive, isFalse);
          expect(tokenStorage.refreshTokenResult, 'inactive-refresh');
        },
      );

      test('does not retry /me when refresh fails for maintenance', () async {
        await restoreSession();
        final originalAccessToken = tokenStorage.accessTokenResult;
        authService.currentUserThrows = true;
        authService.currentUserException = const ApiException('Expired', 401);
        authService.refreshThrows = true;
        authService.refreshException = const ApiException('Unavailable', 503);

        final result = await controller.loadUserDetails();

        expect(result, isFalse);
        expect(authService.currentUserAccessTokens, [originalAccessToken]);
        expect(authService.refreshCallCount, 1);
        expect(tokenStorage.accessTokenResult, originalAccessToken);
        expect(tokenStorage.refreshTokenResult, 'refresh-token');
        expect(tokenStorage.clearedAll, isFalse);
      });

      test('refreshes the token when /me reports a newer role', () async {
        await restoreSession(role: UserRole.user);
        final originalAccessToken = tokenStorage.accessTokenResult;
        final rotatedAccessToken = _createAccessToken(
          role: UserRole.questionAdmin,
        );
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.questionAdmin,
        );
        authService.refreshResult = AuthResponse(
          accessToken: rotatedAccessToken,
          refreshToken: 'new-refresh',
        );

        final result = await controller.loadUserDetails();

        expect(result, isTrue);
        expect(authService.currentUserAccessTokens, [originalAccessToken]);
        expect(authService.refreshCallCount, 1);
        expect(controller.role, UserRole.questionAdmin);
        expect(controller.canModerateQuestions, isTrue);
        expect(tokenStorage.accessTokenResult, rotatedAccessToken);
        expect(tokenStorage.refreshTokenResult, 'new-refresh');
      });

      test('marks the account locked when /me reports inactive', () async {
        await restoreSession();
        authService.currentUserResult = const User(
          id: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
          username: 'alice',
          email: 'alice@example.com',
          role: UserRole.user,
          isActive: false,
        );

        final result = await controller.loadUserDetails();

        expect(result, isTrue);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(controller.role, isNull);
        expect(authService.refreshCallCount, 0);
      });
    });

    group('AuthSessionEvents', () {
      test('changed synchronizes role and active state from storage', () async {
        await restoreSession();
        tokenStorage.accessTokenResult = _createAccessToken(
          username: 'updated-alice',
          role: UserRole.superAdmin,
          isActive: false,
        );

        AuthSessionEvents.emit(AuthSessionEventType.changed);
        await pumpEventQueue();

        expect(controller.isAuthenticated, isTrue);
        expect(controller.username, 'updated-alice');
        expect(controller.role, UserRole.superAdmin);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(tokenStorage.roleStored, UserRole.superAdmin);
        expect(tokenStorage.isActiveStored, isFalse);
      });

      test('locked marks the account locked and removes its role', () async {
        await restoreSession(role: UserRole.questionAdmin);

        AuthSessionEvents.emit(AuthSessionEventType.locked);
        await pumpEventQueue();

        expect(controller.isAuthenticated, isTrue);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isTrue);
        expect(controller.role, isNull);
        expect(controller.canModerateQuestions, isFalse);
        expect(controller.isSuperAdmin, isFalse);
        expect(tokenStorage.clearedAll, isFalse);
      });

      test('cleared resets authentication and shows the login page', () async {
        await restoreSession(role: UserRole.superAdmin);

        AuthSessionEvents.emit(AuthSessionEventType.cleared);
        await pumpEventQueue();

        expect(controller.isAuthenticated, isFalse);
        expect(controller.showLoginPage, isTrue);
        expect(controller.username, isNull);
        expect(controller.role, isNull);
        expect(controller.isActive, isFalse);
        expect(controller.isAccountLocked, isFalse);
      });
    });

    // ── clearError ───────────────────────────

    test('clearError resets the error to null', () {
      controller.clearError();
      expect(controller.error, isNull);
    });
  });
}

// ── Fake implementations ──────────────────────────────────────────────────────

class FakeMaintenanceController extends MaintenanceController {
  FakeMaintenanceController([this._status = MaintenanceStatus.unknown]);

  MaintenanceStatus _status;

  @override
  MaintenanceStatus get status => _status;

  bool get hasObservers => hasListeners;

  void emit(MaintenanceStatus value) {
    _status = value;
    notifyListeners();
  }
}

class FakeAuthService extends AuthService {
  AuthResponse? loginResult;
  Exception? loginException;
  bool loginThrows = false;

  AuthResponse? refreshResult;
  Exception? refreshException;
  bool refreshThrows = false;
  int refreshCallCount = 0;
  RefreshRequest? lastRefreshRequest;
  Completer<void>? refreshStarted;
  Completer<void>? refreshGate;

  User? registerResult;
  Exception? registerException;
  bool registerThrows = false;
  RegisterRequest? lastRegisterRequest;

  User? currentUserResult;
  Exception? currentUserException;
  bool currentUserThrows = false;
  final List<String> currentUserAccessTokens = [];

  User? updateCurrentUserResult;
  Exception? updateCurrentUserException;
  bool updateCurrentUserThrows = false;
  final List<String> updateCurrentUserAccessTokens = [];

  List<Category> categoriesResult = [];
  bool categoriesThrows = false;
  Completer<void>? categoriesStarted;
  Completer<void>? categoriesGate;
  List<Country> countriesResult = [];
  List<Region> regionsResult = [];

  ForgotPasswordResponse? forgotPasswordResult;
  Exception? forgotPasswordException;
  bool forgotPasswordThrows = false;

  Exception? resetPasswordException;
  bool resetPasswordThrows = false;

  Exception? deleteAccountException;
  bool deleteAccountThrows = false;

  bool logoutThrows = false;

  @override
  Future<User> register(RegisterRequest request) async {
    lastRegisterRequest = request;
    if (registerThrows) throw registerException!;
    return registerResult ??
        const User(
          id: '00000000-0000-0000-0000-000000000000',
          username: '',
          email: '',
          role: UserRole.user,
        );
  }

  @override
  Future<AuthResponse> login(LoginRequest request) async {
    if (loginThrows) throw loginException!;
    return loginResult ??
        AuthResponse(
          accessToken: _createAccessToken(),
          refreshToken: 'refresh-token',
        );
  }

  @override
  Future<void> logout(LogoutRequest request, String accessToken) async {
    if (logoutThrows) throw Exception('Logout failed');
  }

  @override
  Future<AuthResponse> refresh(RefreshRequest request) async {
    refreshCallCount++;
    lastRefreshRequest = request;
    refreshStarted?.complete();
    final gate = refreshGate;
    if (gate != null) await gate.future;
    if (refreshThrows) throw refreshException!;
    return refreshResult ??
        AuthResponse(
          accessToken: _createAccessToken(),
          refreshToken: 'rotated-refresh-token',
        );
  }

  @override
  Future<User> getCurrentUser(String accessToken) async {
    currentUserAccessTokens.add(accessToken);
    if (currentUserThrows) throw currentUserException!;
    return currentUserResult ??
        const User(
          id: '00000000-0000-0000-0000-000000000000',
          username: '',
          email: '',
          role: UserRole.user,
        );
  }

  @override
  Future<User> updateCurrentUser(
    String accessToken,
    UpdateUserRequest request,
  ) async {
    updateCurrentUserAccessTokens.add(accessToken);
    if (updateCurrentUserThrows) throw updateCurrentUserException!;
    return updateCurrentUserResult ??
        const User(
          id: '00000000-0000-0000-0000-000000000000',
          username: '',
          email: '',
          role: UserRole.user,
        );
  }

  @override
  Future<ForgotPasswordResponse> forgotPassword(
    ForgotPasswordRequest request,
  ) async {
    if (forgotPasswordThrows) throw forgotPasswordException!;
    return forgotPasswordResult ??
        const ForgotPasswordResponse(
          message: 'If the email exists, a reset link has been sent.',
        );
  }

  @override
  Future<void> resetPassword(String token, String password) async {
    if (resetPasswordThrows) throw resetPasswordException!;
  }

  @override
  Future<void> deleteAccount(String accessToken) async {
    if (deleteAccountThrows) throw deleteAccountException!;
  }

  @override
  Future<List<Category>> getCategories(
    String languageCode, {
    String? accessToken,
  }) async {
    categoriesStarted?.complete();
    final gate = categoriesGate;
    if (gate != null) await gate.future;
    if (categoriesThrows) throw Exception('Categories failed');
    return categoriesResult;
  }

  @override
  Future<List<Country>> getCountries() async {
    return countriesResult;
  }

  @override
  Future<List<Region>> getRegions() async {
    return regionsResult;
  }
}

class FakeTokenStorage extends TokenStorage {
  String? accessTokenResult;
  String? refreshTokenResult;
  String? usernameResult;
  String? emailResult;
  int? birthYearResult;
  String? genderResult;
  String? nationalityResult;
  String? regionResult;
  UserRole? roleResult;
  bool? isActiveResult;
  Map<int, String> categoriesResult = {};
  bool? hasTokensResult;
  bool hasTokensThrows = false;
  int hasTokensCallCount = 0;

  String? accessTokenStored;
  String? refreshTokenStored;
  String? usernameStored;
  String? emailStored;
  int? birthYearStored;
  String? genderStored;
  String? nationalityStored;
  String? regionStored;
  UserRole? roleStored;
  bool? isActiveStored;
  Map<int, String>? categoriesStored;
  bool clearedAll = false;

  @override
  Future<String?> getAccessToken() async => accessTokenResult;

  @override
  Future<String?> getRefreshToken() async => refreshTokenResult;

  @override
  Future<String?> getUsername() async => usernameResult;

  @override
  Future<String?> getEmail() async => emailResult;

  @override
  Future<int?> getBirthYear() async => birthYearResult;

  @override
  Future<String?> getGender() async => genderResult;

  @override
  Future<String?> getNationality() async => nationalityResult;

  @override
  Future<String?> getRegion() async => regionResult;

  @override
  Future<UserRole?> getRole() async => roleResult;

  @override
  Future<bool?> getIsActive() async => isActiveResult;

  @override
  Future<Map<int, String>> getCategories() async => categoriesResult;

  @override
  Future<bool> hasTokens() async {
    hasTokensCallCount++;
    if (hasTokensThrows) throw Exception('Token check failed');
    return hasTokensResult ??
        (accessTokenResult != null && refreshTokenResult != null);
  }

  @override
  Future<void> setAccessToken(String token) async {
    accessTokenResult = token;
    accessTokenStored = token;
  }

  @override
  Future<void> setRefreshToken(String token) async {
    refreshTokenResult = token;
    refreshTokenStored = token;
  }

  @override
  Future<void> setTokenPair(AuthResponse response) async {
    await setAccessToken(response.accessToken);
    await setRefreshToken(response.refreshToken);
  }

  @override
  Future<void> setUsername(String username) async {
    usernameResult = username;
    usernameStored = username;
  }

  @override
  Future<void> setEmail(String email) async {
    emailResult = email;
    emailStored = email;
  }

  @override
  Future<void> setBirthYear(int birthYear) async {
    birthYearResult = birthYear;
    birthYearStored = birthYear;
  }

  @override
  Future<void> setGender(String gender) async {
    genderResult = gender;
    genderStored = gender;
  }

  @override
  Future<void> setNationality(String nationality) async {
    nationalityResult = nationality;
    nationalityStored = nationality;
  }

  @override
  Future<void> setRegion(String region) async {
    regionResult = region;
    regionStored = region;
  }

  @override
  Future<void> setRole(UserRole role) async {
    roleResult = role;
    roleStored = role;
  }

  @override
  Future<void> setIsActive(bool isActive) async {
    isActiveResult = isActive;
    isActiveStored = isActive;
  }

  @override
  Future<void> setAccessTokenClaims(AccessTokenClaims claims) async {
    await setRole(claims.role);
    await setIsActive(claims.isActive);
  }

  @override
  Future<void> setCategories(Map<int, String> categories) async {
    categoriesResult = Map<int, String>.from(categories);
    categoriesStored = Map<int, String>.from(categories);
  }

  @override
  Future<void> clearAll() async {
    clearedAll = true;
    accessTokenResult = null;
    refreshTokenResult = null;
    usernameResult = null;
    emailResult = null;
    birthYearResult = null;
    genderResult = null;
    nationalityResult = null;
    regionResult = null;
    roleResult = null;
    isActiveResult = null;
    categoriesResult = {};
    hasTokensResult = false;
    accessTokenStored = null;
    refreshTokenStored = null;
    usernameStored = null;
    emailStored = null;
    birthYearStored = null;
    genderStored = null;
    nationalityStored = null;
    regionStored = null;
    roleStored = null;
    isActiveStored = null;
    categoriesStored = null;
  }
}
