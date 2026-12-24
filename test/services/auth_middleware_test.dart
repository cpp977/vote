import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/maintenance_controller.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/category_models.dart';
import 'package:vote/services/auth_middleware.dart';
import 'package:vote/services/auth_service.dart';
import 'package:vote/services/auth_session_events.dart';
import 'package:vote/services/token_storage.dart';

int _futureExpiration() =>
    DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _accessTokenPayload({
  UserRole role = UserRole.user,
  bool isActive = true,
}) => <String, dynamic>{
  'sub': 'user-id',
  'username': 'test-user',
  'role': role.wireName,
  'is_active': isActive,
  'type': 'access',
  'exp': _futureExpiration(),
};

String _jwt(Map<String, dynamic> payload) {
  String encode(Map<String, dynamic> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

  final header = encode(<String, dynamic>{'alg': 'none', 'typ': 'JWT'});
  return '$header.${encode(payload)}.signature';
}

String _accessToken({UserRole role = UserRole.user, bool isActive = true}) =>
    _jwt(_accessTokenPayload(role: role, isActive: isActive));

/// An [AuthService] fake that records refresh/category calls without HTTP.
class _FakeAuthService extends AuthService {
  final List<RefreshRequest> refreshRequests = <RefreshRequest>[];
  final List<String> categoryLanguageCodes = <String>[];
  final List<String?> categoryAccessTokens = <String?>[];

  AuthResponse? refreshResponse;
  Exception? refreshException;
  Completer<void>? refreshStarted;
  Completer<void>? refreshGate;
  List<Category> categories = <Category>[];

  @override
  Future<AuthResponse> refresh(RefreshRequest request) async {
    refreshRequests.add(request);
    final started = refreshStarted;
    if (started != null && !started.isCompleted) started.complete();
    final gate = refreshGate;
    if (gate != null) await gate.future;
    final exception = refreshException;
    if (exception != null) throw exception;
    final response = refreshResponse;
    if (response == null) {
      throw StateError('No refresh response configured');
    }
    return response;
  }

  @override
  Future<List<Category>> getCategories(
    String languageCode, {
    String? accessToken,
  }) async {
    categoryLanguageCodes.add(languageCode);
    categoryAccessTokens.add(accessToken);
    return categories;
  }
}

/// A mock HTTP client that records requests and returns canned responses.
class _MockHttpClient extends http.BaseClient {
  _MockHttpClient();

  final List<_CapturedRequest> requests = [];
  final List<_ScriptedResponse> _scriptedResponses = <_ScriptedResponse>[];

  // Response configuration
  int statusCode = 200;
  Map<String, String>? responseHeaders;
  String responseBodyString = '{}';
  void Function()? onRequest;

  void enqueueResponses(List<http.Response> responses) {
    _scriptedResponses.addAll(
      responses.map((response) => _ScriptedResponse(response)),
    );
  }

  void enqueueGatedResponse(http.Response response, Completer<void> gate) {
    _scriptedResponses.add(_ScriptedResponse(response, gate));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().fold<List<int>>(
      [],
      (prev, curr) => prev..addAll(curr),
    );
    final bodyString = utf8.decode(bodyBytes);

    requests.add(
      _CapturedRequest(
        request.method,
        request.url.toString(),
        bodyString,
        request.headers,
      ),
    );
    onRequest?.call();

    final scripted = _scriptedResponses.isNotEmpty
        ? _scriptedResponses.removeAt(0)
        : null;
    final response =
        scripted?.response ??
        http.Response(
          responseBodyString,
          statusCode,
          headers: responseHeaders ?? {},
        );
    final gate = scripted?.gate;
    if (gate != null) await gate.future;
    return http.StreamedResponse(
      Stream.fromIterable([response.bodyBytes]),
      response.statusCode,
      headers: response.headers,
    );
  }

  void reset() {
    requests.clear();
    _scriptedResponses.clear();
    statusCode = 200;
    responseHeaders = null;
    responseBodyString = '{}';
    onRequest = null;
  }
}

class _ScriptedResponse {
  const _ScriptedResponse(this.response, [this.gate]);

  final http.Response response;
  final Completer<void>? gate;
}

class _CapturedRequest {
  final String method;
  final String url;
  final String body;
  final Map<String, String> headers;

  const _CapturedRequest(this.method, this.url, this.body, this.headers);

  Map<String, dynamic> get jsonBody => body.isEmpty
      ? <String, dynamic>{}
      : jsonDecode(body) as Map<String, dynamic>;
}

/// Testable version of AuthMiddleware that uses a mock HTTP client.
/// This extends AuthMiddleware and overrides httpClient with a mock.
class _TestableAuthMiddleware extends AuthMiddleware {
  _TestableAuthMiddleware({
    required this.mockClient,
    super.authService,
    super.tokenStorage,
  });

  final _MockHttpClient mockClient;

  @override
  http.Client get httpClient => mockClient;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthMiddleware', () {
    late _MockHttpClient mockClient;
    late _TestableAuthMiddleware middleware;
    late TokenStorage tokenStorage;
    late AuthService authService;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      mockClient = _MockHttpClient();
      tokenStorage = TokenStorage();
      authService = AuthService();
      middleware = _TestableAuthMiddleware(
        mockClient: mockClient,
        authService: authService,
        tokenStorage: tokenStorage,
      );
    });

    tearDown(() async {
      // Join any leaked refresh, or run and finish a no-op when none exists.
      // This leaves the process-wide coordinator empty before the next test.
      await AuthRefreshCoordinator.run(() async => AuthRefreshResult.retryable);
    });

    group('successful requests', () {
      test('GET request adds Authorization header when token exists', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 200;
        mockClient.responseBodyString = '{"data": "test"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 200);
        expect(mockClient.requests, hasLength(1));
        expect(
          mockClient.requests.single.headers['Authorization'],
          'Bearer test-access-token',
        );
      });

      test('GET request works without token', () async {
        mockClient.statusCode = 200;
        mockClient.responseBodyString = '{"data": "public"}';

        final response = await middleware.get('https://api.example.com/public');

        expect(response.statusCode, 200);
        expect(
          mockClient.requests.single.headers.containsKey('Authorization'),
          isFalse,
        );
      });

      test('POST request includes body and token', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 201;
        mockClient.responseBodyString = '{"id": 1}';

        final response = await middleware.post(
          'https://api.example.com/items',
          body: '{"name": "test"}',
        );

        expect(response.statusCode, 201);
        expect(mockClient.requests.single.jsonBody['name'], 'test');
        expect(
          mockClient.requests.single.headers['Authorization'],
          'Bearer test-access-token',
        );
      });

      test('PUT request works correctly', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 200;
        mockClient.responseBodyString = '{"updated": true}';

        final response = await middleware.put(
          'https://api.example.com/items/1',
          body: '{"name": "updated"}',
        );

        expect(response.statusCode, 200);
        expect(mockClient.requests.single.method, 'PUT');
      });

      test('PATCH request works correctly', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 200;
        mockClient.responseBodyString = '{"patched": true}';

        final response = await middleware.patch(
          'https://api.example.com/items/1',
          body: '{"name": "patched"}',
        );

        expect(response.statusCode, 200);
        expect(mockClient.requests.single.method, 'PATCH');
      });

      test('DELETE request works correctly', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 204;

        final response = await middleware.delete(
          'https://api.example.com/items/1',
        );

        expect(response.statusCode, 204);
        expect(mockClient.requests.single.method, 'DELETE');
      });

      test('includes custom headers', () async {
        await tokenStorage.setAccessToken('test-access-token');
        mockClient.statusCode = 200;

        await middleware.get(
          'https://api.example.com/test',
          headers: {'X-Custom-Header': 'custom-value'},
        );

        expect(
          mockClient.requests.single.headers['X-Custom-Header'],
          'custom-value',
        );
      });
    });

    group('423 account locked', () {
      test('clears tokens on 423 response', () async {
        await tokenStorage.setAccessToken('test-access-token');
        await tokenStorage.setRefreshToken('test-refresh-token');

        mockClient.statusCode = 423;
        mockClient.responseBodyString = '{"error": "Account locked"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 423);
        expect(await tokenStorage.hasTokens(), isFalse);
      });
    });

    group('401 handling', () {
      test('returns 401 without retry when no refresh token', () async {
        await tokenStorage.setAccessToken('test-token');
        mockClient.statusCode = 401;
        mockClient.responseBodyString = '{"error": "Unauthorized"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 401);
        // Should only make one request (no retry)
        expect(mockClient.requests, hasLength(1));
      });
    });

    group('token refresh', () {
      late _FakeAuthService fakeAuthService;

      setUp(() {
        fakeAuthService = _FakeAuthService();
        middleware = _TestableAuthMiddleware(
          mockClient: mockClient,
          authService: fakeAuthService,
          tokenStorage: tokenStorage,
        );
      });

      Future<void> seedOriginalSession() async {
        await tokenStorage.setAccessToken('original-access-token');
        await tokenStorage.setRefreshToken('original-refresh-token');
      }

      Future<void> expectSessionCleared() async {
        expect(await tokenStorage.getAccessToken(), isNull);
        expect(await tokenStorage.getRefreshToken(), isNull);
        expect(await tokenStorage.hasTokens(), isFalse);
        expect(await tokenStorage.getRole(), isNull);
        expect(await tokenStorage.getIsActive(), isNull);
      }

      test(
        'independent instances share one refresh and retry with the same pair',
        () async {
          await seedOriginalSession();
          final rotatedAccessToken = _accessToken(role: UserRole.questionAdmin);
          final rotatedPair = AuthResponse(
            accessToken: rotatedAccessToken,
            refreshToken: 'rotated-refresh-token',
          );
          final firstAuthService = _FakeAuthService();
          final secondAuthService = _FakeAuthService();
          final firstRefreshStarted = Completer<void>();
          final secondRefreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          firstAuthService.refreshStarted = firstRefreshStarted;
          secondAuthService.refreshStarted = secondRefreshStarted;
          firstAuthService.refreshGate = refreshGate;
          secondAuthService.refreshGate = refreshGate;
          firstAuthService.refreshResponse = rotatedPair;
          secondAuthService.refreshResponse = rotatedPair;

          final firstClient = _MockHttpClient();
          final secondClient = _MockHttpClient();
          firstClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"client":"first"}', 200),
          ]);
          secondClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"client":"second"}', 200),
          ]);
          final firstMiddleware = _TestableAuthMiddleware(
            mockClient: firstClient,
            authService: firstAuthService,
            tokenStorage: tokenStorage,
          );
          final secondMiddleware = _TestableAuthMiddleware(
            mockClient: secondClient,
            authService: secondAuthService,
            tokenStorage: tokenStorage,
          );

          final firstResponse = firstMiddleware.get(
            'https://api.example.com/first',
          );
          final secondResponse = secondMiddleware.get(
            'https://api.example.com/second',
          );
          try {
            await Future.any(<Future<void>>[
              firstRefreshStarted.future,
              secondRefreshStarted.future,
            ]).timeout(const Duration(seconds: 5));
            // Let the other 401 reach the coordinator while the refresh is
            // demonstrably still in flight.
            await pumpEventQueue();
            expect(
              firstAuthService.refreshRequests.length +
                  secondAuthService.refreshRequests.length,
              1,
            );

            refreshGate.complete();
            final responses = await Future.wait(<Future<http.Response>>[
              firstResponse,
              secondResponse,
            ]);

            expect(responses.map((response) => response.statusCode), [
              200,
              200,
            ]);
            expect(
              firstAuthService.refreshRequests.length +
                  secondAuthService.refreshRequests.length,
              1,
            );
            for (final client in <_MockHttpClient>[firstClient, secondClient]) {
              expect(client.requests, hasLength(2));
              expect(
                client.requests[0].headers['Authorization'],
                'Bearer original-access-token',
              );
              expect(
                client.requests[1].headers['Authorization'],
                'Bearer $rotatedAccessToken',
              );
            }
            expect(await tokenStorage.getAccessToken(), rotatedAccessToken);
            expect(
              await tokenStorage.getRefreshToken(),
              'rotated-refresh-token',
            );
          } finally {
            if (!refreshGate.isCompleted) refreshGate.complete();
            await Future.wait(<Future<http.Response>>[
              firstResponse,
              secondResponse,
            ]);
          }
        },
      );

      test('a late stale refresh failure cannot clear a newer pair', () async {
        await seedOriginalSession();
        final refreshStarted = Completer<void>();
        final refreshGate = Completer<void>();
        fakeAuthService.refreshStarted = refreshStarted;
        fakeAuthService.refreshGate = refreshGate;
        fakeAuthService.refreshException = const ApiException('stale', 401);
        mockClient.enqueueResponses(<http.Response>[
          http.Response('{"error":"expired"}', 401),
          http.Response('{"data":"ok"}', 200),
        ]);
        final newestAccessToken = _accessToken(role: UserRole.superAdmin);

        final pendingResponse = middleware.get('https://api.example.com/test');
        try {
          await refreshStarted.future.timeout(const Duration(seconds: 5));
          await tokenStorage.setTokenPair(
            AuthResponse(
              accessToken: newestAccessToken,
              refreshToken: 'newest-refresh-token',
            ),
          );
          refreshGate.complete();

          final response = await pendingResponse;

          expect(response.statusCode, 200);
          expect(mockClient.requests, hasLength(2));
          expect(
            mockClient.requests[1].headers['Authorization'],
            'Bearer $newestAccessToken',
          );
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(await tokenStorage.getAccessToken(), newestAccessToken);
          expect(await tokenStorage.getRefreshToken(), 'newest-refresh-token');
        } finally {
          if (!refreshGate.isCompleted) refreshGate.complete();
          await pendingResponse;
        }
      });

      test('a late stale retry failure cannot clear a newer pair', () async {
        await seedOriginalSession();
        final rotatedAccessToken = _accessToken();
        fakeAuthService.refreshResponse = AuthResponse(
          accessToken: rotatedAccessToken,
          refreshToken: 'rotated-refresh-token',
        );
        final retryResponseGate = Completer<void>();
        final retryRequestSent = Completer<void>();
        mockClient.enqueueResponses(<http.Response>[
          http.Response('{"error":"expired"}', 401),
        ]);
        mockClient.enqueueGatedResponse(
          http.Response('{"error":"stale"}', 401),
          retryResponseGate,
        );
        mockClient.onRequest = () {
          if (mockClient.requests.length == 2 &&
              !retryRequestSent.isCompleted) {
            retryRequestSent.complete();
          }
        };
        final newestAccessToken = _accessToken(role: UserRole.superAdmin);

        final pendingResponse = middleware.get('https://api.example.com/test');
        try {
          await retryRequestSent.future.timeout(const Duration(seconds: 5));
          expect(await tokenStorage.getAccessToken(), rotatedAccessToken);
          await tokenStorage.setTokenPair(
            AuthResponse(
              accessToken: newestAccessToken,
              refreshToken: 'newest-refresh-token',
            ),
          );
          retryResponseGate.complete();

          final response = await pendingResponse;

          expect(response.statusCode, 401);
          expect(mockClient.requests, hasLength(2));
          expect(
            mockClient.requests[1].headers['Authorization'],
            'Bearer $rotatedAccessToken',
          );
          expect(await tokenStorage.getAccessToken(), newestAccessToken);
          expect(await tokenStorage.getRefreshToken(), 'newest-refresh-token');
        } finally {
          if (!retryResponseGate.isCompleted) retryResponseGate.complete();
          await pendingResponse;
        }
      });

      test(
        'controller joins middleware refresh and reconciles via session event',
        () async {
          await seedOriginalSession();
          final rotatedAccessToken = _accessToken(role: UserRole.questionAdmin);
          final rotatedPair = AuthResponse(
            accessToken: rotatedAccessToken,
            refreshToken: 'rotated-refresh-token',
          );
          final refreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          fakeAuthService.refreshStarted = refreshStarted;
          fakeAuthService.refreshGate = refreshGate;
          fakeAuthService.refreshResponse = rotatedPair;
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"data":"ok"}', 200),
          ]);
          final controllerAuthService = _FakeAuthService()
            ..refreshResponse = rotatedPair;
          final controller = AuthController(
            authService: controllerAuthService,
            tokenStorage: tokenStorage,
          );
          addTearDown(controller.dispose);
          final controllerAuthenticated = Completer<void>();
          controller.addListener(() {
            if (controller.isAuthenticated &&
                !controllerAuthenticated.isCompleted) {
              controllerAuthenticated.complete();
            }
          });

          final middlewareResponse = middleware.get(
            'https://api.example.com/test',
          );
          Future<AuthRefreshResult>? controllerResult;
          try {
            await refreshStarted.future.timeout(const Duration(seconds: 5));
            final pendingControllerResult = controller
                .refreshSessionWithStatus();
            controllerResult = pendingControllerResult;
            await pumpEventQueue();
            expect(controllerAuthService.refreshRequests, isEmpty);

            refreshGate.complete();
            final result = await pendingControllerResult;
            final response = await middlewareResponse;
            await controllerAuthenticated.future.timeout(
              const Duration(seconds: 5),
            );

            expect(result, AuthRefreshResult.success);
            expect(response.statusCode, 200);
            expect(fakeAuthService.refreshRequests, hasLength(1));
            expect(controllerAuthService.refreshRequests, isEmpty);
            expect(mockClient.requests, hasLength(2));
            expect(
              mockClient.requests[1].headers['Authorization'],
              'Bearer $rotatedAccessToken',
            );
            expect(controller.isAuthenticated, isTrue);
            expect(controller.role, UserRole.questionAdmin);
            expect(await tokenStorage.getAccessToken(), rotatedAccessToken);
            expect(
              await tokenStorage.getRefreshToken(),
              'rotated-refresh-token',
            );
          } finally {
            if (!refreshGate.isCompleted) refreshGate.complete();
            await middlewareResponse;
            final pendingControllerResult = controllerResult;
            if (pendingControllerResult != null) {
              await pendingControllerResult;
            }
          }
        },
      );

      test(
        'controller-owned inactive refresh locks joining middleware without retry',
        () async {
          await seedOriginalSession();
          final inactiveAccessToken = _accessToken(isActive: false);
          final refreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          final controllerAuthService = _FakeAuthService()
            ..refreshStarted = refreshStarted
            ..refreshGate = refreshGate
            ..refreshResponse = AuthResponse(
              accessToken: inactiveAccessToken,
              refreshToken: 'inactive-refresh-token',
            );
          final controller = AuthController(
            authService: controllerAuthService,
            tokenStorage: tokenStorage,
          );
          addTearDown(controller.dispose);
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final controllerResult = controller.refreshSessionWithStatus();
          Future<http.Response>? middlewareResponse;
          try {
            await refreshStarted.future.timeout(const Duration(seconds: 5));
            final pendingMiddlewareResponse = middleware.get(
              'https://api.example.com/test',
            );
            middlewareResponse = pendingMiddlewareResponse;
            // Let the 401 reach the coordinator while the controller-owned
            // refresh is demonstrably still in flight.
            await pumpEventQueue();
            expect(mockClient.requests, hasLength(1));
            expect(fakeAuthService.refreshRequests, isEmpty);

            refreshGate.complete();
            final result = await controllerResult;
            final response = await pendingMiddlewareResponse;

            expect(result, AuthRefreshResult.success);
            expect(response.statusCode, 423);
            expect(response.body, 'Account locked');
            // The initial 401 is the only protected request: no retry is made.
            expect(mockClient.requests, hasLength(1));
            expect(controllerAuthService.refreshRequests, hasLength(1));
            expect(fakeAuthService.refreshRequests, isEmpty);
            expect(controller.isAccountLocked, isTrue);
            expect(await tokenStorage.getIsActive(), isFalse);
          } finally {
            if (!refreshGate.isCompleted) refreshGate.complete();
            await controllerResult;
            final pendingMiddlewareResponse = middlewareResponse;
            if (pendingMiddlewareResponse != null) {
              await pendingMiddlewareResponse;
            }
          }
        },
      );

      test(
        'controller-owned active refresh lets joining middleware retry once',
        () async {
          await seedOriginalSession();
          final rotatedAccessToken = _accessToken(role: UserRole.questionAdmin);
          final refreshStarted = Completer<void>();
          final refreshGate = Completer<void>();
          final controllerAuthService = _FakeAuthService()
            ..refreshStarted = refreshStarted
            ..refreshGate = refreshGate
            ..refreshResponse = AuthResponse(
              accessToken: rotatedAccessToken,
              refreshToken: 'rotated-refresh-token',
            );
          final controller = AuthController(
            authService: controllerAuthService,
            tokenStorage: tokenStorage,
          );
          addTearDown(controller.dispose);
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"data":"ok"}', 200),
            http.Response('unexpected retry', 500),
          ]);

          final controllerResult = controller.refreshSessionWithStatus();
          Future<http.Response>? middlewareResponse;
          try {
            await refreshStarted.future.timeout(const Duration(seconds: 5));
            final pendingMiddlewareResponse = middleware.get(
              'https://api.example.com/test',
            );
            middlewareResponse = pendingMiddlewareResponse;
            await pumpEventQueue();
            expect(mockClient.requests, hasLength(1));
            expect(fakeAuthService.refreshRequests, isEmpty);

            refreshGate.complete();
            final result = await controllerResult;
            final response = await pendingMiddlewareResponse;

            expect(result, AuthRefreshResult.success);
            expect(response.statusCode, 200);
            expect(response.body, '{"data":"ok"}');
            expect(mockClient.requests, hasLength(2));
            expect(
              mockClient.requests[0].headers['Authorization'],
              'Bearer original-access-token',
            );
            expect(
              mockClient.requests[1].headers['Authorization'],
              'Bearer $rotatedAccessToken',
            );
            expect(controllerAuthService.refreshRequests, hasLength(1));
            expect(fakeAuthService.refreshRequests, isEmpty);
            expect(controller.isAuthenticated, isTrue);
            expect(controller.isAccountLocked, isFalse);
            expect(controller.role, UserRole.questionAdmin);
            expect(await tokenStorage.getAccessToken(), rotatedAccessToken);
            expect(
              await tokenStorage.getRefreshToken(),
              'rotated-refresh-token',
            );
          } finally {
            if (!refreshGate.isCompleted) refreshGate.complete();
            await controllerResult;
            final pendingMiddlewareResponse = middlewareResponse;
            if (pendingMiddlewareResponse != null) {
              await pendingMiddlewareResponse;
            }
          }
        },
      );

      test(
        'rotates both tokens, persists claims, and retries only once',
        () async {
          await seedOriginalSession();
          await tokenStorage.setRole(UserRole.user);
          await tokenStorage.setIsActive(false);
          final rotatedAccessToken = _accessToken(role: UserRole.questionAdmin);
          fakeAuthService.refreshResponse = AuthResponse(
            accessToken: rotatedAccessToken,
            refreshToken: 'rotated-refresh-token',
          );
          fakeAuthService.categories = <Category>[
            const Category(id: 7, name: 'General', language: 'en'),
          ];
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"data":"ok"}', 200),
            http.Response('unexpected retry', 500),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 200);
          expect(response.body, '{"data":"ok"}');
          expect(mockClient.requests, hasLength(2));
          expect(
            mockClient.requests[0].headers['Authorization'],
            'Bearer original-access-token',
          );
          expect(
            mockClient.requests[1].headers['Authorization'],
            'Bearer $rotatedAccessToken',
          );
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(
            fakeAuthService.refreshRequests.single.refreshToken,
            'original-refresh-token',
          );
          expect(await tokenStorage.getAccessToken(), rotatedAccessToken);
          expect(await tokenStorage.getRefreshToken(), 'rotated-refresh-token');
          expect(await tokenStorage.getRole(), UserRole.questionAdmin);
          expect(await tokenStorage.getIsActive(), isTrue);
          expect(fakeAuthService.categoryLanguageCodes, hasLength(1));
          expect(fakeAuthService.categoryAccessTokens, <String?>[
            rotatedAccessToken,
          ]);
          expect(await tokenStorage.getCategories(), <int, String>{
            7: 'General',
          });
        },
      );

      test(
        'does not retry again when the retried request returns 401',
        () async {
          await seedOriginalSession();
          final rotatedAccessToken = _accessToken(role: UserRole.superAdmin);
          fakeAuthService.refreshResponse = AuthResponse(
            accessToken: rotatedAccessToken,
            refreshToken: 'rotated-refresh-token',
          );
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('{"error":"still unauthorized"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 401);
          expect(response.body, '{"error":"still unauthorized"}');
          expect(mockClient.requests, hasLength(2));
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(
            mockClient.requests[1].headers['Authorization'],
            'Bearer $rotatedAccessToken',
          );
          expect(fakeAuthService.categoryAccessTokens, <String?>[
            rotatedAccessToken,
          ]);
        },
      );

      test(
        'rejects a malformed refreshed access token and clears session',
        () async {
          await seedOriginalSession();
          await tokenStorage.setRole(UserRole.questionAdmin);
          await tokenStorage.setIsActive(true);
          fakeAuthService.refreshResponse = const AuthResponse(
            accessToken: 'not-a-jwt',
            refreshToken: 'rotated-refresh-token',
          );
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 401);
          expect(mockClient.requests, hasLength(1));
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(fakeAuthService.categoryAccessTokens, isEmpty);
          await expectSessionCleared();
        },
      );

      test(
        'rejects a legacy refreshed access token and clears session',
        () async {
          await seedOriginalSession();
          await tokenStorage.setRole(UserRole.questionAdmin);
          await tokenStorage.setIsActive(true);
          final legacyPayload = _accessTokenPayload()
            ..remove('role')
            ..remove('is_active')
            ..['is_admin'] = true;
          final legacyAccessToken = _jwt(legacyPayload);
          expect(AccessTokenClaims.tryFromJwt(legacyAccessToken), isNull);
          fakeAuthService.refreshResponse = AuthResponse(
            accessToken: legacyAccessToken,
            refreshToken: 'rotated-refresh-token',
          );
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 401);
          expect(mockClient.requests, hasLength(1));
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(fakeAuthService.categoryAccessTokens, isEmpty);
          await expectSessionCleared();
        },
      );

      test('returns 423 without retrying for a valid inactive token', () async {
        await seedOriginalSession();
        await tokenStorage.setRole(UserRole.superAdmin);
        await tokenStorage.setIsActive(true);
        final inactiveAccessToken = _accessToken(isActive: false);
        final claims = AccessTokenClaims.tryFromJwt(inactiveAccessToken);
        expect(claims, isNotNull);
        expect(claims?.isExpired(), isFalse);
        expect(claims?.role, UserRole.user);
        expect(claims?.isActive, isFalse);
        fakeAuthService.refreshResponse = AuthResponse(
          accessToken: inactiveAccessToken,
          refreshToken: 'rotated-refresh-token',
        );
        mockClient.enqueueResponses(<http.Response>[
          http.Response('{"error":"expired"}', 401),
          http.Response('unexpected retry', 200),
        ]);

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 423);
        expect(response.body, 'Account locked');
        expect(mockClient.requests, hasLength(1));
        expect(fakeAuthService.refreshRequests, hasLength(1));
        expect(fakeAuthService.categoryAccessTokens, isEmpty);
        await expectSessionCleared();
      });

      test(
        'preserves tokens and does not retry when refresh returns 503',
        () async {
          await seedOriginalSession();
          await tokenStorage.setRole(UserRole.questionAdmin);
          await tokenStorage.setIsActive(true);
          fakeAuthService.refreshException = const ApiException(
            'maintenance',
            503,
          );
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 503);
          expect(response.body, 'Maintenance');
          expect(mockClient.requests, hasLength(1));
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(fakeAuthService.categoryAccessTokens, isEmpty);
          expect(await tokenStorage.getAccessToken(), 'original-access-token');
          expect(
            await tokenStorage.getRefreshToken(),
            'original-refresh-token',
          );
          expect(await tokenStorage.hasTokens(), isTrue);
          expect(await tokenStorage.getRole(), UserRole.questionAdmin);
          expect(await tokenStorage.getIsActive(), isTrue);
        },
      );

      test(
        'preserves tokens and returns 502 when refresh has a network failure',
        () async {
          await seedOriginalSession();
          await tokenStorage.setRole(UserRole.questionAdmin);
          await tokenStorage.setIsActive(true);
          fakeAuthService.refreshException = http.ClientException('offline');
          mockClient.enqueueResponses(<http.Response>[
            http.Response('{"error":"expired"}', 401),
            http.Response('unexpected retry', 200),
          ]);

          final response = await middleware.get('https://api.example.com/test');

          expect(response.statusCode, 502);
          expect(response.body, 'Temporary authentication failure');
          expect(mockClient.requests, hasLength(1));
          expect(fakeAuthService.refreshRequests, hasLength(1));
          expect(fakeAuthService.categoryAccessTokens, isEmpty);
          expect(await tokenStorage.getAccessToken(), 'original-access-token');
          expect(
            await tokenStorage.getRefreshToken(),
            'original-refresh-token',
          );
          expect(await tokenStorage.hasTokens(), isTrue);
          expect(await tokenStorage.getRole(), UserRole.questionAdmin);
          expect(await tokenStorage.getIsActive(), isTrue);
        },
      );
    });

    group('503 maintenance', () {
      late MaintenanceController maintenance;

      setUp(() {
        MaintenanceController.resetMaintenanceTracker();
        maintenance = MaintenanceController();
        maintenance.registerAsMaintenanceTracker();
      });

      tearDown(() {
        maintenance.dispose();
        MaintenanceController.resetMaintenanceTracker();
      });

      test('marks maintenance active without touching the tokens', () async {
        await tokenStorage.setAccessToken('test-access-token');
        await tokenStorage.setRefreshToken('test-refresh-token');
        mockClient.statusCode = 503;
        mockClient.responseBodyString = '{"error":"maintenance"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 503);
        expect(maintenance.status, MaintenanceStatus.active);
        // A 503 must not be mistaken for an auth failure.
        expect(await tokenStorage.hasTokens(), isTrue);
        expect(mockClient.requests, hasLength(1));
      });
    });

    group('error responses', () {
      test('returns error response without throwing on 500', () async {
        mockClient.statusCode = 500;
        mockClient.responseBodyString = '{"error": "Internal server error"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 500);
        expect(response.body, '{"error": "Internal server error"}');
      });

      test('returns 403 without retry', () async {
        await tokenStorage.setAccessToken('test-token');
        mockClient.statusCode = 403;
        mockClient.responseBodyString = '{"error": "Forbidden"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 403);
        expect(mockClient.requests, hasLength(1));
      });

      test('returns 404 without retry', () async {
        await tokenStorage.setAccessToken('test-token');
        mockClient.statusCode = 404;
        mockClient.responseBodyString = '{"error": "Not found"}';

        final response = await middleware.get('https://api.example.com/test');

        expect(response.statusCode, 404);
        expect(mockClient.requests, hasLength(1));
      });
    });
  });
}
