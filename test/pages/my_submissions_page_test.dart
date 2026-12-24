import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/pages/my_submissions_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('MySubmissionsPage', () {
    _testWidgets('loads questions before answers and keeps the loading state', (
      tester,
      backend,
    ) async {
      final Completer<void> questionGate = Completer<void>();
      final Completer<void> answerGate = Completer<void>();
      backend.questionGate = questionGate;
      backend.answerGate = answerGate;
      backend.questionOutcomes.add(
        _jsonResponse(<Map<String, Object?>>[
          _questionJson(text: 'Loaded question'),
        ]),
      );
      backend.answerOutcomes.add(
        _jsonResponse(<Map<String, Object?>>[
          _answerJson(text: 'Loaded answer'),
        ]),
      );
      addTearDown(() {
        if (!questionGate.isCompleted) questionGate.complete();
        if (!answerGate.isCompleted) answerGate.complete();
      });

      await _pumpPage(tester, settle: false);
      await _waitFor(tester, () => backend.questionRequests == 1);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
            .onPressed,
        isNull,
      );
      expect(backend.answerRequests, 0, reason: 'the requests are sequential');

      questionGate.complete();
      await _waitFor(tester, () => backend.answerRequests == 1);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loaded question'), findsNothing);

      answerGate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Loaded question'), findsOneWidget);
      expect(find.text('Loaded answer'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
            .onPressed,
        isNotNull,
      );
      expect(
        backend.requests.map((http.Request request) => request.url.path),
        <String>['/questions/mine', '/answer-submissions/mine'],
      );
      expect(
        backend.requests.every(
          (http.Request request) => request.method == 'GET',
        ),
        isTrue,
      );
    });

    _testWidgets('shows the empty state when both endpoints return no rows', (
      tester,
      backend,
    ) async {
      await _pumpPage(tester);

      expect(find.byIcon(Icons.outbox_outlined), findsOneWidget);
      expect(
        find.text("You haven't submitted any questions yet."),
        findsOneWidget,
      );
      expect(find.byType(Card), findsNothing);
      expect(backend.questionRequests, 1);
      expect(backend.answerRequests, 1);
    });

    _testWidgets(
      'renders both submission types, statuses, categories, and dates',
      (tester, backend) async {
        backend.questionOutcomes.add(
          _jsonResponse(<Map<String, Object?>>[
            _questionJson(
              text: 'Approved question',
              categoryId: 1,
              status: 'approved',
              createdAt: '2024-01-02T12:00:00Z',
            ),
            _questionJson(
              id: 2,
              text: 'Rejected question',
              categoryId: 99,
              status: 'rejected',
              createdAt: 'not-a-date',
            ),
            _questionJson(
              id: 3,
              text: 'Pending question',
              categoryId: null,
              status: 'pending',
              createdAt: '',
            ),
          ]),
        );
        backend.answerOutcomes.add(
          _jsonResponse(<Map<String, Object?>>[
            _answerJson(
              text: 'Approved answer',
              questionText: 'Parent question',
              status: 'approved',
              createdAt: '2024-01-02T12:00:00Z',
            ),
            _answerJson(
              id: 12,
              text: 'Rejected answer',
              questionText: '',
              status: 'rejected',
              createdAt: 'also-invalid',
            ),
            _answerJson(
              id: 13,
              text: 'Pending answer',
              questionText: 'Another parent',
              status: 'pending',
              createdAt: '',
            ),
          ]),
        );

        await _pumpPage(tester);

        expect(find.text('Questions'), findsOneWidget);
        expect(find.text('Answer suggestions'), findsOneWidget);
        expect(find.text('Approved question'), findsOneWidget);
        expect(find.text('Rejected question'), findsOneWidget);
        expect(find.text('Pending question'), findsOneWidget);
        expect(find.text('Approved answer'), findsOneWidget);
        expect(find.text('Rejected answer'), findsOneWidget);
        expect(find.text('Pending answer'), findsOneWidget);
        expect(find.text('Parent question'), findsOneWidget);
        expect(find.text('Another parent'), findsOneWidget);

        expect(find.text('Approved'), findsNWidgets(2));
        expect(find.text('Rejected'), findsNWidgets(2));
        expect(find.text('Pending'), findsNWidgets(2));
        expect(find.text('General'), findsOneWidget);
        expect(find.text('Category 99'), findsOneWidget);
        expect(find.text('Uncategorized'), findsOneWidget);

        expect(find.text('Submitted on Jan 2, 2024'), findsNWidgets(2));
        expect(find.text('Submitted on not-a-date'), findsOneWidget);
        expect(find.text('Submitted on also-invalid'), findsOneWidget);
        expect(find.textContaining('Submitted on '), findsNWidgets(4));

        final Chip approvedChip = tester.widget<Chip>(
          find.ancestor(
            of: find.text('Approved').first,
            matching: find.byType(Chip),
          ),
        );
        final Chip pendingChip = tester.widget<Chip>(
          find.ancestor(
            of: find.text('Pending').first,
            matching: find.byType(Chip),
          ),
        );
        expect(approvedChip.labelStyle?.color, Colors.green);
        expect(pendingChip.labelStyle?.color, Colors.orange);
      },
    );

    _testWidgets('shows an API error and retries both loads successfully', (
      tester,
      backend,
    ) async {
      backend.questionOutcomes.addAll(<Object>[
        _jsonResponse(<String, String>{'error': 'unavailable'}, 500),
        _jsonResponse(<Map<String, Object?>>[
          _questionJson(text: 'Question after retry'),
        ]),
      ]);
      backend.answerOutcomes.add(
        _jsonResponse(<Map<String, Object?>>[
          _answerJson(text: 'Answer after retry'),
        ]),
      );

      await _pumpPage(tester);

      expect(find.text('Failed to load your submissions'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);
      expect(backend.questionRequests, 1);
      expect(backend.answerRequests, 0);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load your submissions'), findsNothing);
      expect(find.text('Question after retry'), findsOneWidget);
      expect(find.text('Answer after retry'), findsOneWidget);
      expect(backend.questionRequests, 2);
      expect(backend.answerRequests, 1);
    });

    _testWidgets('handles an answer network failure and retries', (
      tester,
      backend,
    ) async {
      backend.answerOutcomes.addAll(<Object>[
        const SocketException('offline'),
        _jsonResponse(<Map<String, Object?>>[
          _answerJson(text: 'Recovered answer'),
        ]),
      ]);

      await _pumpPage(tester);

      expect(find.text('Failed to load your submissions'), findsOneWidget);
      expect(backend.questionRequests, 1);
      expect(backend.answerRequests, 1);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered answer'), findsOneWidget);
      expect(find.text('Failed to load your submissions'), findsNothing);
      expect(backend.questionRequests, 2);
      expect(backend.answerRequests, 2);
    });

    _testWidgets(
      'refresh replaces the visible rows and reloads both endpoints',
      (tester, backend) async {
        backend.questionOutcomes.addAll(<Object>[
          _jsonResponse(<Map<String, Object?>>[
            _questionJson(text: 'Before refresh'),
          ]),
          _jsonResponse(<Map<String, Object?>>[
            _questionJson(text: 'After refresh'),
          ]),
        ]);

        await _pumpPage(tester);
        expect(find.text('Before refresh'), findsOneWidget);

        await tester.tap(find.byTooltip('Reload'));
        await tester.pumpAndSettle();

        expect(find.text('Before refresh'), findsNothing);
        expect(find.text('After refresh'), findsOneWidget);
        expect(backend.questionRequests, 2);
        expect(backend.answerRequests, 2);
      },
    );

    _testWidgets('a 401 logs out and requests the login page', (
      tester,
      backend,
    ) async {
      backend.questionOutcomes.add(http.Response('Unauthorized', 401));
      final _Harness harness = await _pumpPage(tester);

      expect(harness.auth.logoutCalls, 1);
      expect(harness.auth.logoutShowLoginPage, isTrue);
      expect(harness.auth.showLoginPage, isTrue);
      expect(find.text('Failed to load your submissions'), findsNothing);
      expect(backend.answerRequests, 0);
    });

    _testWidgets('drawer navigation reports only a different destination', (
      tester,
      backend,
    ) async {
      final _Harness harness = await _pumpPage(tester);

      await _openDrawer(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Questions'),
        ),
      );
      await tester.pumpAndSettle();
      expect(harness.routes, <String>['questions']);

      await _openDrawer(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('My Submissions'),
        ),
      );
      await tester.pumpAndSettle();
      expect(harness.routes, <String>['questions']);
      expect(backend.questionRequests, 1);
      expect(backend.answerRequests, 1);
    });
  });
}

/// Keeps page-created services inside a zone whose HTTP clients are mocks.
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

Future<_Harness> _pumpPage(WidgetTester tester, {bool settle = true}) async {
  final _FakeAuthController auth = _FakeAuthController();
  final ConfigurationController configuration = ConfigurationController();
  final _Harness harness = _Harness(auth, configuration);

  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    // Unmount first so the page and its inherited providers are gone before
    // the provider-owned controllers are disposed.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    harness.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ConfigurationController>.value(
          value: configuration,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.6)),
          child: child!,
        ),
        home: MySubmissionsPage(
          onNavigate: (BuildContext _, String route) =>
              harness.routes.add(route),
        ),
      ),
    ),
  );
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
  return harness;
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (int attempt = 0; attempt < 20 && !condition(); attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(condition(), isTrue, reason: 'condition was not met after pumping');
}

Future<void> _openDrawer(WidgetTester tester) async {
  tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
  await tester.pumpAndSettle();
  expect(find.byType(Drawer), findsOneWidget);
}

http.Response _jsonResponse(Object body, [int statusCode = 200]) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: <String, String>{'content-type': 'application/json'},
  );
}

Map<String, Object?> _questionJson({
  int id = 1,
  String text = 'Question',
  int? categoryId = 1,
  String status = 'pending',
  String createdAt = '',
}) {
  return <String, Object?>{
    'id': id,
    'text': text,
    'category_id': categoryId,
    'language': 'en',
    'min_age': 0,
    'created_at': createdAt,
    'submission_status': status,
  };
}

Map<String, Object?> _answerJson({
  int id = 11,
  String text = 'Answer',
  String questionText = 'Parent question',
  String status = 'pending',
  String createdAt = '',
}) {
  return <String, Object?>{
    'id': id,
    'question_id': 1,
    'question_text': questionText,
    'text': text,
    'language': 'en',
    'submission_status': status,
    'created_at': createdAt,
  };
}

class _Harness {
  _Harness(this.auth, this.configuration);

  final _FakeAuthController auth;
  final ConfigurationController configuration;
  final List<String> routes = <String>[];

  void dispose() {
    auth.dispose();
    configuration.dispose();
  }
}

class _FakeAuthController extends AuthController {
  int logoutCalls = 0;
  bool? logoutShowLoginPage;

  @override
  bool get isAuthenticated => true;

  @override
  bool get isLoading => false;

  @override
  bool get showLoginPage => logoutShowLoginPage ?? false;

  @override
  String? get username => 'alice';

  @override
  Map<int, String> get categories => <int, String>{1: 'General'};

  @override
  bool get canModerateQuestions => false;

  @override
  bool get isSuperAdmin => false;

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    logoutShowLoginPage = showLoginPage;
  }
}

class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];
  final List<Object> questionOutcomes = <Object>[];
  final List<Object> answerOutcomes = <Object>[];
  int questionRequests = 0;
  int answerRequests = 0;
  Completer<void>? questionGate;
  Completer<void>? answerGate;

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    switch (request.url.path) {
      case '/questions/mine':
        final int index = questionRequests++;
        final Completer<void>? gate = questionGate;
        if (gate != null) await gate.future;
        return _outcome(questionOutcomes, index);
      case '/answer-submissions/mine':
        final int index = answerRequests++;
        final Completer<void>? gate = answerGate;
        if (gate != null) await gate.future;
        return _outcome(answerOutcomes, index);
      default:
        return _jsonResponse(<String, String>{
          'error': 'Unexpected request: ${request.method} ${request.url.path}',
        }, 500);
    }
  }

  http.Response _outcome(List<Object> outcomes, int index) {
    if (outcomes.isEmpty) return _jsonResponse(<Object>[]);
    final Object outcome =
        outcomes[index < outcomes.length ? index : outcomes.length - 1];
    if (outcome is http.Response) return outcome;
    throw outcome;
  }
}
