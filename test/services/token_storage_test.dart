import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Test-only access to the in-memory store backing SharedPreferences.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:vote/models/auth_models.dart';
import 'package:vote/services/token_storage.dart';

class _GatedTokenPairStore extends InMemorySharedPreferencesStore {
  _GatedTokenPairStore() : super.empty();

  Completer<void>? _pairWriteStarted;
  Completer<void>? _pairWriteGate;

  void gateNextPairWrite(Completer<void> started, Completer<void> gate) {
    _pairWriteStarted = started;
    _pairWriteGate = gate;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final result = await super.setValue(valueType, key, value);
    final started = _pairWriteStarted;
    final gate = _pairWriteGate;
    if (key == 'flutter.token_pair' && started != null && gate != null) {
      _pairWriteStarted = null;
      _pairWriteGate = null;
      started.complete();
      await gate.future;
    }
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TokenStorage', () {
    late TokenStorage tokenStorage;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tokenStorage = TokenStorage();
    });

    group('setAccessToken / getAccessToken', () {
      test('stores and retrieves the access token', () async {
        await tokenStorage.setAccessToken('test-access-token');
        final token = await tokenStorage.getAccessToken();
        expect(token, 'test-access-token');
      });

      test('returns null when no access token is stored', () async {
        final token = await tokenStorage.getAccessToken();
        expect(token, isNull);
      });

      test('overwrites existing access token', () async {
        await tokenStorage.setAccessToken('old-token');
        await tokenStorage.setAccessToken('new-token');
        final token = await tokenStorage.getAccessToken();
        expect(token, 'new-token');
      });
    });

    group('setRefreshToken / getRefreshToken', () {
      test('stores and retrieves the refresh token', () async {
        await tokenStorage.setRefreshToken('test-refresh-token');
        final token = await tokenStorage.getRefreshToken();
        expect(token, 'test-refresh-token');
      });

      test('returns null when no refresh token is stored', () async {
        final token = await tokenStorage.getRefreshToken();
        expect(token, isNull);
      });
    });

    group('setUsername / getUsername', () {
      test('stores and retrieves the username', () async {
        await tokenStorage.setUsername('testuser');
        final username = await tokenStorage.getUsername();
        expect(username, 'testuser');
      });

      test('returns null when no username is stored', () async {
        final username = await tokenStorage.getUsername();
        expect(username, isNull);
      });
    });

    group('setEmail / getEmail', () {
      test('stores and retrieves the email', () async {
        await tokenStorage.setEmail('test@example.com');
        final email = await tokenStorage.getEmail();
        expect(email, 'test@example.com');
      });

      test('returns null when no email is stored', () async {
        final email = await tokenStorage.getEmail();
        expect(email, isNull);
      });
    });

    group('setBirthYear / getBirthYear', () {
      test('stores and retrieves the birth year', () async {
        await tokenStorage.setBirthYear(1990);
        final birthYear = await tokenStorage.getBirthYear();
        expect(birthYear, 1990);
      });

      test('returns null when no birth year is stored', () async {
        final birthYear = await tokenStorage.getBirthYear();
        expect(birthYear, isNull);
      });
    });

    group('setGender / getGender', () {
      test('stores and retrieves the gender', () async {
        await tokenStorage.setGender('f');
        final gender = await tokenStorage.getGender();
        expect(gender, 'f');
      });

      test('returns null when no gender is stored', () async {
        final gender = await tokenStorage.getGender();
        expect(gender, isNull);
      });
    });

    group('setNationality / getNationality', () {
      test('stores and retrieves the nationality', () async {
        await tokenStorage.setNationality('US');
        final nationality = await tokenStorage.getNationality();
        expect(nationality, 'US');
      });

      test('returns null when no nationality is stored', () async {
        final nationality = await tokenStorage.getNationality();
        expect(nationality, isNull);
      });
    });

    group('setRegion / getRegion', () {
      test('stores and retrieves the region', () async {
        await tokenStorage.setRegion('California');
        final region = await tokenStorage.getRegion();
        expect(region, 'California');
      });

      test('returns null when no region is stored', () async {
        final region = await tokenStorage.getRegion();
        expect(region, isNull);
      });
    });

    group('setRole / getRole', () {
      test('stores and retrieves every exact backend role', () async {
        final prefs = await SharedPreferences.getInstance();

        for (final role in UserRole.values) {
          await tokenStorage.setRole(role);

          expect(await tokenStorage.getRole(), role);
          expect(prefs.getString('role'), role.wireName);
        }
      });

      test('returns null when no role is stored', () async {
        expect(await tokenStorage.getRole(), isNull);
      });

      test(
        'removes an unknown cached role instead of granting access',
        () async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('role', 'administrator');

          expect(await tokenStorage.getRole(), isNull);
          expect(prefs.containsKey('role'), isFalse);
        },
      );

      test('does not infer a role from a legacy admin flag', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('is_admin', true);

        expect(await tokenStorage.getRole(), isNull);
        expect(prefs.containsKey('is_admin'), isFalse);
      });

      test('setRole removes a legacy admin flag during migration', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('is_admin', true);

        await tokenStorage.setRole(UserRole.superAdmin);

        expect(await tokenStorage.getRole(), UserRole.superAdmin);
        expect(prefs.containsKey('is_admin'), isFalse);
      });
    });

    group('setIsActive / getIsActive', () {
      test('stores and retrieves the active-state snapshot', () async {
        await tokenStorage.setIsActive(false);
        expect(await tokenStorage.getIsActive(), isFalse);

        await tokenStorage.setIsActive(true);
        expect(await tokenStorage.getIsActive(), isTrue);
      });

      test('returns null when no active-state snapshot is stored', () async {
        expect(await tokenStorage.getIsActive(), isNull);
      });
    });

    group('setAccessTokenClaims', () {
      test('stores both role and active-state claims', () async {
        const claims = AccessTokenClaims(
          sub: 'user-id',
          username: 'testuser',
          role: UserRole.questionAdmin,
          isActive: false,
          type: 'access',
          exp: 2000000000,
        );

        await tokenStorage.setAccessTokenClaims(claims);

        expect(await tokenStorage.getRole(), UserRole.questionAdmin);
        expect(await tokenStorage.getIsActive(), isFalse);
      });
    });

    group('setTokenPair', () {
      test('replaces both tokens during rotation', () async {
        await tokenStorage.setAccessToken('old-access');
        await tokenStorage.setRefreshToken('old-refresh');

        await tokenStorage.setTokenPair(
          const AuthResponse(
            accessToken: 'new-access',
            refreshToken: 'new-refresh',
          ),
        );

        expect(await tokenStorage.getAccessToken(), 'new-access');
        expect(await tokenStorage.getRefreshToken(), 'new-refresh');
      });

      test('readers see one whole generation between rotation writes', () async {
        final store = _GatedTokenPairStore();
        SharedPreferencesStorePlatform.instance = store;
        await tokenStorage.setTokenPair(
          const AuthResponse(
            accessToken: 'old-access',
            refreshToken: 'old-refresh',
          ),
        );
        final prefs = await SharedPreferences.getInstance();
        final pairWriteStarted = Completer<void>();
        final pairWriteGate = Completer<void>();
        store.gateNextPairWrite(pairWriteStarted, pairWriteGate);

        final rotation = tokenStorage.setTokenPair(
          const AuthResponse(
            accessToken: 'new-access',
            refreshToken: 'new-refresh',
          ),
        );
        try {
          await pairWriteStarted.future.timeout(const Duration(seconds: 5));

          // The pair JSON is already new while both legacy copies are old.
          // This is the intermediate state in which mixed reads used to occur.
          expect(prefs.getString('access_token'), 'old-access');
          expect(prefs.getString('refresh_token'), 'old-refresh');
          expect(jsonDecode(prefs.getString('token_pair')!), <String, dynamic>{
            'access_token': 'new-access',
            'refresh_token': 'new-refresh',
          });
          expect(await tokenStorage.getAccessToken(), 'new-access');
          expect(await tokenStorage.getRefreshToken(), 'new-refresh');
        } finally {
          if (!pairWriteGate.isCompleted) pairWriteGate.complete();
          await rotation;
        }

        expect(prefs.getString('access_token'), 'new-access');
        expect(prefs.getString('refresh_token'), 'new-refresh');
        expect(await tokenStorage.getAccessToken(), 'new-access');
        expect(await tokenStorage.getRefreshToken(), 'new-refresh');
      });

      test('legacy individual accessors preserve the paired token', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('access_token', 'legacy-access');
        await prefs.setString('refresh_token', 'legacy-refresh');

        expect(await tokenStorage.getAccessToken(), 'legacy-access');
        expect(await tokenStorage.getRefreshToken(), 'legacy-refresh');

        await tokenStorage.setAccessToken('updated-access');
        expect(await tokenStorage.getAccessToken(), 'updated-access');
        expect(await tokenStorage.getRefreshToken(), 'legacy-refresh');

        await tokenStorage.setRefreshToken('updated-refresh');
        expect(await tokenStorage.getAccessToken(), 'updated-access');
        expect(await tokenStorage.getRefreshToken(), 'updated-refresh');
        expect(prefs.getString('access_token'), 'updated-access');
        expect(prefs.getString('refresh_token'), 'updated-refresh');
        expect(jsonDecode(prefs.getString('token_pair')!), <String, dynamic>{
          'access_token': 'updated-access',
          'refresh_token': 'updated-refresh',
        });
      });
    });

    group('setCategories / getCategories', () {
      test('stores and retrieves the category mapping', () async {
        final categories = {1: 'General', 2: 'Health', 3: 'Environment'};
        await tokenStorage.setCategories(categories);
        final result = await tokenStorage.getCategories();
        expect(result, categories);
      });

      test('returns empty map when no categories are stored', () async {
        final result = await tokenStorage.getCategories();
        expect(result, isEmpty);
      });

      test('returns empty map when stored value is empty string', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('categories', '');
        final result = await tokenStorage.getCategories();
        expect(result, isEmpty);
      });

      test('handles malformed JSON gracefully', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('categories', 'not valid json');
        final result = await tokenStorage.getCategories();
        expect(result, isEmpty);
      });

      test('handles non-map JSON gracefully', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('categories', '["not", "a", "map"]');
        final result = await tokenStorage.getCategories();
        expect(result, isEmpty);
      });

      test('parses string keys to int', () async {
        final categories = {'1': 'One', '2': 'Two'};
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('categories', jsonEncode(categories));
        final result = await tokenStorage.getCategories();
        expect(result, {1: 'One', 2: 'Two'});
      });

      test('ignores non-string values', () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('categories', '{"1": 123, "2": "valid"}');
        final result = await tokenStorage.getCategories();
        // Non-string values should be filtered out
        expect(result, {2: 'valid'});
      });
    });

    group('clearAll', () {
      test('clears all stored data', () async {
        await tokenStorage.setAccessToken('access');
        await tokenStorage.setRefreshToken('refresh');
        await tokenStorage.setUsername('user');
        await tokenStorage.setEmail('user@example.com');
        await tokenStorage.setBirthYear(1990);
        await tokenStorage.setGender('f');
        await tokenStorage.setNationality('US');
        await tokenStorage.setRegion('CA');
        await tokenStorage.setRole(UserRole.superAdmin);
        await tokenStorage.setIsActive(false);
        await tokenStorage.setCategories({1: 'Test'});
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('is_admin', true);

        await tokenStorage.clearAll();

        expect(await tokenStorage.getAccessToken(), isNull);
        expect(await tokenStorage.getRefreshToken(), isNull);
        expect(await tokenStorage.getUsername(), isNull);
        expect(await tokenStorage.getEmail(), isNull);
        expect(await tokenStorage.getBirthYear(), isNull);
        expect(await tokenStorage.getGender(), isNull);
        expect(await tokenStorage.getNationality(), isNull);
        expect(await tokenStorage.getRegion(), isNull);
        expect(await tokenStorage.getRole(), isNull);
        expect(await tokenStorage.getIsActive(), isNull);
        expect(prefs.containsKey('is_admin'), isFalse);
        expect(await tokenStorage.getCategories(), isEmpty);
      });

      test('removes the pair snapshot and its legacy copies', () async {
        await tokenStorage.setTokenPair(
          const AuthResponse(accessToken: 'access', refreshToken: 'refresh'),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('token_pair'), isTrue);

        await tokenStorage.clearAll();

        expect(prefs.containsKey('token_pair'), isFalse);
        expect(prefs.containsKey('access_token'), isFalse);
        expect(prefs.containsKey('refresh_token'), isFalse);
        expect(await tokenStorage.getAccessToken(), isNull);
        expect(await tokenStorage.getRefreshToken(), isNull);
      });
    });

    group('hasTokens', () {
      test('returns true when both tokens are present', () async {
        await tokenStorage.setAccessToken('access');
        await tokenStorage.setRefreshToken('refresh');
        final hasTokens = await tokenStorage.hasTokens();
        expect(hasTokens, isTrue);
      });

      test('returns false when only access token is present', () async {
        await tokenStorage.setAccessToken('access');
        final hasTokens = await tokenStorage.hasTokens();
        expect(hasTokens, isFalse);
      });

      test('returns false when only refresh token is present', () async {
        await tokenStorage.setRefreshToken('refresh');
        final hasTokens = await tokenStorage.hasTokens();
        expect(hasTokens, isFalse);
      });

      test('returns false when no tokens are present', () async {
        final hasTokens = await tokenStorage.hasTokens();
        expect(hasTokens, isFalse);
      });
    });

    group('persistence across instances', () {
      test('data persists across TokenStorage instances', () async {
        await tokenStorage.setAccessToken('persistent-token');
        await tokenStorage.setUsername('persistent-user');
        await tokenStorage.setRole(UserRole.questionAdmin);
        await tokenStorage.setIsActive(false);
        await tokenStorage.setCategories({42: 'Answer'});

        // Create a new instance
        final newStorage = TokenStorage();

        expect(await newStorage.getAccessToken(), 'persistent-token');
        expect(await newStorage.getUsername(), 'persistent-user');
        expect(await newStorage.getRole(), UserRole.questionAdmin);
        expect(await newStorage.getIsActive(), isFalse);
        expect(await newStorage.getCategories(), {42: 'Answer'});
      });
    });
  });
}
