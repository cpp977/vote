import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';

class _TokenPair {
  const _TokenPair(this.accessToken, this.refreshToken);

  final String? accessToken;
  final String? refreshToken;
}

/// Service for persisting authentication tokens and user profile data locally.
class TokenStorage {
  static Future<void> _mutationTail = Future<void>.value();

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

  /// Stores the access token while preserving a consistent pair snapshot.
  Future<void> setAccessToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    final pair = _readTokenPair(prefs);
    final refreshToken =
        pair?.refreshToken ?? prefs.getString(_refreshTokenKey);
    await prefs.setString(_accessTokenKey, token);
    await _writeTokenPair(prefs, token, refreshToken);
  }

  /// Retrieves the stored access token, or null if not set.
  Future<String?> getAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    return _readTokenPair(prefs)?.accessToken ??
        prefs.getString(_accessTokenKey);
  }

  /// Stores the refresh token while preserving a consistent pair snapshot.
  Future<void> setRefreshToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    final pair = _readTokenPair(prefs);
    final accessToken = pair?.accessToken ?? prefs.getString(_accessTokenKey);
    await prefs.setString(_refreshTokenKey, token);
    await _writeTokenPair(prefs, accessToken, token);
  }

  /// Retrieves the stored refresh token, or null if not set.
  Future<String?> getRefreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    return _readTokenPair(prefs)?.refreshToken ??
        prefs.getString(_refreshTokenKey);
  }

  /// Stores the username of the logged-in user.
  Future<void> setUsername(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_usernameKey, username);
  }

  /// Retrieves the stored username, or null if not set.
  Future<String?> getUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  /// Stores the user's email address.
  Future<void> setEmail(String email) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_emailKey, email);
  }

  /// Retrieves the stored email address, or null if not set.
  Future<String?> getEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_emailKey);
  }

  /// Stores the user's birth year.
  Future<void> setBirthYear(int birthYear) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_birthYearKey, birthYear);
  }

  /// Retrieves the stored birth year, or null if not set.
  Future<int?> getBirthYear() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_birthYearKey);
  }

  /// Stores the user's gender.
  Future<void> setGender(String gender) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_genderKey, gender);
  }

  /// Retrieves the stored gender, or null if not set.
  Future<String?> getGender() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_genderKey);
  }

  /// Stores the user's nationality.
  Future<void> setNationality(String nationality) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nationalityKey, nationality);
  }

  /// Retrieves the stored nationality, or null if not set.
  Future<String?> getNationality() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_nationalityKey);
  }

  /// Stores the user's region.
  Future<void> setRegion(String region) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_regionKey, region);
  }

  /// Retrieves the stored region, or null if not set.
  Future<String?> getRegion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_regionKey);
  }

  /// Publishes a rotated pair with one write, then updates legacy individual
  /// keys. Readers prefer the pair, so they never observe a mixed generation.
  Future<void> setTokenPair(AuthResponse response) async {
    final prefs = await SharedPreferences.getInstance();
    await _writeTokenPair(prefs, response.accessToken, response.refreshToken);
    await prefs.setString(_accessTokenKey, response.accessToken);
    await prefs.setString(_refreshTokenKey, response.refreshToken);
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

  _TokenPair? _readTokenPair(SharedPreferences prefs) {
    final raw = prefs.getString(_tokenPairKey);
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

  Future<void> _writeTokenPair(
    SharedPreferences prefs,
    String? accessToken,
    String? refreshToken,
  ) async {
    await prefs.setString(
      _tokenPairKey,
      jsonEncode({'access_token': accessToken, 'refresh_token': refreshToken}),
    );
  }

  /// Stores the role snapshot from the current access token.
  Future<void> setRole(UserRole role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_roleKey, role.wireName);
    // A legacy cached profile must not survive as a second source of auth state.
    await prefs.remove(_legacyAdminKey);
  }

  /// Retrieves a valid stored role, or `null` for missing/legacy/unknown data.
  Future<UserRole?> getRole() async {
    final prefs = await SharedPreferences.getInstance();
    final role = UserRole.tryParse(prefs.getString(_roleKey));
    if (role == null) {
      await prefs.remove(_roleKey);
      await prefs.remove(_legacyAdminKey);
    }
    return role;
  }

  /// Stores the active-state snapshot from the current access token.
  Future<void> setIsActive(bool isActive) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_isActiveKey, isActive);
  }

  /// Retrieves the stored active-state snapshot, if one is available.
  Future<bool?> getIsActive() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_isActiveKey);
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

  /// Clears all stored authentication data.
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_refreshTokenKey);
    await prefs.remove(_tokenPairKey);
    await prefs.remove(_usernameKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_birthYearKey);
    await prefs.remove(_genderKey);
    await prefs.remove(_nationalityKey);
    await prefs.remove(_regionKey);
    await prefs.remove(_roleKey);
    await prefs.remove(_isActiveKey);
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
