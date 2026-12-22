/// Authentication-related data models for the Vote backend.
library;

import 'dart:convert';

/// The three roles issued by the backend.
///
/// Parsing is deliberately fail-closed: a missing, malformed, or unknown role
/// returns `null` and must never be treated as an administrative role.
enum UserRole {
  user('user'),
  questionAdmin('question_admin'),
  superAdmin('super_admin');

  const UserRole(this.wireName);

  /// The exact string used by backend JSON and JWT claims.
  final String wireName;

  static UserRole? tryParse(Object? value) {
    if (value is! String) return null;
    for (final role in UserRole.values) {
      if (role.wireName == value) return role;
    }
    return null;
  }
}

/// Whether [role] may access question and answer-submission moderation.
bool canModerateQuestions(UserRole? role) =>
    role == UserRole.questionAdmin || role == UserRole.superAdmin;

/// Whether [role] may access user and maintenance administration.
bool isSuperAdmin(UserRole? role) => role == UserRole.superAdmin;

/// Claims in a backend access token that are relevant to frontend state.
///
/// JWT decoding is used only for navigation and session restoration. Backend
/// responses remain the authorization authority.
class AccessTokenClaims {
  final String sub;
  final String username;
  final UserRole role;
  final bool isActive;
  final String type;
  final int exp;

  const AccessTokenClaims({
    required this.sub,
    required this.username,
    required this.role,
    required this.isActive,
    required this.type,
    required this.exp,
  });

  /// Decodes a JWT payload, returning `null` for malformed or legacy tokens.
  static AccessTokenClaims? tryFromJwt(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map<String, dynamic>) return null;
      return tryFromJson(payload);
    } catch (_) {
      return null;
    }
  }

  /// Builds claims only when every required claim has a valid type and value.
  static AccessTokenClaims? tryFromJson(Map<String, dynamic> json) {
    final sub = json['sub'];
    final username = json['username'];
    final role = UserRole.tryParse(json['role']);
    final isActive = json['is_active'];
    final type = json['type'];
    final exp = json['exp'];
    if (sub is! String ||
        sub.isEmpty ||
        username is! String ||
        username.isEmpty ||
        role == null ||
        isActive is! bool ||
        type != 'access' ||
        exp is! num) {
      return null;
    }
    return AccessTokenClaims(
      sub: sub,
      username: username,
      role: role,
      isActive: isActive,
      type: type,
      exp: exp.toInt(),
    );
  }

  /// Whether this access token has expired at [now].
  bool isExpired({DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    final expiration = DateTime.fromMillisecondsSinceEpoch(
      exp * 1000,
      isUtc: true,
    );
    return !expiration.isAfter(currentTime);
  }
}

/// Country model returned by the `GET /countries` endpoint.
class Country {
  final String code;
  final String name;

  const Country({required this.code, required this.name});

  factory Country.fromJson(Map<String, dynamic> json) {
    return Country(
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
    );
  }
}

/// Region model returned by the `GET /regions` endpoint.
class Region {
  final String code;
  final String name;
  final String countryCode;

  const Region({
    required this.code,
    required this.name,
    required this.countryCode,
  });

  factory Region.fromJson(Map<String, dynamic> json) {
    return Region(
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      countryCode: json['country_code'] as String? ?? '',
    );
  }
}

/// Structured authentication error exposed to the UI so it can be localized.
///
/// [code] selects the localized message template (e.g. `loginFailed`),
/// while [detail] carries the underlying, often server-provided, text that
/// is inserted into the template at display time.
class AuthError {
  final String code;
  final String? detail;

  const AuthError(this.code, [this.detail]);

  @override
  String toString() => 'AuthError($code${detail != null ? ': $detail' : ''})';
}

/// Request body for user registration.
class RegisterRequest {
  final String username;
  final String email;
  final String password;
  final int? birthYear;
  final String? gender;
  final String? nationality;
  final String? region;

  const RegisterRequest({
    required this.username,
    required this.email,
    required this.password,
    this.birthYear,
    this.gender,
    this.nationality,
    this.region,
  });

  Map<String, dynamic> toJson() => {
    'username': username,
    'email': email,
    'password': password,
    if (birthYear != null) 'birth_year': birthYear,
    if (gender != null) 'gender': gender,
    if (nationality != null) 'nationality': nationality,
    if (region != null) 'region': region,
  };
}

/// Request body for user login.
class LoginRequest {
  final String username;
  final String password;

  const LoginRequest({required this.username, required this.password});

  Map<String, dynamic> toJson() => {'username': username, 'password': password};
}

/// Request body for the forgot-password endpoint.
///
/// The backend always returns the same generic response regardless of
/// whether the email exists, preventing user enumeration.
class ForgotPasswordRequest {
  final String email;

  const ForgotPasswordRequest({required this.email});

  Map<String, dynamic> toJson() => {'email': email};
}

/// Response from the forgot-password endpoint.
///
/// The message is intentionally generic — it does not reveal whether the
/// email belongs to an account in the system.
class ForgotPasswordResponse {
  final String message;

  const ForgotPasswordResponse({required this.message});

  factory ForgotPasswordResponse.fromJson(Map<String, dynamic> json) {
    return ForgotPasswordResponse(message: json['message'] as String? ?? '');
  }
}

/// Request body for the reset-password endpoint.
///
/// [token] is the raw (un-hashed) token received from the email link.
/// [password] is the user's new password (minimum 8 characters per backend).
class ResetPasswordRequest {
  final String token;
  final String password;

  const ResetPasswordRequest({required this.token, required this.password});

  Map<String, dynamic> toJson() => {'token': token, 'password': password};
}

/// Response from login/refresh endpoints containing JWT tokens.
class AuthResponse {
  final String accessToken;
  final String refreshToken;

  const AuthResponse({required this.accessToken, required this.refreshToken});

  factory AuthResponse.fromJson(Map<String, dynamic> json) {
    return AuthResponse(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
    );
  }
}

/// Request body for refreshing tokens.
class RefreshRequest {
  final String refreshToken;

  const RefreshRequest({required this.refreshToken});

  Map<String, dynamic> toJson() => {'refresh_token': refreshToken};
}

/// Request body for logout.
class LogoutRequest {
  final String refreshToken;

  const LogoutRequest({required this.refreshToken});

  Map<String, dynamic> toJson() => {'refresh_token': refreshToken};
}

/// Current or detailed user profile returned by registration, `/me`, and the
/// super-admin user-detail endpoint.
class User {
  final String id;
  final String username;
  final String email;
  final UserRole? role;
  final int? birthYear;
  final String? gender;
  final String? nationality;
  final String? region;
  final bool isActive;
  final String? createdAt;
  final String? updatedAt;

  const User({
    required this.id,
    required this.username,
    required this.email,
    this.role,
    this.birthYear,
    this.gender,
    this.nationality,
    this.region,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      role: UserRole.tryParse(json['role']),
      birthYear: json['birth_year'] as int?,
      gender: json['gender'] as String?,
      nationality: json['nationality'] as String?,
      region: json['region'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] as String?,
      updatedAt: json['updated_at'] as String?,
    );
  }

  /// Creates a copy with the mutable administrative fields replaced.
  User copyWith({UserRole? role, bool? isActive}) {
    return User(
      id: id,
      username: username,
      email: email,
      role: role ?? this.role,
      birthYear: birthYear,
      gender: gender,
      nationality: nationality,
      region: region,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

/// The intentionally limited user shape returned by `GET /admin/users`.
///
/// Email addresses and other profile fields are fetched separately through
/// `GET /admin/users/{id}`.
class AdminUserListItem {
  final String id;
  final String username;
  final UserRole? role;
  final bool isActive;

  const AdminUserListItem({
    required this.id,
    required this.username,
    required this.role,
    required this.isActive,
  });

  factory AdminUserListItem.fromJson(Map<String, dynamic> json) {
    return AdminUserListItem(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      role: UserRole.tryParse(json['role']),
      isActive: json['is_active'] as bool? ?? false,
    );
  }

  factory AdminUserListItem.fromUser(User user) {
    return AdminUserListItem(
      id: user.id,
      username: user.username,
      role: user.role,
      isActive: user.isActive,
    );
  }

  AdminUserListItem copyWith({UserRole? role, bool? isActive}) {
    return AdminUserListItem(
      id: id,
      username: username,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
    );
  }
}

/// Success response from `POST /admin/users/{id}/question-admin`.
class AdminUserPromotion {
  final String id;
  final String username;
  final UserRole? role;
  final String message;

  const AdminUserPromotion({
    required this.id,
    required this.username,
    required this.role,
    required this.message,
  });

  factory AdminUserPromotion.fromJson(Map<String, dynamic> json) {
    return AdminUserPromotion(
      id: json['id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      role: UserRole.tryParse(json['role']),
      message: json['message'] as String? ?? '',
    );
  }
}

/// Request body for updating the authenticated user's own profile via
/// `PATCH`/`PUT` `/me`.
///
/// Only `email`, `gender`, `password`, `nationality` and `region` are
/// modifiable; `username` is the user's identity and is never sent.
/// Fields are omitted from the JSON when `null` so that only the changed
/// fields are transmitted (the backend accepts partial updates). To clear a
/// nullable field, explicitly pass `null`.
class UpdateUserRequest {
  final String email;
  final String? gender;
  final String? password;
  final String? nationality;
  final String? region;

  const UpdateUserRequest({
    required this.email,
    this.gender,
    this.password,
    this.nationality,
    this.region,
  });

  Map<String, dynamic> toJson() => {
    'email': email,
    if (gender != null) 'gender': gender,
    if (password != null) 'password': password,
    if (nationality != null) 'nationality': nationality,
    if (region != null) 'region': region,
  };
}

/// Generic error response from the API.
class ApiError {
  final String error;

  const ApiError({required this.error});

  factory ApiError.fromJson(Map<String, dynamic> json) {
    return ApiError(error: json['error'] as String? ?? 'Unknown error');
  }
}
