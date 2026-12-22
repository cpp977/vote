import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/answer_stats.dart';
import 'package:vote/models/stats_dimensions.dart';
import 'package:vote/services/question_stats_service.dart';
import 'package:vote/widgets/question_stats_widget.dart';

typedef _FetchHandler =
    Future<SegmentResult> Function(int questionId, StatsQuery query);
typedef _MetaHandler = Future<StatsMeta> Function();

class _FakeStatsService extends QuestionStatsService {
  _FakeStatsService({required this.onFetch, this.onFetchMeta});

  final _FetchHandler onFetch;
  final _MetaHandler? onFetchMeta;
  final List<_FetchCall> fetchCalls = <_FetchCall>[];
  int metaRequestCount = 0;

  @override
  Future<SegmentResult> fetch(int questionId, StatsQuery query) {
    fetchCalls.add(_FetchCall(questionId: questionId, query: query));
    return onFetch(questionId, query);
  }

  @override
  Future<StatsMeta> fetchMeta() {
    metaRequestCount++;
    final _MetaHandler? handler = onFetchMeta;
    if (handler == null) {
      return Future<StatsMeta>.error(StateError('Unexpected metadata request'));
    }
    return handler();
  }
}

class _FetchCall {
  const _FetchCall({required this.questionId, required this.query});

  final int questionId;
  final StatsQuery query;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuestionStatsWidget loading and charts', () {
    testWidgets('shows overall loading then sorted bars and the total', (
      tester,
    ) async {
      final Completer<SegmentResult> response = Completer<SegmentResult>();
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) => response.future,
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );

      expect(controller.activeState.isLoading, isTrue);
      expect(service.fetchCalls, hasLength(1));
      expect(service.fetchCalls.single.questionId, 42);
      expect(service.fetchCalls.single.query.isOverall, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));

      response.complete(
        SegmentResult.ok(<AnswerStats>[
          _answer(1, 'Yes', 3, 30),
          _answer(2, 'No', 7, 70),
          _answer(3, 'Maybe', 0, 0),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(find.text('7 (70.0%)'), findsOneWidget);
      expect(find.text('3 (30.0%)'), findsOneWidget);
      expect(find.text('0 (0.0%)'), findsOneWidget);
      expect(find.byIcon(Icons.emoji_events), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('No').last).dy,
        lessThan(tester.getTopLeft(find.text('Yes').last).dy),
      );
      expect(
        tester.getTopLeft(find.text('Yes').last).dy,
        lessThan(tester.getTopLeft(find.text('Maybe').last).dy),
      );
    });

    testWidgets('keeps the overall badge while a segment is loading', (
      tester,
    ) async {
      final Completer<SegmentResult> segmentResponse =
          Completer<SegmentResult>();
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) {
          if (query.isOverall) {
            return Future<SegmentResult>.value(_defaultResult());
          }
          return segmentResponse.future;
        },
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );
      await tester.pumpAndSettle();

      await _openFilterSheet(tester);
      await tester.tap(_choiceChip('Male'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(controller.activeQuery.filters, <String, String>{'gender': 'm'});
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(find.text('Gender · Male'), findsOneWidget);

      segmentResponse.complete(
        SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 2, 100)]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('2 votes'), findsOneWidget);
      expect(find.text('2 (100.0%)'), findsOneWidget);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(find.byIcon(Icons.emoji_events), findsNothing);
      expect(service.fetchCalls, hasLength(2));
    });

    testWidgets('switches between bars and donut and repaints the chart', (
      tester,
    ) async {
      final _FakeStatsService service = _serviceReturning(_defaultResult());
      await _pumpStats(tester, service);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Donut'));
      await tester.pumpAndSettle();

      expect(find.text('10'), findsOneWidget);
      expect(find.text('votes'), findsOneWidget);
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('7 (70.0%)'), findsNothing);
      expect(find.byIcon(Icons.emoji_events), findsNothing);

      final CustomPaint customPaint = tester.widget<CustomPaint>(
        _donutPaintFinder().first,
      );
      final CustomPainter painter = customPaint.painter!;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      painter.paint(ui.Canvas(recorder), const ui.Size(160, 160));
      recorder.endRecording();
      expect(painter.shouldRepaint(painter), isTrue);

      await tester.tap(find.byTooltip('Bars'));
      await tester.pumpAndSettle();

      expect(_donutPaintFinder(), findsNothing);
      expect(find.text('7 (70.0%)'), findsOneWidget);
      expect(find.byIcon(Icons.emoji_events), findsOneWidget);
    });

    testWidgets('renders zero-count bars and a zero-total donut safely', (
      tester,
    ) async {
      final _FakeStatsService service = _serviceReturning(
        SegmentResult.ok(<AnswerStats>[
          _answer(1, 'Yes', 0, 0),
          _answer(2, 'No', 0, 0),
        ]),
      );
      await _pumpStats(tester, service);
      await tester.pumpAndSettle();

      expect(find.text('No votes'), findsOneWidget);
      expect(find.text('0 (0.0%)'), findsNWidgets(2));
      expect(find.byIcon(Icons.emoji_events), findsNothing);

      await tester.tap(find.byTooltip('Donut'));
      await tester.pumpAndSettle();

      expect(find.text('0'), findsOneWidget);
      expect(find.text('votes'), findsOneWidget);
      final CustomPainter painter = tester
          .widget<CustomPaint>(_donutPaintFinder().first)
          .painter!;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      expect(
        () => painter.paint(ui.Canvas(recorder), const ui.Size(160, 160)),
        returnsNormally,
      );
      recorder.endRecording();
    });

    testWidgets('refresh clears cached content and renders the new total', (
      tester,
    ) async {
      final Completer<SegmentResult> refreshedResponse =
          Completer<SegmentResult>();
      int requestCount = 0;
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) {
          requestCount++;
          if (requestCount == 1) {
            return Future<SegmentResult>.value(_defaultResult());
          }
          return refreshedResponse.future;
        },
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );
      await tester.pumpAndSettle();
      expect(find.text('10 votes total'), findsOneWidget);

      final Future<void> refresh = controller.refresh();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
      expect(find.text('10 votes total'), findsNothing);

      refreshedResponse.complete(
        SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 5, 100)]),
      );
      await refresh;
      await tester.pumpAndSettle();

      expect(requestCount, 2);
      expect(find.text('5 votes total'), findsOneWidget);
      expect(find.text('5 (100.0%)'), findsOneWidget);
    });
  });

  group('QuestionStatsWidget result states', () {
    testWidgets('renders an empty successful result', (tester) async {
      final _FakeStatsService service = _serviceReturning(
        const SegmentResult.ok(<AnswerStats>[]),
      );
      await _pumpStats(tester, service);
      await tester.pumpAndSettle();

      expect(find.text('No votes yet'), findsOneWidget);
      expect(find.text('No votes'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('renders insufficient data as neutral empty state', (
      tester,
    ) async {
      final _FakeStatsService service = _serviceReturning(
        const SegmentResult.insufficient(),
      );
      await _pumpStats(tester, service);
      await tester.pumpAndSettle();

      expect(
        find.text('Not enough responses yet to show statistics'),
        findsOneWidget,
      );
      expect(find.text('No votes'), findsOneWidget);
      expect(find.text('No votes yet'), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('renders not-available errors without a retry spinner', (
      tester,
    ) async {
      final _FakeStatsService service = _serviceReturning(
        const SegmentResult.error(SegmentErrorKind.notAvailable),
      );
      await _pumpStats(tester, service);
      await tester.pumpAndSettle();

      expect(find.text('Statistics not available'), findsOneWidget);
      expect(find.text('No votes'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('shows error details and retries successfully on refresh', (
      tester,
    ) async {
      final List<SegmentResult> responses = <SegmentResult>[
        const SegmentResult.error(SegmentErrorKind.loadFailed),
        const SegmentResult.error(
          SegmentErrorKind.loadFailed,
          errorDetail: 'Connection reset',
        ),
        _defaultResult(),
      ];
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async =>
            responses.removeAt(0),
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to load statistics'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('No votes'), findsOneWidget);

      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Connection reset'), findsOneWidget);
      expect(find.text('Failed to load statistics'), findsNothing);

      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.text('10 votes total'), findsOneWidget);
      expect(find.text('7 (70.0%)'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(service.fetchCalls, hasLength(3));
    });
  });

  group('QuestionStatsWidget filters and metadata', () {
    testWidgets('uses built-in fallback labels and icons when meta fails', (
      tester,
    ) async {
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async => _defaultResult(),
        onFetchMeta: () async => throw StateError('metadata unavailable'),
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
        loadMeta: true,
      );
      await tester.pumpAndSettle();

      expect(service.metaRequestCount, 1);
      expect(controller.dimensions.map((StatsDimension d) => d.key), <String>[
        'gender',
        'age_bucket',
        'nationality',
        'region',
      ]);
      expect(
        controller.dimensions.map((StatsDimension d) => d.icon),
        <IconData>[
          Icons.people_outline,
          Icons.calendar_today_outlined,
          Icons.public,
          Icons.map_outlined,
        ],
      );

      await _openFilterSheet(tester);
      expect(find.text('Break down the results'), findsOneWidget);
      expect(
        find.text(
          'Combine any number of characteristics. Segments with too few responses stay hidden.',
        ),
        findsOneWidget,
      );
      expect(find.text('Gender'), findsOneWidget);
      expect(find.text('Male'), findsOneWidget);
      expect(find.text('Female'), findsOneWidget);
      expect(find.text('Diverse'), findsOneWidget);
      expect(find.byIcon(Icons.people_outline), findsOneWidget);

      await _closeFilterSheet(tester);
      expect(find.text('Break down the results'), findsNothing);
    });

    testWidgets('combines metadata dimensions with formatted and raw labels', (
      tester,
    ) async {
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async {
          if (query.isOverall) return _defaultResult();
          return SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 4, 100)]);
        },
        onFetchMeta: () async => const StatsMeta(
          ageBucketSize: 10,
          minAnswers: 5,
          dimensions: <String, List<String>>{
            'age_bucket': <String>['20-29'],
            'topic': <String>['raw'],
          },
        ),
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
        loadMeta: true,
      );
      await tester.pumpAndSettle();

      await _openFilterSheet(tester);
      expect(find.text('Age'), findsOneWidget);
      expect(find.text('20–29'), findsOneWidget);
      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(find.text('topic'), findsOneWidget);
      expect(find.text('raw'), findsOneWidget);
      expect(find.byIcon(Icons.label_outline), findsOneWidget);

      await tester.tap(_choiceChip('20–29'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery.filters, <String, String>{
        'age_bucket': '20-29',
      });
      expect(tester.widget<ChoiceChip>(_choiceChip('20–29')).selected, isTrue);
      expect(find.text('Break down the results'), findsOneWidget);

      await tester.tap(_choiceChip('raw'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery.filters, <String, String>{
        'age_bucket': '20-29',
        'topic': 'raw',
      });
      expect(tester.widget<ChoiceChip>(_choiceChip('raw')).selected, isTrue);

      await _closeFilterSheet(tester);
      expect(find.text('Age · 20–29'), findsOneWidget);
      expect(find.text('topic · raw'), findsOneWidget);
      expect(find.text('4 votes'), findsOneWidget);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(service.fetchCalls.last.query.filters, <String, String>{
        'age_bucket': '20-29',
        'topic': 'raw',
      });
    });

    testWidgets('supports chip reopening, value toggling, and deletion', (
      tester,
    ) async {
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async {
          if (query.isOverall) return _defaultResult();
          return SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 4, 100)]);
        },
        onFetchMeta: () async => const StatsMeta(
          ageBucketSize: 10,
          minAnswers: 5,
          dimensions: <String, List<String>>{
            'gender': <String>['m'],
            'nationality': <String>['de'],
          },
        ),
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
        loadMeta: true,
      );
      await tester.pumpAndSettle();

      await _openFilterSheet(tester);
      await tester.tap(_choiceChip('Male'));
      await tester.pumpAndSettle();
      await tester.tap(_choiceChip('DE'));
      await tester.pumpAndSettle();
      await _closeFilterSheet(tester);

      expect(controller.activeQuery.filters, <String, String>{
        'gender': 'm',
        'nationality': 'de',
      });
      expect(find.text('Gender · Male'), findsOneWidget);
      expect(find.text('Nationality · DE'), findsOneWidget);

      await tester.tap(find.text('Gender · Male'));
      await tester.pumpAndSettle();
      expect(find.text('Break down the results'), findsOneWidget);
      await tester.tap(_choiceChip('Male'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery.filters, <String, String>{
        'nationality': 'de',
      });
      expect(tester.widget<ChoiceChip>(_choiceChip('Male')).selected, isFalse);
      await _closeFilterSheet(tester);

      expect(find.text('Gender · Male'), findsNothing);
      expect(find.text('Nationality · DE'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove filter'));
      await tester.pumpAndSettle();

      expect(controller.activeQuery.isOverall, isTrue);
      expect(find.byType(InputChip), findsNothing);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(service.fetchCalls, hasLength(4));
    });

    testWidgets('everyone controls restore cached overall and segment states', (
      tester,
    ) async {
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async {
          if (query.isOverall) return _defaultResult();
          return SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 4, 100)]);
        },
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );
      await tester.pumpAndSettle();
      final StatsQuery male = StatsQuery().withFilter('gender', 'm');

      controller.select(male);
      await tester.pumpAndSettle();
      expect(find.text('4 votes'), findsOneWidget);
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Everyone'))
            .onSelected,
        isNotNull,
      );

      await tester.tap(find.widgetWithText(FilterChip, 'Everyone'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery.isOverall, isTrue);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(service.fetchCalls, hasLength(2));

      await _openFilterSheet(tester);
      await tester.tap(_choiceChip('Male'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery, male);
      expect(find.text('4 votes'), findsOneWidget);
      expect(service.fetchCalls, hasLength(2));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Everyone'));
      await tester.pumpAndSettle();
      expect(controller.activeQuery.isOverall, isTrue);
      expect(find.text('Break down the results'), findsNothing);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(service.fetchCalls, hasLength(2));
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Everyone'))
            .onSelected,
        isNull,
      );
    });

    testWidgets('hides unknown dimensions and shows raw unknown values', (
      tester,
    ) async {
      final StatsQuery query = StatsQuery(
        filters: <String, String>{'gender': 'other', 'mystery': 'x'},
      );
      final _FakeStatsService service = _FakeStatsService(
        onFetch: (int questionId, StatsQuery query) async {
          if (query.isOverall) return _defaultResult();
          return SegmentResult.ok(<AnswerStats>[_answer(1, 'Yes', 1, 100)]);
        },
      );
      final QuestionStatsController controller = await _pumpStats(
        tester,
        service,
      );
      await tester.pumpAndSettle();
      controller.select(query);
      await tester.pumpAndSettle();

      expect(controller.activeQuery, query);
      expect(service.fetchCalls, hasLength(2));
      expect(service.fetchCalls.last.query.filters, query.filters);
      expect(find.text('10 votes total'), findsOneWidget);
      expect(find.text('Gender · other'), findsOneWidget);
      expect(find.textContaining('mystery'), findsNothing);
      expect(find.byType(InputChip), findsOneWidget);
      expect(find.byIcon(Icons.people_outline), findsOneWidget);
    });
  });
}

Future<QuestionStatsController> _pumpStats(
  WidgetTester tester,
  _FakeStatsService service, {
  StatsQuery? query,
  bool loadMeta = false,
}) async {
  final QuestionStatsController controller = QuestionStatsController(
    questionId: 42,
    service: service,
  );
  addTearDown(controller.dispose);
  if (loadMeta) await controller.loadMeta();
  controller.select(query ?? StatsQuery.overall());

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: 600,
              child: QuestionStatsWidget(controller: controller),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

Future<void> _openFilterSheet(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(ActionChip, 'Add filter'));
  await tester.pumpAndSettle();
}

Future<void> _closeFilterSheet(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.close));
  await tester.pumpAndSettle();
}

Finder _choiceChip(String label) => find.widgetWithText(ChoiceChip, label);

Finder _inStats(Finder finder) =>
    find.descendant(of: find.byType(QuestionStatsWidget), matching: finder);

Finder _donutPaintFinder() => _inStats(
  find.byWidgetPredicate(
    (Widget widget) =>
        widget is CustomPaint &&
        widget.size == const Size(160, 160) &&
        widget.painter != null,
  ),
);

_FakeStatsService _serviceReturning(SegmentResult result) {
  return _FakeStatsService(
    onFetch: (int questionId, StatsQuery query) async => result,
  );
}

SegmentResult _defaultResult() => SegmentResult.ok(_defaultAnswers());

List<AnswerStats> _defaultAnswers() => <AnswerStats>[
  _answer(1, 'Yes', 7, 70),
  _answer(2, 'No', 3, 30),
];

AnswerStats _answer(int id, String text, int count, double percent) {
  return AnswerStats(
    answerId: id,
    answerText: text,
    count: count,
    percent: percent,
  );
}
