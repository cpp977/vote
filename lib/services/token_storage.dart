import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';

class _TokenPair {
  const _TokenPair(this.accessToken, this.refreshToken);

  final String? accessToken;
  final String? refreshToken;
}

/// Service for persisting authentication tokens and user profile data.
///
/// Secrets and personal data are kept in the platform secure store
/// ([FlutterSecureStorage], backed by Keychain/Keystore). Values written by
/// older versions to SharedPreferences are migrated on first access and the
/// plaintext copies are removed. Non-sensitive public data (the category
/// mapping) remains in SharedPreferences.
class TokenStorage {
  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  static const String _accessTokenKey = 'access_token';
  static const String _refreshTokenKey = 'refresh_token';
  static const String _tokenPairKey = 'token_pair';
  static const String _usernameKey = 'username';
  static const String _emailKey = 'email';
  static const String _birthYearKey = 'birth_year';
  static const String _genderKey = 'gender';
  static const String _nationalityKey = 'nationality';
  static const String _regionKey = 'region';
  static const String _roleKey = 'role';
  static const String _isActiveKey = 'is_active';
  // Removed during migration; its boolean value is never used to infer a role.
  static const String _legacyAdminKey = 'is_admin';
  static const String _categoriesKey = 'categories';

  /// Keys holding secrets or personal data that must not remain in
  /// SharedPreferences.
  static const List<String> _secureKeys = <String>[
    _accessTokenKey,
    _refreshTokenKey,
    _tokenPairKey,
    _usernameKey,
    _emailKey,
    _birthYearKey,
    _genderKey,
    _nationalityKey,
    _regionKey,
    _roleKey,
    _isActiveKey,
  ];

  static Future<void> _mutationTail = Future<void>.value();

  Completer<void>? _migration;

  /// Moves values written by older versions from SharedPreferences into the
  /// secure store, then removes the plaintext copies. Runs once per instance;
  /// concurrent callers await the same migration.
  Future<void> _ensureMigrated() async {
    final ongoing = _migration;
    if (ongoing != null) return ongoing.future;
    final completer = Completer<void>();
    _migration = completer;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in _secureKeys) {
        if (await _secure.read(key: key) == null) {
          final legacy = prefs.get(key);
          if (legacy != null) {
            await _secure.write(key: key, value: legacy.toString());
          }
        }
        await prefs.remove(key);
      }
      await prefs.remove(_legacyAdminKey);
    } catch (_) {
      // Migration is best-effort: secure storage stays usable even when the
      // legacy store cannot be read.
    } finally {
      completer.complete();
    }
  }

  static Future<T> _synchronizedMutation<T>(Future<T> Function() action) async {
    final previous = _mutationTail;
    final completer = Completer<void>();
    _mutationTail = completer.future;
    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
    }
  }

  Future<String?> _readSecureString(String key) async {
    await _ensureMigrated();
    return _secure.read(key: key);
  }

  Future<void> _writeSecureString(String key, String value) async {
    await _ensureMigrated();
    await _secure.write(key: key, value: value);
  }

  Future<_TokenPair?> _readTokenPair() async {
    final raw = await _readSecureString(_tokenPairKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final accessToken = decoded['access_token'];
      final refreshToken = decoded['refresh_token'];
      if (accessToken is! String? || refreshToken is! String?) return null;
      return _TokenPair(accessToken, refreshToken);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeTokenPair(String? accessToken, String? refreshToken) =>
      _writeSecureString(
        _tokenPairKey,
        jsonEncode({
          'access_token': accessToken,
          'refresh_token': refreshToken,
        }),
      );

  /// Stores the access token while preserving a consistent pair snapshot.
  Future<void> setAccessToken(String token) async {
    final pair = await _readTokenPair();
    final refreshToken =
        pair?.refreshToken ?? await _readSecureString(_refreshTokenKey);
    await _writeSecureString(_accessTokenKey, token);
    await _writeTokenPair(token, refreshToken);
  }

  /// Retrieves the stored access token, or null if not set.
  Future<String?> getAccessToken() async {
    final pair = await _readTokenPair();
    return pair?.accessToken ?? await _readSecureString(_accessTokenKey);
  }

  /// Stores the refresh token while preserving a consistent pair snapshot.
  Future<void> setRefreshToken(String token) async {
    final pair = await _readTokenPair();
    final accessToken =
        pair?.accessToken ?? await _readSecureString(_accessTokenKey);
    await _writeSecureString(_refreshTokenKey, token);
    await _writeTokenPair(accessToken, token);
  }

  /// Retrieves the stored refresh token, or null if not set.
  Future<String?> getRefreshToken() async {
    final pair = await _readTokenPair();
    return pair?.refreshToken ?? await _readSecureString(_refreshTokenKey);
  }

  /// Stores the username of the logged-in user.
  Future<void> setUsername(String username) =>
      _writeSecureString(_usernameKey, username);

  /// Retrieves the stored username, or null if not set.
  Future<String?> getUsername() => _readSecureString(_usernameKey);

  /// Stores the user's email address.
  Future<void> setEmail(String email) => _writeSecureString(_emailKey, email);

  /// Retrieves the stored email address, or null if not set.
  Future<String?> getEmail() => _readSecureString(_emailKey);

  /// Stores the user's birth year.
  Future<void> setBirthYear(int birthYear) =>
      _writeSecureString(_birthYearKey, birthYear.toString());

  /// Retrieves the stored birth year, or null if not set.
  Future<int?> getBirthYear() async {
    final raw = await _readSecureString(_birthYearKey);
    return raw == null ? null : int.tryParse(raw);
  }

  /// Stores the user's gender.
  Future<void> setGender(String gender) =>
      _writeSecureString(_genderKey, gender);

  /// Retrieves the stored gender, or null if not set.
  Future<String?> getGender() => _readSecureString(_genderKey);

  /// Stores the user's nationality.
  Future<void> setNationality(String nationality) =>
      _writeSecureString(_nationalityKey, nationality);

  /// Retrieves the stored nationality, or null if not set.
  Future<String?> getNationality() => _readSecureString(_nationalityKey);

  /// Stores the user's region.
  Future<void> setRegion(String region) =>
      _writeSecureString(_regionKey, region);

  /// Retrieves the stored region, or null if not set.
  Future<String?> getRegion() => _readSecureString(_regionKey);

  /// Publishes a rotated pair with one secure write, then updates the
  /// individual keys. Readers prefer the pair, so they never observe a mixed
  /// generation.
  Future<void> setTokenPair(AuthResponse response) async {
    await _writeTokenPair(response.accessToken, response.refreshToken);
    await _writeSecureString(_accessTokenKey, response.accessToken);
    await _writeSecureString(_refreshTokenKey, response.refreshToken);
  }

  /// Stores [response] only when [expectedRefreshToken] is still current.
  /// The comparison and write are serialized across all storage instances.
  Future<bool> setTokenPairIfRefreshTokenCurrent(
    AuthResponse response,
    String expectedRefreshToken,
  ) {
    return _synchronizedMutation(() async {
      if (await getRefreshToken() != expectedRefreshToken) return false;
      await setTokenPair(response);
      return true;
    });
  }

  /// Clears the session only when the expected refresh token is still current.
  Future<bool> clearAllIfRefreshTokenCurrent(String? expectedRefreshToken) {
    return _synchronizedMutation(() async {
      if (await getRefreshToken() != expectedRefreshToken) return false;
      await clearAll();
      return true;
    });
  }

  /// Clears the session only when the expected access token is still current.
  Future<bool> clearAllIfAccessTokenCurrent(String? expectedAccessToken) {
    return _synchronizedMutation(() async {
      if (await getAccessToken() != expectedAccessToken) return false;
      await clearAll();
      return true;
    });
  }

  /// Stores the role snapshot from the current access token.
  Future<void> setRole(UserRole role) async {
    await _writeSecureString(_roleKey, role.wireName);
    // A legacy cached profile must not survive as a second source of auth state.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyAdminKey);
  }

  /// Retrieves a valid stored role, or `null` for missing/legacy/unknown data.
  Future<UserRole?> getRole() async {
    final raw = await _readSecureString(_roleKey);
    final role = UserRole.tryParse(raw);
    if (role == null) {
      if (raw != null) await _secure.delete(key: _roleKey);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_roleKey);
      await prefs.remove(_legacyAdminKey);
    }
    return role;
  }

  /// Stores the active-state snapshot from the current access token.
  Future<void> setIsActive(bool isActive) =>
      _writeSecureString(_isActiveKey, isActive.toString());

  /// Retrieves the stored active-state snapshot, if one is available.
  Future<bool?> getIsActive() async {
    return switch (await _readSecureString(_isActiveKey)) {
      'true' => true,
      'false' => false,
      _ => null,
    };
  }

  /// Stores both role and active-state claims from a decoded access token.
  Future<void> setAccessTokenClaims(AccessTokenClaims claims) async {
    await setRole(claims.role);
    await setIsActive(claims.isActive);
  }

  /// Stores the available categories as a mapping of category id to name.
  Future<void> setCategories(Map<int, String> categories) async {
    final prefs = await SharedPreferences.getInstance();
    // JSON requires string keys, so convert int keys to strings
    final stringKeyMap = categories.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    await prefs.setString(_categoriesKey, jsonEncode(stringKeyMap));
  }

  /// Retrieves the stored category mapping (category id -> name), or an empty
  /// map if none has been stored yet.
  Future<Map<int, String>> getCategories() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_categoriesKey);
    if (raw == null || raw.isEmpty) {
      return <int, String>{};
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <int, String>{};
      for (final entry in decoded.entries) {
        final key = int.tryParse(entry.key);
        final value = entry.value;
        if (key != null && value is String) {
          result[key] = value;
        }
      }
      return result;
    } catch (_) {
      return <int, String>{};
    }
  }

  /// Clears all stored authentication data from the secure store and
  /// SharedPreferences.
  Future<void> clearAll() async {
    await _ensureMigrated();
    try {
      await _secure.deleteAll();
    } catch (_) {
      // A secure store failure must not prevent the local logout: the
      // SharedPreferences copies are still removed below.
    }
    final prefs = await SharedPreferences.getInstance();
    for (final key in _secureKeys) {
      await prefs.remove(key);
    }
    await prefs.remove(_legacyAdminKey);
    await prefs.remove(_categoriesKey);
  }

  /// Checks if both tokens are present.
  Future<bool> hasTokens() async {
    final accessToken = await getAccessToken();
    final refreshToken = await getRefreshToken();
    return accessToken != null && refreshToken != null;
  }
}
