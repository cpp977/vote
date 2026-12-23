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
import 'package:vote/pages/home_page.dart';
import 'package:vote/pages/question_detail_page.dart';
import 'package:vote/utils/constants.dart';
import 'package:vote/widgets/category_section.dart';
import 'package:vote/widgets/question_card.dart';

typedef _SearchHandler =
    Future<http.Response> Function(http.Request request, int index);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('MyHomePage', () {
    _testWidgets('loads guest questions, shows progress, and refreshes', (
      tester,
      backend,
    ) async {
      final Completer<http.Response> firstResponse = Completer<http.Response>();
      backend.searchHandler = (http.Request request, int index) {
        if (index == 0) return firstResponse.future;
        return Future<http.Response>.value(
          _jsonResponse(<Object?>[_questionJson()]),
        );
      };
      await _pumpHome(tester, backend, settle: false);

      expect(backend.searchCalls, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Reload'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );

      firstResponse.complete(
        _jsonResponse(<Object?>[
          _questionJson(id: 1, text: 'General question'),
          _questionJson(
            id: 2,
            text: 'Politics question',
            categoryId: 2,
            categoryName: 'Politics',
          ),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(CategorySection), findsNWidgets(2));
      expect(find.byType(QuestionCard), findsNWidgets(2));
      expect(find.text('General question'), findsOneWidget);
      expect(find.text('Politics question'), findsOneWidget);
      expect(find.text('All questions loaded'), findsOneWidget);

      final http.Request initialRequest = backend.searchRequests.single;
      expect(initialRequest.method, 'POST');
      expect(initialRequest.url.path, '/questions/restSearch');
      expect(initialRequest.headers['Authorization'], isNull);
      expect(_requestBody(initialRequest), <String, Object?>{
        'language': 'en',
        'offset': 0,
        'limit': pageSize,
      });

      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();

      expect(backend.searchCalls, 2);
      expect(_requestBody(backend.searchRequests.last)['offset'], 0);
    });

    _testWidgets('treats a null response as an empty result set', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        return http.Response('null', 200);
      };
      await _pumpHome(tester, backend);

      expect(find.text('No questions found'), findsOneWidget);
      expect(find.text('All questions loaded'), findsNothing);
      expect(find.byType(CategorySection), findsNothing);
      expect(find.byType(QuestionCard), findsNothing);
    });

    _testWidgets('appends the next page once near the bottom of the list', (
      tester,
      backend,
    ) async {
      final Completer<http.Response> secondResponse =
          Completer<http.Response>();
      backend.searchHandler = (http.Request request, int index) {
        if (index == 0) {
          return Future<http.Response>.value(
            _jsonResponse(
              List<Object?>.generate(
                pageSize,
                (int i) => _questionJson(
                  id: i + 1,
                  text: 'First page question ${i + 1}',
                ),
              ),
            ),
          );
        }
        if (index == 1) return secondResponse.future;
        return Future<http.Response>.value(_jsonResponse(<Object?>[]));
      };
      await _pumpHome(tester, backend);

      final ListView list = tester.widget<ListView>(
        find.byType(ListView).first,
      );
      final ScrollController controller = list.controller!;
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await _pumpUntilSearchCalls(tester, backend, 2);

      expect(_requestBody(backend.searchRequests[0])['offset'], 0);
      expect(_requestBody(backend.searchRequests[1])['offset'], pageSize);
      expect(_requestBody(backend.searchRequests[1])['limit'], pageSize);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Additional scroll notifications must not duplicate an in-flight page.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      expect(backend.searchCalls, 2);

      secondResponse.complete(
        _jsonResponse(<Object?>[
          _questionJson(id: 21, text: 'Last page question'),
        ]),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();

      expect(find.text('Last page question'), findsOneWidget);
      expect(find.text('All questions loaded'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(backend.searchCalls, 2);
    });

    _testWidgets('debounces search, ignores short queries, and clears', (
      tester,
      backend,
    ) async {
      await _pumpHome(tester, backend);
      final Finder searchField = find.byType(TextField);

      await tester.enterText(searchField, 'a');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(backend.searchCalls, 1);
      expect(find.text('Type at least three characters'), findsOneWidget);

      await tester.enterText(searchField, 'ab');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(backend.searchCalls, 1);

      await tester.enterText(searchField, ' abc ');
      await tester.pump();
      await tester.enterText(searchField, 'abcd');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(backend.searchCalls, 1);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(backend.searchCalls, 2);
      expect(_requestBody(backend.searchRequests.last)['search'], 'abcd');
      expect(_requestBody(backend.searchRequests.last)['offset'], 0);
      expect(find.text('Search results for "abcd"'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 199));
      expect(backend.searchCalls, 2);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(backend.searchCalls, 3);
      expect(
        _requestBody(backend.searchRequests.last).containsKey('search'),
        isFalse,
      );
      expect(find.text('Search results for "abcd"'), findsNothing);
      expect(tester.widget<TextField>(searchField).controller!.text, isEmpty);
    });

    _testWidgets('search dialog OK keeps the list and Cancel reloads it', (
      tester,
      backend,
    ) async {
      await _pumpHome(tester, backend);

      await tester.tap(find.byTooltip('Search questions'));
      await tester.pumpAndSettle();
      final Finder dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.text('Search Questions'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(TextButton, 'OK'));
      await tester.pumpAndSettle();
      expect(backend.searchCalls, 1);

      await tester.tap(find.byTooltip('Search questions'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(backend.searchCalls, 2);
      expect(_requestBody(backend.searchRequests.last)['offset'], 0);
    });

    _testWidgets('shows server and transport errors and retries successfully', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        if (index == 0) {
          return _jsonResponse(<String, Object>{'error': 'failed'}, 500);
        }
        if (index == 1) throw TimeoutException('slow request');
        return _jsonResponse(<Object?>[
          _questionJson(text: 'Recovered question'),
        ]);
      };
      await _pumpHome(tester, backend);

      expect(find.text('Server returned an error'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Connection timed out'), findsOneWidget);
      expect(find.text('Server returned an error'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered question'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsNothing);
      expect(backend.searchCalls, 3);
      expect(
        backend.searchRequests.map(
          (http.Request request) => _requestBody(request)['offset'],
        ),
        <Object?>[0, 0, 0],
      );
    });

    _testWidgets('logs out to the login page when loading returns 401', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        return _jsonResponse(<String, Object>{'error': 'expired'}, 401);
      };
      final _Harness harness = await _pumpHome(
        tester,
        backend,
        authenticated: true,
      );

      expect(
        backend.searchRequests.single.url.path,
        '/questions/restSearch-with-auth',
      );
      expect(harness.auth.logoutCalls, 1);
      expect(harness.auth.showLoginPage, isTrue);
      expect(find.text('Server returned an error'), findsNothing);
      expect(find.text('No questions found'), findsOneWidget);
    });

    _testWidgets('authenticated filters send age, category, and unanswered', (
      tester,
      backend,
    ) async {
      final _Harness harness = await _pumpHome(
        tester,
        backend,
        authenticated: true,
        birthYear: 2000,
        categories: <int, String>{2: 'zeta', 1: 'Alpha', 3: 'beta'},
      );

      expect(
        backend.searchRequests.single.url.path,
        '/questions/restSearch-with-auth',
      );
      expect(
        _requestBody(backend.searchRequests.single)['age'],
        DateTime.now().year - 2000,
      );

      await tester.tap(find.byTooltip('Filter by category'));
      await tester.pumpAndSettle();

      final List<CheckboxListTile> tiles = tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .toList();
      expect(
        tiles.map((CheckboxListTile tile) => (tile.title! as Text).data),
        <String?>['Unanswered only', 'Alpha', 'beta', 'zeta'],
      );

      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Unanswered only'),
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Alpha'));
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Apply'));
      await tester.pumpAndSettle();

      expect(backend.searchCalls, 2);
      final Map<String, dynamic> filteredBody = _requestBody(
        backend.searchRequests.last,
      );
      expect(filteredBody['categoryIds'], <int>[1]);
      expect(filteredBody['unanswered_only'], isTrue);
      expect(find.widgetWithText(Chip, 'Unanswered only'), findsOneWidget);
      expect(find.widgetWithText(Chip, 'Alpha'), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);

      await _deleteChip(tester, 'Unanswered only');
      expect(backend.searchCalls, 3);
      expect(
        _requestBody(
          backend.searchRequests.last,
        ).containsKey('unanswered_only'),
        isFalse,
      );
      expect(_requestBody(backend.searchRequests.last)['categoryIds'], <int>[
        1,
      ]);

      await _deleteChip(tester, 'Alpha');
      expect(backend.searchCalls, 4);
      expect(
        _requestBody(backend.searchRequests.last).containsKey('categoryIds'),
        isFalse,
      );
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
      expect(harness.auth.logoutCalls, 0);
    });

    _testWidgets(
      'guest filter cancel and clear do not apply temporary choices',
      (tester, backend) async {
        final _Harness harness = await _pumpHome(
          tester,
          backend,
          categories: <int, String>{1: 'Alpha'},
        );

        await tester.tap(find.byTooltip('Filter by category'));
        await tester.pumpAndSettle();
        expect(find.text('Unanswered only'), findsNothing);

        await tester.tap(find.widgetWithText(CheckboxListTile, 'Alpha'));
        await tester.pump();
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(backend.searchCalls, 1);
        expect(find.widgetWithText(Chip, 'Alpha'), findsNothing);

        await tester.tap(find.byTooltip('Filter by category'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, 'Alpha'),
              )
              .value,
          isFalse,
        );

        await tester.tap(find.widgetWithText(CheckboxListTile, 'Alpha'));
        await tester.pump();
        await tester.tap(find.widgetWithText(TextButton, 'Clear'));
        await tester.pump();
        expect(
          tester
              .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, 'Alpha'),
              )
              .value,
          isFalse,
        );
        expect(backend.searchCalls, 1);

        await tester.tap(find.widgetWithText(CheckboxListTile, 'Alpha'));
        await tester.pump();
        await tester.tap(find.widgetWithText(TextButton, 'Apply'));
        await tester.pumpAndSettle();
        expect(backend.searchCalls, 2);
        expect(_requestBody(backend.searchRequests.last)['categoryIds'], <int>[
          1,
        ]);
        expect(
          _requestBody(
            backend.searchRequests.last,
          ).containsKey('unanswered_only'),
          isFalse,
        );
        expect(find.widgetWithText(Chip, 'Alpha'), findsOneWidget);

        // Unchecking is temporary too: Cancel preserves the applied filter.
        await tester.tap(find.byTooltip('Filter by category'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckboxListTile, 'Alpha'));
        await tester.pump();
        expect(
          tester
              .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, 'Alpha'),
              )
              .value,
          isFalse,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(backend.searchCalls, 2);
        expect(find.widgetWithText(Chip, 'Alpha'), findsOneWidget);

        harness.auth.categoryMap.remove(1);
        harness.auth.notifyListeners();
        await tester.pump();
        expect(find.widgetWithText(Chip, 'Category 1'), findsOneWidget);
      },
    );

    _testWidgets('filter dialog explains when no categories are available', (
      tester,
      backend,
    ) async {
      await _pumpHome(tester, backend);

      await tester.tap(find.byTooltip('Filter by category'));
      await tester.pumpAndSettle();

      expect(find.text('No categories available'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(backend.searchCalls, 1);
    });

    _testWidgets('language changes reload categories and questions', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        return _jsonResponse(<Object?>[
          _questionJson(
            text: index == 0 ? 'English question' : 'German question',
            language: index == 0 ? 'en' : 'de',
          ),
        ]);
      };
      final _Harness harness = await _pumpHome(tester, backend);

      unawaited(harness.configuration.setLocale(const Locale('de')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(harness.configuration.locale, const Locale('de'));
      expect(harness.auth.categoryReloads, <String>['de']);
      expect(backend.searchCalls, 2);
      expect(_requestBody(backend.searchRequests[0])['language'], 'en');
      expect(_requestBody(backend.searchRequests[1])['language'], 'de');
      expect(find.text('German question'), findsOneWidget);
      expect(find.text('English question'), findsNothing);
    });

    _testWidgets('defers a language refresh until an in-flight load finishes', (
      tester,
      backend,
    ) async {
      final Completer<http.Response> firstResponse = Completer<http.Response>();
      backend.searchHandler = (http.Request request, int index) {
        if (index == 0) return firstResponse.future;
        return Future<http.Response>.value(
          _jsonResponse(<Object?>[
            _questionJson(text: 'German question', language: 'de'),
          ]),
        );
      };
      final _Harness harness = await _pumpHome(tester, backend, settle: false);
      expect(backend.searchCalls, 1);

      unawaited(harness.configuration.setLocale(const Locale('de')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(harness.auth.categoryReloads, <String>['de']);
      expect(backend.searchCalls, 1);

      firstResponse.complete(
        _jsonResponse(<Object?>[_questionJson(text: 'English question')]),
      );
      await tester.pumpAndSettle();

      expect(backend.searchCalls, 2);
      expect(_requestBody(backend.searchRequests[0])['language'], 'en');
      expect(_requestBody(backend.searchRequests[1])['language'], 'de');
      expect(find.text('German question'), findsOneWidget);
      expect(find.text('English question'), findsNothing);
    });

    _testWidgets('opens question details and reloads after a changed result', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        return _jsonResponse(<Object?>[
          _questionJson(
            text: index == 0 ? 'Original question' : 'Updated question',
          ),
        ]);
      };
      await _pumpHome(tester, backend);

      await tester.tap(find.text('Original question'));
      await tester.pumpAndSettle();
      expect(find.byType(QuestionDetailsPage), findsOneWidget);
      expect(find.text('Original question'), findsOneWidget);
      expect(backend.searchCalls, 1);

      final BuildContext detailContext = tester.element(
        find.byType(QuestionDetailsPage),
      );
      Navigator.of(detailContext).pop(true);
      await tester.pumpAndSettle();

      expect(find.byType(QuestionDetailsPage), findsNothing);
      expect(backend.searchCalls, 2);
      expect(find.text('Updated question'), findsOneWidget);
      expect(find.text('Original question'), findsNothing);
    });

    _testWidgets('voting reloads the list but an unchanged pop does not', (
      tester,
      backend,
    ) async {
      backend.searchHandler = (http.Request request, int index) async {
        return _jsonResponse(<Object?>[
          _questionJson(text: 'Votable question', answered: index > 0),
        ]);
      };
      await _pumpHome(tester, backend, authenticated: true);

      await tester.tap(find.text('Votable question'));
      await tester.pumpAndSettle();
      expect(find.byType(QuestionDetailsPage), findsOneWidget);

      await tester.ensureVisible(find.text('Yes'));
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();

      expect(backend.voteRequests, hasLength(1));
      expect(backend.voteRequests.single.method, 'POST');
      expect(backend.voteRequests.single.url.path, '/questions/1/answer');
      expect(_requestBody(backend.voteRequests.single), <String, Object?>{
        'answer_id': 101,
      });
      expect(backend.searchCalls, 2);
      expect(find.text('Vote for "Yes" submitted!'), findsOneWidget);

      final BuildContext detailContext = tester.element(
        find.byType(QuestionDetailsPage),
      );
      Navigator.of(detailContext).pop();
      await tester.pumpAndSettle();

      expect(find.byType(QuestionDetailsPage), findsNothing);
      expect(backend.searchCalls, 2);
      expect(find.text('Votable question'), findsOneWidget);
      expect(find.text('Answered'), findsOneWidget);
      expect(find.text('Unanswered'), findsNothing);
    });
  });
}

/// Keeps the page and any detail routes it opens inside the mock-client zone.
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

Future<_Harness> _pumpHome(
  WidgetTester tester,
  _FakeBackend backend, {
  bool authenticated = false,
  int? birthYear,
  Map<int, String>? categories,
  bool settle = true,
}) async {
  final _FakeAuthController auth = _FakeAuthController(
    authenticated: authenticated,
    birthYear: birthYear,
    categories: categories,
  );
  final ConfigurationController configuration = ConfigurationController(
    initialLocale: const Locale('en'),
  );
  configuration.registerAsAppConfiguration();
  final QuestionCacheController cache = QuestionCacheController();
  final _Harness harness = _Harness(auth, configuration, cache);

  addTearDown(() async {
    await _clearSnackBars(tester);
    // Unmount page-owned controllers and routes before disposing providers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    harness.dispose();
    expect(backend.unexpectedRequests, isEmpty);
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
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MyHomePage(title: 'Public questions', onNavigate: (_, _) {}),
      ),
    ),
  );

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await _pumpUntilSearchCalls(tester, backend, 1);
  }
  return harness;
}

Future<void> _pumpUntilSearchCalls(
  WidgetTester tester,
  _FakeBackend backend,
  int expected,
) async {
  for (int i = 0; i < 10 && backend.searchCalls < expected; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(backend.searchCalls, expected);
}

Future<void> _deleteChip(WidgetTester tester, String label) async {
  final Finder chip = find.widgetWithText(Chip, label);
  await tester.tap(
    find.descendant(of: chip, matching: find.byIcon(Icons.cancel)),
  );
  await tester.pumpAndSettle();
}

Future<void> _clearSnackBars(WidgetTester tester) async {
  final Finder messenger = find.byType(ScaffoldMessenger);
  if (messenger.evaluate().isEmpty) return;
  tester.state<ScaffoldMessengerState>(messenger.first).clearSnackBars();
  await tester.pumpAndSettle();
}

Map<String, dynamic> _requestBody(http.Request request) {
  return jsonDecode(request.body) as Map<String, dynamic>;
}

Map<String, Object?> _questionJson({
  int id = 1,
  String text = 'General question',
  int categoryId = 1,
  String? categoryName = 'General',
  String language = 'en',
  bool answered = false,
}) {
  return <String, Object?>{
    'id': id,
    'text': text,
    'category_id': categoryId,
    'category_name': categoryName,
    'language': language,
    'answered': answered,
  };
}

http.Response _jsonResponse(Object? body, [int statusCode = 200]) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: <String, String>{'content-type': 'application/json'},
  );
}

class _Harness {
  _Harness(this.auth, this.configuration, this.cache);

  final _FakeAuthController auth;
  final ConfigurationController configuration;
  final QuestionCacheController cache;

  void dispose() {
    auth.dispose();
    configuration.dispose();
    cache.dispose();
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController({
    required this.authenticated,
    this.birthYear,
    Map<int, String>? categories,
  }) : categoryMap = categories ?? <int, String>{};

  final bool authenticated;
  @override
  final int? birthYear;
  final Map<int, String> categoryMap;
  final List<String> categoryReloads = <String>[];

  int logoutCalls = 0;
  bool _showLoginPage = false;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get isLoading => false;

  @override
  bool get isAccountLocked => false;

  @override
  bool get showLoginPage => _showLoginPage;

  @override
  String? get username => authenticated ? 'alice' : null;

  @override
  Map<int, String> get categories => categoryMap;

  @override
  bool get canModerateQuestions => false;

  @override
  bool get isSuperAdmin => false;

  @override
  Future<void> reloadCategories(
    String languageCode, {
    String? accessToken,
  }) async {
    categoryReloads.add(languageCode);
  }

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    _showLoginPage = showLoginPage;
    notifyListeners();
  }
}

class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];
  final List<http.Request> searchRequests = <http.Request>[];
  final List<http.Request> voteRequests = <http.Request>[];
  final List<http.Request> unexpectedRequests = <http.Request>[];
  _SearchHandler? searchHandler;
  int searchCalls = 0;

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final String path = request.url.path;

    if (request.method == 'POST' &&
        (path == '/questions/restSearch' ||
            path == '/questions/restSearch-with-auth')) {
      final int index = searchCalls++;
      searchRequests.add(request);
      final _SearchHandler? handler = searchHandler;
      if (handler != null) return handler(request, index);
      return _jsonResponse(<Object?>[_questionJson()]);
    }

    if (request.method == 'GET' && path == '/stats/meta') {
      return _jsonResponse(<String, Object?>{
        'age_bucket_size': 10,
        'min_answers': 5,
        'dimensions': <Object?>[],
      });
    }

    if (request.method == 'GET' &&
        RegExp(r'^/questions/\d+/answers$').hasMatch(path)) {
      return _jsonResponse(<Object?>[
        <String, Object?>{'id': 101, 'question_id': 1, 'text': 'Yes'},
        <String, Object?>{'id': 102, 'question_id': 1, 'text': 'No'},
      ]);
    }

    if (request.method == 'GET' &&
        RegExp(r'^/questions/\d+/stats$').hasMatch(path)) {
      return _jsonResponse(<String, Object?>{
        'status': 'ok',
        'answers': <Object?>[],
      });
    }

    if (request.method == 'POST' &&
        RegExp(r'^/questions/\d+/answer$').hasMatch(path)) {
      voteRequests.add(request);
      return _jsonResponse(<String, Object>{'status': 'ok'});
    }

    unexpectedRequests.add(request);
    return _jsonResponse(<String, Object>{
      'error': 'Unexpected request: ${request.method} $path',
    }, 500);
  }
}
