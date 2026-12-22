import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:vote/models/auth_models.dart';
import 'package:vote/models/special_category.dart';
import 'package:vote/services/admin_service.dart';
import 'package:vote/services/auth_middleware.dart';

/// A recorded request captured by [_CapturingAuthMiddleware].
class _CapturedRequest {
  final String method;
  final String url;
  final Object? body;

  const _CapturedRequest(this.method, this.url, this.body);

  /// The JSON-decoded [body], or an empty map when no body was sent.
  Map<String, dynamic> get jsonBody => body is String
      ? jsonDecode(body as String) as Map<String, dynamic>
      : <String, dynamic>{};
}

/// [AuthMiddleware] double that records requests and answers with a canned
/// response, so the service layer can be tested without real HTTP.
class _CapturingAuthMiddleware extends AuthMiddleware {
  _CapturingAuthMiddleware({this.statusCode = 200, dynamic responseBody})
    : _responseBody = responseBody ?? _minimalSubmission;

  /// Minimal payload every endpoint of the service can decode; individual
  /// tests override it when they inspect the parsed result.
  static const Map<String, dynamic> _minimalSubmission = {
    'id': 1,
    'text': 'Question?',
    'category_id': 1,
  };

  final List<_CapturedRequest> requests = [];
  int statusCode;
  final dynamic _responseBody;

  dynamic get responseBody => _responseBody;

  @override
  Future<http.Response> get(String url, {Map<String, String>? headers}) async {
    requests.add(_CapturedRequest('GET', url, null));
    return http.Response(jsonEncode(responseBody), statusCode);
  }

  @override
  Future<http.Response> post(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    requests.add(_CapturedRequest('POST', url, body));
    return http.Response(jsonEncode(responseBody), statusCode);
  }

  @override
  Future<http.Response> delete(
    String url, {
    Map<String, String>? headers,
  }) async {
    requests.add(_CapturedRequest('DELETE', url, null));
    return http.Response(jsonEncode(responseBody), statusCode);
  }

  @override
  Future<http.Response> patch(
    String url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    requests.add(_CapturedRequest('PATCH', url, body));
    return http.Response(jsonEncode(responseBody), statusCode);
  }
}

const _approvedSubmission = <String, dynamic>{
  'id': 5,
  'text': 'Question?',
  'category_id': 1,
  'language': 'en',
  'min_age': 18,
  'created_at': '2026-08-24T10:00:00Z',
  'special_category': 'health',
  'submission_status': 'approved',
};

const _testUser = <String, dynamic>{
  'id': 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
  'username': 'testuser',
  'email': 'test@example.com',
  'birth_year': 1990,
  'gender': 'f',
  'nationality': 'US',
  'role': 'user',
  'is_active': true,
};

const _testAdminUserListItem = <String, dynamic>{
  'id': 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
  'username': 'testuser',
  'role': 'user',
  'is_active': true,
};

const _testSubmission = <String, dynamic>{
  'id': 1,
  'text': 'Test question?',
  'category_id': 2,
  'language': 'en',
  'min_age': 0,
  'created_at': '2026-08-24T10:00:00Z',
  'special_category': 'none',
  'submission_status': 'pending',
};

void main() {
  group('AdminService.approveQuestion', () {
    test('sends min_age and the special_category label in the body', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: _approvedSubmission,
      );
      final service = AdminService(authMiddleware: middleware);

      await service.approveQuestion(
        5,
        minAge: 18,
        specialCategory: SpecialCategory.health,
      );

      expect(middleware.requests, hasLength(1));
      final request = middleware.requests.single;
      expect(request.url, endsWith('/admin/questions/5/approve'));
      expect(request.jsonBody, {'min_age': 18, 'special_category': 'health'});
    });

    test('sends the completed category and answer options', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: _approvedSubmission,
      );
      final service = AdminService(authMiddleware: middleware);

      await service.approveQuestion(
        5,
        categoryId: 3,
        answerOptions: ['Yes', 'No'],
      );

      expect(middleware.requests.single.jsonBody, {
        'category_id': 3,
        'answer_options': ['Yes', 'No'],
      });
    });

    test('omits answer options when none are completed', () async {
      final middleware = _CapturingAuthMiddleware();
      final service = AdminService(authMiddleware: middleware);

      await service.approveQuestion(5, categoryId: 2);

      expect(middleware.requests.single.jsonBody, {'category_id': 2});
    });

    test('sends an empty body when no overrides are given', () async {
      final middleware = _CapturingAuthMiddleware();
      final service = AdminService(authMiddleware: middleware);

      await service.approveQuestion(5);

      // The backend treats an empty object as "use the defaults"
      // (min_age = 0, special_category = 'none').
      expect(middleware.requests.single.jsonBody, isEmpty);
    });

    test('encodes every category label verbatim', () async {
      for (final category in SpecialCategory.values) {
        final middleware = _CapturingAuthMiddleware();
        final service = AdminService(authMiddleware: middleware);

        await service.approveQuestion(1, specialCategory: category);

        expect(
          middleware.requests.single.jsonBody['special_category'],
          category.label,
          reason: '${category.name} should send its database label',
        );
      }
    });

    test('parses the approved submission from the response', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: _approvedSubmission,
      );
      final service = AdminService(authMiddleware: middleware);

      final submission = await service.approveQuestion(5, minAge: 18);

      expect(submission.id, 5);
      expect(submission.isApproved, isTrue);
      expect(submission.minAge, 18);
    });
  });

  group('AdminService.rejectQuestion', () {
    test('posts to the reject endpoint without a body', () async {
      final middleware = _CapturingAuthMiddleware();
      final service = AdminService(authMiddleware: middleware);

      await service.rejectQuestion(7);

      final request = middleware.requests.single;
      expect(request.url, endsWith('/admin/questions/7/reject'));
      // Rejection must not carry approval settings.
      expect(request.body, isNull);
    });
  });

  group('AdminService.getSubmissions', () {
    test('returns list of submissions on 200', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: [_testSubmission, _approvedSubmission],
      );
      final service = AdminService(authMiddleware: middleware);

      final submissions = await service.getSubmissions();

      expect(submissions, hasLength(2));
      expect(submissions[0].id, 1);
      expect(submissions[0].text, 'Test question?');
      expect(submissions[1].id, 5);
      expect(submissions[1].isApproved, isTrue);
      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'GET');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/questions/submissions'),
      );
    });

    test('returns empty list when no submissions', () async {
      final middleware = _CapturingAuthMiddleware(responseBody: []);
      final service = AdminService(authMiddleware: middleware);

      final submissions = await service.getSubmissions();

      expect(submissions, isEmpty);
    });

    test('throws AdminException on 401', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 401,
        responseBody: {'error': 'Unauthorized'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getSubmissions(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('preserves AdminException status on 403', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 403,
        responseBody: {'error': 'Forbidden'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getSubmissions(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });

    test('throws AdminException with parsed error on other errors', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 500,
        responseBody: {'error': 'Internal server error'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getSubmissions(),
        throwsA(
          isA<AdminException>()
              .having((e) => e.message, 'message', 'Internal server error')
              .having((e) => e.statusCode, 'statusCode', 500),
        ),
      );
    });
  });

  group('AdminService.getUsers', () {
    test('parses the limited AdminUserListItem fields on 200', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: [
          _testAdminUserListItem,
          {
            ..._testAdminUserListItem,
            'id': '2',
            'username': 'user2',
            'role': 'question_admin',
            'is_active': false,
          },
        ],
      );
      final service = AdminService(authMiddleware: middleware);

      final users = await service.getUsers();

      expect(users, hasLength(2));
      expect(users[0].id, _testAdminUserListItem['id']);
      expect(users[0].username, 'testuser');
      expect(users[0].role, UserRole.user);
      expect(users[0].isActive, isTrue);
      expect(users[1].id, '2');
      expect(users[1].username, 'user2');
      expect(users[1].role, UserRole.questionAdmin);
      expect(users[1].isActive, isFalse);
      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'GET');
      expect(middleware.requests.single.url, endsWith('/admin/users'));
    });

    test('throws AdminException on 401', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 401,
        responseBody: {'error': 'Unauthorized'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getUsers(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('preserves AdminException status on 403', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 403,
        responseBody: {'error': 'Forbidden'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getUsers(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });

  group('AdminService.getUser', () {
    test('returns user on 200', () async {
      final middleware = _CapturingAuthMiddleware(responseBody: _testUser);
      final service = AdminService(authMiddleware: middleware);

      final user = await service.getUser(
        'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
      );

      expect(user.username, 'testuser');
      expect(user.email, 'test@example.com');
      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'GET');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/users/a1b2c3d4-e5f6-7890-abcd-ef1234567890'),
      );
    });

    test('throws AdminException on 401', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 401,
        responseBody: {'error': 'Unauthorized'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getUser('some-id'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getUser('nonexistent'),
        throwsA(
          isA<AdminException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'Not found'),
        ),
      );
    });
  });

  group('AdminService.activateUser', () {
    test('posts to activate endpoint and returns updated user', () async {
      final activatedUser = {..._testUser, 'is_active': true};
      final middleware = _CapturingAuthMiddleware(responseBody: activatedUser);
      final service = AdminService(authMiddleware: middleware);

      final user = await service.activateUser('user-id');

      expect(user.isActive, isTrue);
      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'POST');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/users/user-id/active'),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.activateUser('nonexistent'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService.deactivateUser', () {
    test('posts to deactivate endpoint and returns updated user', () async {
      final deactivatedUser = {..._testUser, 'is_active': false};
      final middleware = _CapturingAuthMiddleware(
        responseBody: deactivatedUser,
      );
      final service = AdminService(authMiddleware: middleware);

      final user = await service.deactivateUser('user-id');

      expect(user.isActive, isFalse);
      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'POST');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/users/user-id/inactive'),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.deactivateUser('nonexistent'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService.promoteToQuestionAdmin', () {
    test('posts without a body and parses the promotion response', () async {
      const userId = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890';
      final middleware = _CapturingAuthMiddleware(
        responseBody: <String, dynamic>{
          'id': userId,
          'username': 'testuser',
          'role': 'question_admin',
          'message': 'User promoted to question admin',
        },
      );
      final service = AdminService(authMiddleware: middleware);

      final promotion = await service.promoteToQuestionAdmin(userId);

      final request = middleware.requests.single;
      expect(request.method, 'POST');
      expect(request.url, endsWith('/admin/users/$userId/question-admin'));
      expect(request.body, isNull);
      expect(promotion.id, userId);
      expect(promotion.username, 'testuser');
      expect(promotion.role, UserRole.questionAdmin);
      expect(promotion.message, 'User promoted to question admin');
    });

    test('preserves AdminException status on 403', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 403,
        responseBody: {'error': 'Super admin role required'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.promoteToQuestionAdmin('user-id'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });

    test('reports an unknown target as 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'User not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.promoteToQuestionAdmin('missing-user'),
        throwsA(
          isA<AdminException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'Not found'),
        ),
      );
    });

    test('preserves a super-admin target conflict as 409', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 409,
        responseBody: {'error': 'Super admins cannot be changed'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.promoteToQuestionAdmin('super-admin-id'),
        throwsA(
          isA<AdminException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having(
                (e) => e.message,
                'message',
                'Super admins cannot be changed',
              ),
        ),
      );
    });
  });

  group('AdminService.deleteQuestion', () {
    test('posts to delete endpoint on success (200)', () async {
      final middleware = _CapturingAuthMiddleware(statusCode: 200);
      final service = AdminService(authMiddleware: middleware);

      await service.deleteQuestion(42);

      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'POST');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/questions/42/delete'),
      );
    });

    test('posts to delete endpoint on success (204)', () async {
      final middleware = _CapturingAuthMiddleware(statusCode: 204);
      final service = AdminService(authMiddleware: middleware);

      await service.deleteQuestion(42);

      expect(middleware.requests, hasLength(1));
    });

    test('throws AdminException on 401', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 401,
        responseBody: {'error': 'Unauthorized'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.deleteQuestion(1),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.deleteQuestion(1),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService.changeQuestionText', () {
    test('patches to change endpoint with new text on success', () async {
      final middleware = _CapturingAuthMiddleware(statusCode: 200);
      final service = AdminService(authMiddleware: middleware);

      await service.changeQuestionText(42, 'New question text?');

      expect(middleware.requests, hasLength(1));
      expect(middleware.requests.single.method, 'PATCH');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/questions/42/change'),
      );
      expect(middleware.requests.single.jsonBody, {
        'text': 'New question text?',
      });
    });

    test('throws AdminException on 400 with error message', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 400,
        responseBody: {'error': 'Question text too short'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.changeQuestionText(1, 'Short'),
        throwsA(
          isA<AdminException>()
              .having((e) => e.message, 'message', 'Question text too short')
              .having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });

    test('throws AdminException on 401', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 401,
        responseBody: {'error': 'Unauthorized'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.changeQuestionText(1, 'New text'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.changeQuestionText(1, 'New text'),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService error handling', () {
    test('surfaces backend validation errors on 400', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 400,
        responseBody: {'error': 'Unknown value for field \'special_category\''},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.approveQuestion(5, specialCategory: SpecialCategory.none),
        throwsA(
          isA<AdminException>()
              .having(
                (e) => e.message,
                'message',
                "Unknown value for field 'special_category'",
              )
              .having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });
  });

  group('AdminService.getAnswerSubmissions', () {
    test('returns the review queue on 200', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: [_testAnswerSubmission],
      );
      final service = AdminService(authMiddleware: middleware);

      final submissions = await service.getAnswerSubmissions();

      expect(submissions, hasLength(1));
      expect(submissions.single.id, 12);
      expect(submissions.single.text, 'Team C');
      expect(middleware.requests.single.method, 'GET');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/answer-submissions'),
      );
    });

    test('passes the status filter as a query parameter', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: [_testAnswerSubmission],
      );
      final service = AdminService(authMiddleware: middleware);

      await service.getAnswerSubmissions(status: 'pending');

      expect(
        middleware.requests.single.url,
        allOf(
          contains('/admin/answer-submissions'),
          endsWith('status=pending'),
        ),
      );
    });

    test('preserves AdminException status on 403', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 403,
        responseBody: {'error': 'Admin privileges required'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getAnswerSubmissions(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });

  group('AdminService.approveAnswerSubmission', () {
    test('posts to the approve endpoint and parses the result', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: _approvedAnswerSubmission,
      );
      final service = AdminService(authMiddleware: middleware);

      final submission = await service.approveAnswerSubmission(12);

      expect(middleware.requests.single.method, 'POST');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/answer-submissions/12/approve'),
      );
      expect(submission.submissionStatus, 'approved');
      expect(submission.reviewedBy, isNotNull);
    });

    test('throws AdminException on 409 (already reviewed)', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 409,
        responseBody: {'error': 'the submission has already been reviewed'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.approveAnswerSubmission(12),
        throwsA(
          isA<AdminException>()
              .having(
                (e) => e.message,
                'message',
                'the submission has already been reviewed',
              )
              .having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
    });

    test('throws AdminException on 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: {'error': 'Not found'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.approveAnswerSubmission(999),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService.rejectAnswerSubmission', () {
    test('posts to the reject endpoint and parses the result', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: _rejectedAnswerSubmission,
      );
      final service = AdminService(authMiddleware: middleware);

      final submission = await service.rejectAnswerSubmission(12);

      expect(middleware.requests.single.method, 'POST');
      expect(
        middleware.requests.single.url,
        endsWith('/admin/answer-submissions/12/reject'),
      );
      expect(submission.submissionStatus, 'rejected');
    });
  });

  group('AdminService.getMaintenanceWindows', () {
    test('lists the upcoming windows and parses them', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: <dynamic>[jsonDecode(_windowJson(id: 4))],
      );
      final service = AdminService(authMiddleware: middleware);

      final windows = await service.getMaintenanceWindows();

      final request = middleware.requests.single;
      expect(request.method, 'GET');
      expect(request.url, endsWith('/admin/maintenance'));
      expect(Uri.parse(request.url).queryParameters, isEmpty);
      expect(windows.single.id, 4);
      expect(windows.single.startsAt, DateTime.parse('2999-01-01T10:00:00Z'));
      expect(windows.single.endsAt, DateTime.parse('2999-01-01T10:30:00Z'));
    });

    test('asks for the history when include_past is set', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: const <dynamic>[],
      );
      final service = AdminService(authMiddleware: middleware);

      await service.getMaintenanceWindows(includePast: true);

      expect(
        Uri.parse(middleware.requests.single.url).queryParameters,
        <String, String>{'include_past': 'true'},
      );
    });

    test(
      'drops malformed entries instead of failing the whole answer',
      () async {
        final middleware = _CapturingAuthMiddleware(
          responseBody: <dynamic>[
            jsonDecode(_windowJson(id: 1)),
            <String, dynamic>{'id': 2},
          ],
        );
        final service = AdminService(authMiddleware: middleware);

        final windows = await service.getMaintenanceWindows();

        expect(windows.map((w) => w.id), <int>[1]);
      },
    );

    test('preserves a forbidden answer as 403', () async {
      final middleware = _CapturingAuthMiddleware(statusCode: 403);
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getMaintenanceWindows(),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });

    test('surfaces the backend error message', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 500,
        responseBody: <String, dynamic>{'error': 'boom'},
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.getMaintenanceWindows(),
        throwsA(
          isA<AdminException>()
              .having((e) => e.message, 'message', 'boom')
              .having((e) => e.statusCode, 'statusCode', 500),
        ),
      );
    });
  });

  group('AdminService.createMaintenanceWindow', () {
    test('posts the period as RFC 3339 in UTC', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 201,
        responseBody: jsonDecode(_windowJson(id: 6)),
      );
      final service = AdminService(authMiddleware: middleware);
      // A local timestamp, so the conversion to UTC is actually exercised.
      final DateTime startsAt = DateTime(2026, 3, 3, 10);
      final DateTime endsAt = DateTime(2026, 3, 3, 10, 30);

      final window = await service.createMaintenanceWindow(
        startsAt: startsAt,
        endsAt: endsAt,
      );

      final request = middleware.requests.single;
      expect(request.method, 'POST');
      expect(request.url, endsWith('/admin/maintenance'));
      final Map<String, dynamic> body = request.jsonBody;
      expect(body['starts_at'], endsWith('Z'));
      expect(
        DateTime.parse(body['starts_at'] as String).microsecondsSinceEpoch,
        startsAt.microsecondsSinceEpoch,
      );
      expect(
        DateTime.parse(body['ends_at'] as String).microsecondsSinceEpoch,
        endsAt.microsecondsSinceEpoch,
      );
      expect(window.id, 6);
    });

    test('surfaces the overlap the backend rejects with 409', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 409,
        responseBody: <String, dynamic>{
          'error': 'an active maintenance window already covers this period',
        },
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.createMaintenanceWindow(
          startsAt: DateTime.utc(2026, 3, 3, 10),
          endsAt: DateTime.utc(2026, 3, 3, 11),
        ),
        throwsA(
          isA<AdminException>()
              .having(
                (e) => e.message,
                'message',
                'an active maintenance window already covers this period',
              )
              .having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
    });

    test('surfaces an inverted period the backend rejects with 400', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 400,
        responseBody: <String, dynamic>{
          'error': 'ends_at must be after starts_at',
        },
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.createMaintenanceWindow(
          startsAt: DateTime.utc(2026, 3, 3, 11),
          endsAt: DateTime.utc(2026, 3, 3, 10),
        ),
        throwsA(
          isA<AdminException>()
              .having(
                (e) => e.message,
                'message',
                'ends_at must be after starts_at',
              )
              .having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });
  });

  group('AdminService.updateMaintenanceWindow', () {
    test('patches the window with the corrected period', () async {
      final middleware = _CapturingAuthMiddleware(
        responseBody: jsonDecode(_windowJson(id: 4)),
      );
      final service = AdminService(authMiddleware: middleware);
      final DateTime startsAt = DateTime.utc(2026, 3, 3, 12);

      final window = await service.updateMaintenanceWindow(
        4,
        startsAt: startsAt,
        endsAt: startsAt.add(const Duration(minutes: 45)),
      );

      final request = middleware.requests.single;
      expect(request.method, 'PATCH');
      expect(request.url, endsWith('/admin/maintenance/4'));
      expect(request.jsonBody['starts_at'], '2026-03-03T12:00:00.000Z');
      expect(request.jsonBody['ends_at'], '2026-03-03T12:45:00.000Z');
      expect(window.id, 4);
    });

    test('reports a window that does not exist as 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: <String, dynamic>{
          'error': 'Maintenance window not found',
        },
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.updateMaintenanceWindow(
          99,
          startsAt: DateTime.utc(2026, 3, 3, 12),
          endsAt: DateTime.utc(2026, 3, 3, 13),
        ),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });

  group('AdminService.cancelMaintenanceWindow', () {
    test('deletes the window', () async {
      final middleware = _CapturingAuthMiddleware(statusCode: 204);
      final service = AdminService(authMiddleware: middleware);

      await service.cancelMaintenanceWindow(4);

      final request = middleware.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url, endsWith('/admin/maintenance/4'));
    });

    test('reports an already cancelled window as 404', () async {
      final middleware = _CapturingAuthMiddleware(
        statusCode: 404,
        responseBody: <String, dynamic>{
          'error': 'Maintenance window not found',
        },
      );
      final service = AdminService(authMiddleware: middleware);

      await expectLater(
        service.cancelMaintenanceWindow(4),
        throwsA(
          isA<AdminException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });
  });
}

const _testAnswerSubmission = <String, dynamic>{
  'id': 12,
  'question_id': 7,
  'question_text': 'Who is going to win?',
  'text': 'Team C',
  'language': 'en',
  'submission_status': 'pending',
  'created_at': '2026-08-24T10:00:00Z',
  'submitted_by': '6f1c0a2e-1111-2222-3333-444455556666',
  'reviewed_by': null,
  'reviewed_at': null,
};

const _approvedAnswerSubmission = <String, dynamic>{
  'id': 12,
  'question_id': 7,
  'question_text': 'Who is going to win?',
  'text': 'Team C',
  'language': 'en',
  'submission_status': 'approved',
  'created_at': '2026-08-24T10:00:00Z',
  'submitted_by': '6f1c0a2e-1111-2222-3333-444455556666',
  'reviewed_by': 'admin-uuid',
  'reviewed_at': '2026-08-24T11:00:00Z',
};

const _rejectedAnswerSubmission = <String, dynamic>{
  'id': 12,
  'question_id': 7,
  'question_text': 'Who is going to win?',
  'text': 'Team C',
  'language': 'en',
  'submission_status': 'rejected',
  'created_at': '2026-08-24T10:00:00Z',
  'submitted_by': '6f1c0a2e-1111-2222-3333-444455556666',
  'reviewed_by': 'admin-uuid',
  'reviewed_at': '2026-08-24T11:00:00Z',
};

/// One maintenance window as the admin endpoint renders it.
String _windowJson({int id = 4}) => jsonEncode({
  'id': id,
  'starts_at': '2999-01-01T10:00:00Z',
  'ends_at': '2999-01-01T10:30:00Z',
  'created_at': '2999-01-01T09:00:00Z',
  'updated_at': '2999-01-01T09:00:00Z',
});
