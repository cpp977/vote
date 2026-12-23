import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/controllers/question_cache_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/models/special_category.dart';
import 'package:vote/models/submission_models.dart';
import 'package:vote/pages/account_locked_page.dart';
import 'package:vote/pages/admin_submission_detail_page.dart';
import 'package:vote/pages/admin_submissions_page.dart';
import 'package:vote/pages/login_page.dart';
import 'package:vote/pages/not_authorized_page.dart';
import 'package:vote/services/admin_service.dart';

Submission _question({
  int id = 1,
  String text = 'Pending question',
  String status = 'pending',
  int? categoryId = 1,
  String createdAt = '',
  String? submittedBy,
}) {
  return Submission(
    id: id,
    text: text,
    categoryId: categoryId,
    language: 'en',
    minAge: 0,
    createdAt: createdAt,
    submissionStatus: status,
    submittedBy: submittedBy,
  );
}

AnswerSubmission _answer({
  int id = 11,
  String text = 'Pending answer',
  String status = 'pending',
  String questionText = 'Parent question',
  String createdAt = '',
  String? submittedBy,
}) {
  return AnswerSubmission(
    id: id,
    questionId: 1,
    questionText: questionText,
    text: text,
    language: 'en',
    submissionStatus: status,
    createdAt: createdAt,
    submittedBy: submittedBy,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('AdminSubmissionsPage', () {
    _testWidgets('filters the question queue by all, pending, and rejected', (
      tester,
      _,
    ) async {
      await _pumpPage(
        tester,
        questions: <Submission>[
          _question(id: 1, text: 'Pending question', status: 'pending'),
          _question(id: 2, text: 'Rejected question', status: 'rejected'),
        ],
      );

      expect(find.text('Pending question'), findsOneWidget);
      expect(find.text('Rejected question'), findsOneWidget);

      await _selectFilter(tester, 'Pending');
      expect(find.text('Pending question'), findsOneWidget);
      expect(find.text('Rejected question'), findsNothing);

      await _selectFilter(tester, 'Rejected');
      expect(find.text('Pending question'), findsNothing);
      expect(find.text('Rejected question'), findsOneWidget);

      await _selectFilter(tester, 'All reviews');
      expect(find.text('Pending question'), findsOneWidget);
      expect(find.text('Rejected question'), findsOneWidget);
    });

    _testWidgets('filters the answer queue by all, pending, and rejected', (
      tester,
      _,
    ) async {
      await _pumpPage(
        tester,
        initialTab: 1,
        answers: <AnswerSubmission>[
          _answer(id: 11, text: 'Pending answer', status: 'pending'),
          _answer(id: 12, text: 'Rejected answer', status: 'rejected'),
        ],
      );

      expect(find.text('Pending answer'), findsOneWidget);
      expect(find.text('Rejected answer'), findsOneWidget);

      await _selectFilter(tester, 'Pending');
      expect(find.text('Pending answer'), findsOneWidget);
      expect(find.text('Rejected answer'), findsNothing);

      await _selectFilter(tester, 'Rejected');
      expect(find.text('Pending answer'), findsNothing);
      expect(find.text('Rejected answer'), findsOneWidget);

      await _selectFilter(tester, 'All reviews');
      expect(find.text('Pending answer'), findsOneWidget);
      expect(find.text('Rejected answer'), findsOneWidget);
    });

    _testWidgets('direct answer routing keeps initialTab after a reload', (
      tester,
      _,
    ) async {
      final _Harness harness = await _pumpPage(tester, initialTab: 1);

      expect(_selectedTab(tester), 1);
      expect(find.text('Pending answer'), findsOneWidget);
      expect(find.text('Pending question'), findsNothing);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();

      expect(_selectedTab(tester), 1);
      expect(find.text('Pending answer'), findsOneWidget);
      expect(find.text('Pending question'), findsNothing);
      expect(harness.admin.questionLoads, 2);
      expect(harness.admin.answerLoads, 2);
    });

    _testWidgets(
      'successful answer approval invalidates public data and reloads both queues',
      (tester, _) async {
        final _Harness harness = await _pumpPage(
          tester,
          initialTab: 1,
          questions: <Submission>[],
          answers: <AnswerSubmission>[_answer()],
        );
        final int initialRevision = harness.cache.revision;

        await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
        await tester.pumpAndSettle();

        expect(harness.admin.answerApprovals, <int>[11]);
        expect(harness.admin.answerRejections, isEmpty);
        expect(harness.cache.revision, initialRevision + 1);
        expect(harness.admin.questionLoads, 2);
        expect(harness.admin.answerLoads, 2);
        expect(harness.auth.sessionSyncCalls, 2);
        expect(find.text('Pending answer'), findsNothing);
        expect(
          find.text('There are no answer suggestions to review.'),
          findsOneWidget,
        );
        await _clearSnackBars(tester);
      },
    );

    _testWidgets(
      'successful answer rejection invalidates public data and reloads both queues',
      (tester, _) async {
        final _Harness harness = await _pumpPage(
          tester,
          initialTab: 1,
          questions: <Submission>[],
          answers: <AnswerSubmission>[_answer()],
        );
        final int initialRevision = harness.cache.revision;

        await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
        await tester.pumpAndSettle();
        expect(harness.admin.answerRejections, isEmpty);

        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextButton, 'Reject'),
          ),
        );
        await tester.pumpAndSettle();

        expect(harness.admin.answerRejections, <int>[11]);
        expect(harness.admin.answerApprovals, isEmpty);
        expect(harness.cache.revision, initialRevision + 1);
        expect(harness.admin.questionLoads, 2);
        expect(harness.admin.answerLoads, 2);
        expect(harness.auth.sessionSyncCalls, 2);
        expect(find.text('Pending answer'), findsNothing);
        expect(
          find.text('There are no answer suggestions to review.'),
          findsOneWidget,
        );
        await _clearSnackBars(tester);
      },
    );

    for (final String action in <String>['approve', 'reject']) {
      _testWidgets(
        'successful question $action reloads the parent before detail pops',
        (tester, backend) async {
          final _Harness harness = await _pumpPage(
            tester,
            questions: <Submission>[_question()],
            answers: <AnswerSubmission>[],
          );
          final int initialRevision = harness.cache.revision;

          await _openQuestion(tester, 'Pending question');
          expect(harness.admin.questionLoads, 1);
          expect(harness.admin.answerLoads, 1);
          expect(backend.requests, hasLength(1));

          final String label = action == 'approve' ? 'Approve' : 'Reject';
          final Finder button = find.widgetWithText(FilledButton, label);
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          await tester.tap(button);
          await tester.pumpAndSettle();

          // The detail route is still visible: this is the immediate callback,
          // not the unconditional reconciliation performed after a pop.
          expect(find.byType(AdminSubmissionDetailPage), findsOneWidget);
          expect(harness.admin.questionLoads, 2);
          expect(harness.admin.answerLoads, 2);
          expect(harness.auth.sessionSyncCalls, 2);
          expect(harness.cache.revision, initialRevision + 1);
          if (action == 'approve') {
            expect(harness.admin.questionApprovals, <int>[1]);
            expect(harness.admin.questionRejections, isEmpty);
          } else {
            expect(harness.admin.questionRejections, <int>[1]);
            expect(harness.admin.questionApprovals, isEmpty);
          }
          await _clearSnackBars(tester);
        },
      );
    }

    _testWidgets('system back from question detail reloads both queues', (
      tester,
      backend,
    ) async {
      final _Harness harness = await _pumpPage(
        tester,
        questions: <Submission>[_question()],
        answers: <AnswerSubmission>[],
      );

      await _openQuestion(tester, 'Pending question');
      expect(harness.admin.questionLoads, 1);
      expect(harness.admin.answerLoads, 1);
      expect(backend.requests, hasLength(1));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(AdminSubmissionDetailPage), findsNothing);
      expect(find.byType(AdminSubmissionsPage), findsOneWidget);
      expect(harness.admin.questionLoads, 2);
      expect(harness.admin.answerLoads, 2);
      expect(harness.auth.sessionSyncCalls, 2);
      expect(harness.cache.revision, 0);
    });

    testWidgets('loading and both empty queues have distinct placeholders', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _FakeAdminService admin = _FakeAdminService(
        questions: <Submission>[],
        answers: <AnswerSubmission>[],
      )..questionLoadGate = gate;
      await _pumpPage(tester, adminService: admin, settle: false);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find
                  .ancestor(
                    of: find.byIcon(Icons.refresh).first,
                    matching: find.byType(IconButton),
                  )
                  .first,
            )
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('There are no submissions to review.'), findsOneWidget);

      await tester.tap(find.text('Answer Suggestions'));
      await tester.pumpAndSettle();
      expect(
        find.text('There are no answer suggestions to review.'),
        findsOneWidget,
      );
    });

    for (final Object failure in <Object>[
      const AdminException('Unavailable', 500),
      StateError('malformed response'),
    ]) {
      testWidgets('queue load failure $failure shows retry and recovers', (
        tester,
      ) async {
        final _FakeAdminService admin = _FakeAdminService(
          questions: <Submission>[_question()],
          answers: <AnswerSubmission>[_answer()],
        )..questionLoadError = failure;
        final _Harness harness = await _pumpPage(tester, adminService: admin);

        expect(find.text('Failed to load submissions'), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);
        expect(find.text('Pending question'), findsNothing);

        await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
        await tester.pumpAndSettle();

        expect(harness.admin.questionLoads, 2);
        expect(harness.admin.answerLoads, 1);
        expect(find.text('Failed to load submissions'), findsNothing);
        expect(find.text('Pending question'), findsOneWidget);
      });
    }

    testWidgets('queue 403 can refresh the session and reload', (tester) async {
      final _FakeAdminService admin = _FakeAdminService(
        questions: <Submission>[_question()],
        answers: <AnswerSubmission>[_answer()],
      )..questionLoadError = const AdminException('Forbidden', 403);
      final _FakeAuthController auth = _FakeAuthController(
        role: UserRole.questionAdmin,
      )..refreshResult = AuthRefreshResult.success;
      final _Harness harness = await _pumpPage(
        tester,
        adminService: admin,
        authController: auth,
      );

      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Refresh session'));
      await tester.pumpAndSettle();

      expect(auth.refreshCalls, 1);
      expect(harness.admin.questionLoads, 2);
      expect(harness.admin.answerLoads, 1);
      expect(find.byType(NotAuthorizedPage), findsNothing);
      expect(find.text('Pending question'), findsOneWidget);
    });

    for (final int status in <int>[401, 423]) {
      testWidgets('queue load status $status follows its session outcome', (
        tester,
      ) async {
        final _FakeAdminService admin = _FakeAdminService(
          questions: <Submission>[_question()],
          answers: <AnswerSubmission>[_answer()],
        )..questionLoadError = AdminException('Stopped', status);
        final _FakeAuthController auth = _FakeAuthController(
          role: UserRole.questionAdmin,
        );
        final _Harness harness = await _pumpPage(
          tester,
          adminService: admin,
          authController: auth,
        );

        expect(harness.admin.questionLoads, 1);
        expect(harness.admin.answerLoads, 0);
        expect(auth.sessionSyncCalls, 0);
        if (status == 401) {
          expect(auth.logoutCalls, 1);
          expect(auth.lastLogoutShowLoginPage, isTrue);
          expect(find.byType(LoginPage), findsOneWidget);
        } else {
          expect(auth.logoutCalls, 0);
          expect(
            find.text('There are no submissions to review.'),
            findsOneWidget,
          );
          expect(find.text('Failed to load submissions'), findsNothing);
        }
      });
    }

    testWidgets('a role rotated during queue loading fails closed', (
      tester,
    ) async {
      final _FakeAuthController auth =
          _FakeAuthController(role: UserRole.questionAdmin)
            ..reconcileRole = true
            ..roleAfterSync = UserRole.user;
      final _Harness harness = await _pumpPage(tester, authController: auth);

      expect(harness.admin.questionLoads, 1);
      expect(harness.admin.answerLoads, 1);
      expect(auth.sessionSyncCalls, 1);
      expect(auth.role, UserRole.user);
      expect(find.byType(NotAuthorizedPage), findsOneWidget);
      expect(find.text('Pending question'), findsNothing);
    });

    testWidgets('unauthenticated and locked sessions make no admin requests', (
      tester,
    ) async {
      final _FakeAuthController loggedOut = _FakeAuthController(
        role: UserRole.questionAdmin,
      )..authenticated = false;
      final _Harness loggedOutHarness = await _pumpPage(
        tester,
        authController: loggedOut,
      );
      expect(find.byType(LoginPage), findsOneWidget);
      expect(loggedOutHarness.admin.requestCount, 0);

      final _FakeAuthController locked = _FakeAuthController(
        role: UserRole.questionAdmin,
      )..accountLocked = true;
      final _Harness lockedHarness = await _pumpPage(
        tester,
        authController: locked,
      );
      expect(find.byType(AccountLockedPage), findsOneWidget);
      expect(lockedHarness.admin.requestCount, 0);
    });

    testWidgets(
      'queue metadata, dates, categories, and disabled reviews render',
      (tester) async {
        await _pumpPage(
          tester,
          questions: <Submission>[
            _question(
              id: 1,
              text: 'Approved question',
              status: 'approved',
              categoryId: null,
              createdAt: 'not-a-date',
              submittedBy: 'alice',
            ),
            _question(
              id: 2,
              text: 'Rejected question',
              status: 'rejected',
              categoryId: 99,
              createdAt: '2024-01-02T12:00:00Z',
            ),
          ],
          answers: <AnswerSubmission>[
            _answer(
              text: 'Approved answer',
              status: 'approved',
              questionText: '',
              createdAt: 'bad-answer-date',
              submittedBy: 'bob',
            ),
          ],
        );

        expect(find.text('Uncategorized'), findsOneWidget);
        expect(find.text('Category 99'), findsOneWidget);
        expect(find.text('Approved'), findsOneWidget);
        expect(find.text('Rejected'), findsOneWidget);
        expect(find.text('Submitted on not-a-date'), findsOneWidget);
        expect(find.text('Submitted on Jan 2, 2024'), findsOneWidget);
        expect(find.text('Submitted by user alice'), findsOneWidget);

        await tester.tap(find.text('Answer Suggestions'));
        await tester.pumpAndSettle();
        expect(find.text('Approved answer'), findsOneWidget);
        expect(find.text('Parent question'), findsNothing);
        expect(find.text('Submitted on bad-answer-date'), findsOneWidget);
        expect(find.text('Submitted by user bob'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Approve'),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Reject'))
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets('answer approval shows progress and blocks duplicate review', (
      tester,
    ) async {
      final Completer<void> gate = Completer<void>();
      final _FakeAdminService admin = _FakeAdminService(
        questions: <Submission>[],
        answers: <AnswerSubmission>[_answer()],
      )..answerApprovalGate = gate;
      final _Harness harness = await _pumpPage(
        tester,
        adminService: admin,
        initialTab: 1,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await tester.pump();
      expect(harness.admin.answerApprovals, <int>[11]);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Approve'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Reject'))
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Pending answer'), findsNothing);
      await _clearSnackBars(tester);
    });

    for (final String action in <String>['approve', 'reject']) {
      testWidgets('$action review conflict reloads and shows its message', (
        tester,
      ) async {
        final bool approve = action == 'approve';
        final _FakeAdminService admin = _FakeAdminService(
          questions: <Submission>[],
          answers: <AnswerSubmission>[_answer()],
        );
        if (approve) {
          admin.answerApprovalError = const AdminException(
            'Already reviewed',
            409,
          );
        } else {
          admin.answerRejectionError = const AdminException('', 404);
        }
        final _Harness harness = await _pumpPage(
          tester,
          adminService: admin,
          initialTab: 1,
        );

        await _reviewAnswer(tester, action);

        expect(harness.admin.questionLoads, 2);
        expect(harness.admin.answerLoads, 2);
        expect(harness.auth.sessionSyncCalls, 2);
        expect(harness.cache.revision, 0);
        expect(find.text('Pending answer'), findsOneWidget);
        expect(
          find.text(
            approve
                ? 'Already reviewed'
                : 'Failed to review the answer suggestion',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(
                  FilledButton,
                  approve ? 'Approve' : 'Reject',
                ),
              )
              .onPressed,
          isNotNull,
        );
        await _clearSnackBars(tester);
      });

      for (final int status in <int>[401, 423]) {
        testWidgets('$action review status $status follows session outcome', (
          tester,
        ) async {
          final bool approve = action == 'approve';
          final _FakeAdminService admin = _FakeAdminService(
            questions: <Submission>[],
            answers: <AnswerSubmission>[_answer()],
          );
          if (approve) {
            admin.answerApprovalError = AdminException('Stopped', status);
          } else {
            admin.answerRejectionError = AdminException('Stopped', status);
          }
          final _Harness harness = await _pumpPage(
            tester,
            adminService: admin,
            initialTab: 1,
          );

          await _reviewAnswer(tester, action);

          expect(harness.admin.questionLoads, 1);
          expect(harness.admin.answerLoads, 1);
          if (status == 401) {
            expect(harness.auth.logoutCalls, 1);
            expect(harness.auth.lastLogoutShowLoginPage, isTrue);
            expect(find.byType(LoginPage), findsOneWidget);
          } else {
            expect(harness.auth.logoutCalls, 0);
            expect(find.text('Pending answer'), findsOneWidget);
            expect(
              find.text('Failed to review the answer suggestion'),
              findsNothing,
            );
          }
        });
      }

      testWidgets('$action review 403 can reconcile and reload', (
        tester,
      ) async {
        final bool approve = action == 'approve';
        final _FakeAdminService admin = _FakeAdminService(
          questions: <Submission>[],
          answers: <AnswerSubmission>[_answer()],
        );
        if (approve) {
          admin.answerApprovalError = const AdminException('Forbidden', 403);
        } else {
          admin.answerRejectionError = const AdminException('Forbidden', 403);
        }
        final _FakeAuthController auth = _FakeAuthController(
          role: UserRole.questionAdmin,
        )..refreshResult = AuthRefreshResult.success;
        final _Harness harness = await _pumpPage(
          tester,
          adminService: admin,
          authController: auth,
          initialTab: 1,
        );

        await _reviewAnswer(tester, action);
        expect(find.byType(NotAuthorizedPage), findsOneWidget);
        expect(harness.admin.questionLoads, 1);
        expect(harness.admin.answerLoads, 1);

        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Refresh session'),
        );
        await tester.pumpAndSettle();
        expect(harness.admin.questionLoads, 2);
        expect(harness.admin.answerLoads, 2);
        expect(find.byType(NotAuthorizedPage), findsNothing);
        expect(find.text('Pending answer'), findsOneWidget);
      });

      testWidgets('$action review server and transport errors show fallback', (
        tester,
      ) async {
        final bool approve = action == 'approve';
        final _FakeAdminService admin = _FakeAdminService(
          questions: <Submission>[],
          answers: <AnswerSubmission>[_answer()],
        );
        final _Harness harness = await _pumpPage(
          tester,
          adminService: admin,
          initialTab: 1,
        );

        for (final Object failure in <Object>[
          const AdminException('', 500),
          StateError('offline'),
        ]) {
          if (approve) {
            admin.answerApprovalError = failure;
          } else {
            admin.answerRejectionError = failure;
          }
          await _reviewAnswer(tester, action);
          expect(
            find.text('Failed to review the answer suggestion'),
            findsOneWidget,
          );
          expect(find.text('Pending answer'), findsOneWidget);
          expect(harness.admin.questionLoads, 1);
          expect(harness.admin.answerLoads, 1);
          expect(harness.cache.revision, 0);
          await _clearSnackBars(tester);
        }
      });
    }

    for (final UserRole? role in <UserRole?>[UserRole.user, null]) {
      _testWidgets(
        '${role?.wireName ?? 'missing'} role makes zero admin requests',
        (tester, backend) async {
          final _Harness harness = await _pumpPage(tester, role: role);

          expect(find.byType(NotAuthorizedPage), findsOneWidget);
          expect(harness.admin.requestCount, 0);
          expect(harness.auth.sessionSyncCalls, 0);
          expect(harness.cache.revision, 0);
          expect(backend.requests, isEmpty);
        },
      );
    }
  });
}

/// Runs a complete widget test with a zone-scoped client. The parent does not
/// expose the detail page's answer middleware, so scoping the whole test (not
/// just the initial pump) is necessary to keep that real navigation path offline.
void _testWidgets(
  String description,
  Future<void> Function(WidgetTester tester, _FakeBackend backend) body,
) {
  testWidgets(description, (WidgetTester tester) async {
    final _FakeBackend backend = _FakeBackend();
    final MockClient client = MockClient(backend.handle);
    try {
      await http.runWithClient(() => body(tester, backend), () => client);
    } finally {
      client.close();
    }
  });
}

Future<_Harness> _pumpPage(
  WidgetTester tester, {
  List<Submission>? questions,
  List<AnswerSubmission>? answers,
  int initialTab = 0,
  UserRole? role = UserRole.questionAdmin,
  _FakeAdminService? adminService,
  _FakeAuthController? authController,
  bool settle = true,
}) async {
  final _FakeAdminService admin =
      adminService ??
      _FakeAdminService(
        questions: questions ?? <Submission>[_question()],
        answers: answers ?? <AnswerSubmission>[_answer()],
      );
  final _FakeAuthController auth =
      authController ?? _FakeAuthController(role: role);
  final QuestionCacheController cache = QuestionCacheController();
  final ConfigurationController configuration = ConfigurationController();
  final _Harness harness = _Harness(admin, auth, cache, configuration);

  addTearDown(() async {
    // Unmount first so page-owned controllers and routes are disposed before
    // the provider-owned controllers. .value providers deliberately do not
    // dispose their values themselves.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    harness.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ConfigurationController>.value(
          value: configuration,
        ),
        ChangeNotifierProvider<QuestionCacheController>.value(value: cache),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.4)),
          child: child!,
        ),
        home: AdminSubmissionsPage(
          onNavigate: (_, _) {},
          initialTab: initialTab,
          adminService: admin,
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return harness;
}

Future<void> _selectFilter(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('review-status-filter')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

int _selectedTab(WidgetTester tester) {
  final BuildContext context = tester.element(find.byType(TabBar));
  return DefaultTabController.of(context).index;
}

Future<void> _openQuestion(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
  expect(find.byType(AdminSubmissionDetailPage), findsOneWidget);
}

Future<void> _reviewAnswer(WidgetTester tester, String action) async {
  final String label = action == 'approve' ? 'Approve' : 'Reject';
  await tester.tap(find.widgetWithText(FilledButton, label));
  await tester.pumpAndSettle();
  if (action == 'reject') {
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Reject'),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _clearSnackBars(WidgetTester tester) async {
  final Finder messenger = find.byType(ScaffoldMessenger);
  if (messenger.evaluate().isEmpty) return;
  tester.state<ScaffoldMessengerState>(messenger).clearSnackBars();
  await tester.pumpAndSettle();
}

class _Harness {
  const _Harness(this.admin, this.auth, this.cache, this.configuration);

  final _FakeAdminService admin;
  final _FakeAuthController auth;
  final QuestionCacheController cache;
  final ConfigurationController configuration;

  void dispose() {
    auth.dispose();
    cache.dispose();
    configuration.dispose();
  }
}

/// Authentication double with mutable session outcomes and no backend access.
class _FakeAuthController extends AuthController {
  _FakeAuthController({required this.role});

  @override
  UserRole? role;
  bool authenticated = true;
  bool accountLocked = false;
  bool reconcileRole = false;
  UserRole? roleAfterSync;
  AuthRefreshResult refreshResult = AuthRefreshResult.retryable;

  int sessionSyncCalls = 0;
  int refreshCalls = 0;
  int logoutCalls = 0;
  bool? lastLogoutShowLoginPage;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isAccountLocked => accountLocked;

  @override
  bool get isLoading => false;

  @override
  String? get username => 'operator';

  @override
  Map<int, String> get categories => <int, String>{1: 'General'};

  @override
  bool get canModerateQuestions =>
      !accountLocked &&
      (role == UserRole.questionAdmin || role == UserRole.superAdmin);

  @override
  bool get isSuperAdmin => !accountLocked && role == UserRole.superAdmin;

  @override
  Future<bool> syncSessionFromStorage() async {
    sessionSyncCalls++;
    if (reconcileRole) {
      role = roleAfterSync;
      notifyListeners();
    }
    return true;
  }

  @override
  Future<bool> refreshSession() async {
    refreshCalls++;
    return false;
  }

  @override
  Future<AuthRefreshResult> refreshSessionWithStatus() async {
    refreshCalls++;
    return refreshResult;
  }

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    lastLogoutShowLoginPage = showLoginPage;
    authenticated = false;
    notifyListeners();
  }
}

/// Admin double whose mutable queues make reloads observable without HTTP.
class _FakeAdminService extends AdminService {
  _FakeAdminService({required this.questions, required this.answers});

  final List<Submission> questions;
  final List<AnswerSubmission> answers;
  Object? questionLoadError;
  Object? answerLoadError;
  Object? answerApprovalError;
  Object? answerRejectionError;
  Completer<void>? questionLoadGate;
  Completer<void>? answerLoadGate;
  Completer<void>? answerApprovalGate;
  Completer<void>? answerRejectionGate;

  int questionLoads = 0;
  int answerLoads = 0;
  final List<String?> answerStatusRequests = <String?>[];
  final List<int> questionApprovals = <int>[];
  final List<int> questionRejections = <int>[];
  final List<int> answerApprovals = <int>[];
  final List<int> answerRejections = <int>[];

  int get requestCount =>
      questionLoads +
      answerLoads +
      questionApprovals.length +
      questionRejections.length +
      answerApprovals.length +
      answerRejections.length;

  @override
  Future<List<Submission>> getSubmissions() async {
    questionLoads++;
    final Completer<void>? gate = questionLoadGate;
    if (gate != null) await gate.future;
    final Object? failure = questionLoadError;
    questionLoadError = null;
    if (failure != null) throw failure;
    return List<Submission>.unmodifiable(questions);
  }

  @override
  Future<List<AnswerSubmission>> getAnswerSubmissions({String? status}) async {
    answerLoads++;
    answerStatusRequests.add(status);
    final Completer<void>? gate = answerLoadGate;
    if (gate != null) await gate.future;
    final Object? failure = answerLoadError;
    answerLoadError = null;
    if (failure != null) throw failure;
    return List<AnswerSubmission>.unmodifiable(answers);
  }

  @override
  Future<Submission> approveQuestion(
    int id, {
    int? minAge,
    SpecialCategory? specialCategory,
    int? categoryId,
    List<String>? answerOptions,
  }) async {
    questionApprovals.add(id);
    questions.removeWhere((Submission submission) => submission.id == id);
    return _question(id: id, text: 'Approved question', status: 'approved');
  }

  @override
  Future<Submission> rejectQuestion(int id) async {
    questionRejections.add(id);
    questions.removeWhere((Submission submission) => submission.id == id);
    return _question(id: id, text: 'Rejected question', status: 'rejected');
  }

  @override
  Future<AnswerSubmission> approveAnswerSubmission(int id) async {
    answerApprovals.add(id);
    final Completer<void>? gate = answerApprovalGate;
    if (gate != null) await gate.future;
    final Object? failure = answerApprovalError;
    if (failure != null) throw failure;
    answers.removeWhere((AnswerSubmission submission) => submission.id == id);
    return _answer(id: id, text: 'Approved answer', status: 'approved');
  }

  @override
  Future<AnswerSubmission> rejectAnswerSubmission(int id) async {
    answerRejections.add(id);
    final Completer<void>? gate = answerRejectionGate;
    if (gate != null) await gate.future;
    final Object? failure = answerRejectionError;
    if (failure != null) throw failure;
    answers.removeWhere((AnswerSubmission submission) => submission.id == id);
    return _answer(id: id, text: 'Rejected answer', status: 'rejected');
  }
}

/// Answers only the detail page's answer-option GET; every request is recorded.
class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final String path = request.url.path;
    if (request.method == 'GET' &&
        path.startsWith('/admin/questions/') &&
        path.endsWith('/answers')) {
      return http.Response(
        jsonEncode(<Map<String, Object>>[
          <String, Object>{'id': 101, 'question_id': 1, 'text': 'Yes'},
          <String, Object>{'id': 102, 'question_id': 1, 'text': 'No'},
        ]),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    }
    return http.Response(
      jsonEncode(<String, String>{'error': 'Unexpected request'}),
      500,
    );
  }
}
