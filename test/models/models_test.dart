import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vote/models/answer_stats.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/question.dart';
import 'package:vote/models/special_category.dart';
import 'package:vote/utils/constants.dart';

Map<String, dynamic> _accessTokenPayload() => <String, dynamic>{
  'sub': 'user-id',
  'username': 'testuser',
  'role': 'question_admin',
  'is_active': true,
  'type': 'access',
  'exp': 2000000000,
};

String _jwt(Map<String, dynamic> payload) {
  final header = base64Url.encode(
    utf8.encode(jsonEncode(<String, dynamic>{'alg': 'none', 'typ': 'JWT'})),
  );
  final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
  return '$header.$body.signature';
}

void main() {
  group('UserRole', () {
    test('uses and parses the exact backend role strings', () {
      expect(
        UserRole.values.map((role) => role.wireName),
        orderedEquals(<String>['user', 'question_admin', 'super_admin']),
      );
      expect(UserRole.tryParse('user'), UserRole.user);
      expect(UserRole.tryParse('question_admin'), UserRole.questionAdmin);
      expect(UserRole.tryParse('super_admin'), UserRole.superAdmin);
    });

    test('rejects missing, unknown, and non-string roles', () {
      for (final value in <Object?>[
        null,
        '',
        'admin',
        'Super_admin',
        'question-admin',
        true,
        1,
      ]) {
        expect(UserRole.tryParse(value), isNull, reason: 'value: $value');
      }
    });

    test('helpers grant only the documented administrative access', () {
      expect(canModerateQuestions(null), isFalse);
      expect(canModerateQuestions(UserRole.user), isFalse);
      expect(canModerateQuestions(UserRole.questionAdmin), isTrue);
      expect(canModerateQuestions(UserRole.superAdmin), isTrue);

      expect(isSuperAdmin(null), isFalse);
      expect(isSuperAdmin(UserRole.user), isFalse);
      expect(isSuperAdmin(UserRole.questionAdmin), isFalse);
      expect(isSuperAdmin(UserRole.superAdmin), isTrue);
    });
  });

  group('AccessTokenClaims', () {
    test('parses all required claims from JSON', () {
      final claims = AccessTokenClaims.tryFromJson(_accessTokenPayload());

      expect(claims, isNotNull);
      expect(claims?.sub, 'user-id');
      expect(claims?.username, 'testuser');
      expect(claims?.role, UserRole.questionAdmin);
      expect(claims?.isActive, isTrue);
      expect(claims?.type, 'access');
      expect(claims?.exp, 2000000000);
    });

    test('decodes a valid JWT payload', () {
      final claims = AccessTokenClaims.tryFromJwt(_jwt(_accessTokenPayload()));

      expect(claims, isNotNull);
      expect(claims?.role, UserRole.questionAdmin);
      expect(claims?.isActive, isTrue);
    });

    test('rejects malformed JWTs', () {
      for (final token in <String>[
        'not-a-jwt',
        'one.two',
        'one.%%%.three',
        'one.${base64Url.encode(utf8.encode('not json'))}.three',
      ]) {
        expect(AccessTokenClaims.tryFromJwt(token), isNull);
      }
    });

    test('rejects legacy and unknown-role JWTs', () {
      final legacyPayload = _accessTokenPayload()
        ..remove('role')
        ..['is_admin'] = true;
      final unknownRolePayload = _accessTokenPayload()
        ..['role'] = 'administrator';

      expect(AccessTokenClaims.tryFromJwt(_jwt(legacyPayload)), isNull);
      expect(AccessTokenClaims.tryFromJwt(_jwt(unknownRolePayload)), isNull);
    });

    test('rejects missing or malformed required claims', () {
      for (final key in <String>[
        'sub',
        'username',
        'role',
        'is_active',
        'type',
        'exp',
      ]) {
        final payload = _accessTokenPayload()..remove(key);
        expect(
          AccessTokenClaims.tryFromJson(payload),
          isNull,
          reason: 'missing $key',
        );
      }

      final wrongType = _accessTokenPayload()..['type'] = 'refresh';
      final wrongActive = _accessTokenPayload()..['is_active'] = 'true';
      final emptySubject = _accessTokenPayload()..['sub'] = '';
      expect(AccessTokenClaims.tryFromJson(wrongType), isNull);
      expect(AccessTokenClaims.tryFromJson(wrongActive), isNull);
      expect(AccessTokenClaims.tryFromJson(emptySubject), isNull);
    });

    test('expires at the exp boundary and afterwards', () {
      final claims = AccessTokenClaims.tryFromJson(_accessTokenPayload())!;
      final expiration = DateTime.fromMillisecondsSinceEpoch(
        claims.exp * 1000,
        isUtc: true,
      );

      expect(
        claims.isExpired(now: expiration.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(claims.isExpired(now: expiration), isTrue);
      expect(
        claims.isExpired(now: expiration.add(const Duration(seconds: 1))),
        isTrue,
      );
    });
  });

  group('User.fromJson', () {
    test('parses each exact backend role', () {
      for (final role in UserRole.values) {
        final user = User.fromJson(<String, dynamic>{
          'id': 'user-id',
          'username': 'testuser',
          'email': 'test@example.com',
          'role': role.wireName,
        });

        expect(user.role, role);
      }
    });

    test('fails closed for missing, unknown, and legacy roles', () {
      final base = <String, dynamic>{
        'id': 'user-id',
        'username': 'testuser',
        'email': 'test@example.com',
      };
      final profiles = <Map<String, dynamic>>[
        base,
        {...base, 'role': 'administrator'},
        {...base, 'is_admin': true},
      ];

      for (final profile in profiles) {
        final user = User.fromJson(profile);
        expect(user.role, isNull);
        expect(canModerateQuestions(user.role), isFalse);
        expect(isSuperAdmin(user.role), isFalse);
      }
    });
  });

  group('Question.fromJson', () {
    test('parses all fields when present', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'Is this a good question?',
        'category_id': 2,
        'category_name': 'General',
        'language': 'de',
      });

      expect(question.id, 1);
      expect(question.text, 'Is this a good question?');
      expect(question.categoryId, 2);
      expect(question.categoryName, 'General');
      expect(question.language, 'de');
    });

    test('parses special_category when present', () {
      final question = Question.fromJson({
        'id': 8,
        'text': 'Sensitive question',
        'category_id': 1,
        'category_name': 'Health',
        'language': 'en',
        'special_category': 'health',
      });

      expect(question.specialCategory, SpecialCategory.health);
    });

    test('falls back to none when special_category is missing', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'Regular question',
        'category_id': 1,
        'category_name': 'General',
        'language': 'en',
      });

      expect(question.specialCategory, SpecialCategory.none);
    });

    test('maps unknown special_category labels to none', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'Question with unknown category',
        'category_id': 1,
        'category_name': 'General',
        'language': 'en',
        'special_category': 'something_new',
      });

      expect(question.specialCategory, SpecialCategory.none);
    });

    test('falls back to uncategorizedFallback when category_name is null', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'No category question',
        'category_id': 0,
        'category_name': null,
        'language': 'en',
      });

      expect(question.categoryName, uncategorizedFallback);
    });

    test(
      'falls back to uncategorizedFallback when category_name is missing',
      () {
        final question = Question.fromJson({
          'id': 1,
          'text': 'Missing category question',
          'category_id': 0,
          'language': 'en',
        });

        expect(question.categoryName, uncategorizedFallback);
      },
    );

    test('falls back to en when language is null', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'No language question',
        'category_id': 1,
        'category_name': 'Test',
        'language': null,
      });

      expect(question.language, 'en');
    });

    test('falls back to en when language is missing', () {
      final question = Question.fromJson({
        'id': 1,
        'text': 'Missing language question',
        'category_id': 1,
        'category_name': 'Test',
      });

      expect(question.language, 'en');
    });
  });

  group('AnswerStats.fromJson', () {
    test('parses all fields including num-to-double percent', () {
      final stats = AnswerStats.fromJson({
        'answer_id': 5,
        'answer_text': 'Yes, absolutely',
        'count': 42,
        'percent': 75.5,
      });

      expect(stats.answerId, 5);
      expect(stats.answerText, 'Yes, absolutely');
      expect(stats.count, 42);
      expect(stats.percent, 75.5);
    });

    test('converts integer percent to double', () {
      final stats = AnswerStats.fromJson({
        'answer_id': 3,
        'answer_text': 'No way',
        'count': 10,
        'percent': 50,
      });

      expect(stats.percent, 50.0);
      expect(stats.percent, isA<double>());
    });

    test('handles zero count and percent', () {
      final stats = AnswerStats.fromJson({
        'answer_id': 1,
        'answer_text': 'Maybe',
        'count': 0,
        'percent': 0,
      });

      expect(stats.count, 0);
      expect(stats.percent, 0.0);
    });
  });

  group('RegisterRequest.toJson', () {
    test('includes all fields when all are provided', () {
      final request = RegisterRequest(
        username: 'alice',
        email: 'alice@example.com',
        password: 'secret123',
        birthYear: 1990,
        gender: 'f',
        nationality: 'US',
      );

      final json = request.toJson();

      expect(json['username'], 'alice');
      expect(json['email'], 'alice@example.com');
      expect(json['password'], 'secret123');
      expect(json['birth_year'], 1990);
      expect(json['gender'], 'f');
      expect(json['nationality'], 'US');
    });

    test('omits null optional fields from JSON', () {
      final request = RegisterRequest(
        username: 'bob',
        email: 'bob@example.com',
        password: 'secret456',
      );

      final json = request.toJson();

      expect(json.containsKey('birth_year'), isFalse);
      expect(json.containsKey('gender'), isFalse);
      expect(json.containsKey('nationality'), isFalse);
      expect(json.containsKey('role'), isFalse);
      expect(json.containsKey('is_admin'), isFalse);
      expect(json['username'], 'bob');
      expect(json['email'], 'bob@example.com');
      expect(json['password'], 'secret456');
    });

    test('includes zero birthYear (falsy but non-null) in JSON', () {
      final request = RegisterRequest(
        username: 'carol',
        email: 'carol@example.com',
        password: 'secret789',
        birthYear: 0,
      );

      final json = request.toJson();

      // birthYear of 0 is non-null so it is included
      expect(json.containsKey('birth_year'), isTrue);
      expect(json['birth_year'], 0);
    });
  });

  group('UpdateUserRequest.toJson', () {
    test('includes email when provided', () {
      final request = UpdateUserRequest(email: 'new@example.com');
      final json = request.toJson();

      expect(json['email'], 'new@example.com');
    });

    test('includes gender when provided', () {
      final request = UpdateUserRequest(email: 'new@example.com', gender: 'm');
      final json = request.toJson();

      expect(json['email'], 'new@example.com');
      expect(json['gender'], 'm');
    });

    test('includes password when provided', () {
      final request = UpdateUserRequest(
        email: 'new@example.com',
        password: 'newpass123',
      );
      final json = request.toJson();

      expect(json['email'], 'new@example.com');
      expect(json['password'], 'newpass123');
    });

    test('omits null gender and password from JSON', () {
      final request = UpdateUserRequest(email: 'new@example.com');
      final json = request.toJson();

      expect(json.containsKey('gender'), isFalse);
      expect(json.containsKey('password'), isFalse);
      expect(json.containsKey('role'), isFalse);
      expect(json.containsKey('is_admin'), isFalse);
      expect(json['email'], 'new@example.com');
    });
  });

  group('AuthError', () {
    test('toString includes code and detail when present', () {
      final error = AuthError('loginFailed', 'Invalid credentials');
      expect(error.toString(), 'AuthError(loginFailed: Invalid credentials)');
    });

    test('toString includes code but not detail when detail is null', () {
      final error = AuthError('registrationFailed');
      expect(error.toString(), 'AuthError(registrationFailed)');
    });
  });
}
