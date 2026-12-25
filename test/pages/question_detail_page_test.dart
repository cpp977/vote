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
import 'package:vote/models/question.dart';
import 'package:vote/models/special_category.dart';
import 'package:vote/pages/question_detail_page.dart';
import 'package:vote/services/navigation_service.dart';

const String _notAuthorizedMessage =
    'Your current role does not allow access to this area.';
const String _answersEndpoint = 'GET /questions/7/answers';
const String _statsEndpoint = 'GET /questions/7/stats';
const String _metaEndpoint = 'GET /stats/meta';
const String _voteEndpoint = 'POST /questions/7/answer';
const String _deleteAnswerEndpoint = 'DELETE /questions/7/answer';
const String _suggestionEndpoint = 'POST /questions/7/answer-submissions';

typedef _EndpointHandler = Future<http.Response> Function(http.Request request);

enum _AdminAction {
  edit('edit'),
  delete('delete');

  const _AdminAction(this.label);

  final String label;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ConfigurationController.resetAppConfiguration();
  });

  tearDown(ConfigurationController.resetAppConfiguration);

  group('QuestionDetailsPage', () {
    for (final UserRole role in <UserRole>[
      UserRole.questionAdmin,
      UserRole.superAdmin,
      UserRole.user,
    ]) {
      _testWidgets('${role.wireName} sees the correct admin actions', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(tester, backend, role: role);
        await _openDetail(tester);

        final Finder edit = _actionButton(_AdminAction.edit);
        final Finder delete = _actionButton(_AdminAction.delete);
        if (role == UserRole.user) {
          expect(edit, findsNothing);
          expect(delete, findsNothing);
        } else {
          expect(edit, findsOneWidget);
          expect(delete, findsOneWidget);
        }
        expect(harness.backend.mutationRequests, isEmpty);
      });
    }

    group('answer loading', () {
      _testWidgets('shows progress and then the empty-answer state', (
        tester,
        backend,
      ) async {
        final Completer<http.Response> response = Completer<http.Response>();
        backend.handlers[_answersEndpoint] = (_) => response.future;
        await _pumpDetail(tester, backend, role: UserRole.user);

        await tester.tap(find.byKey(const Key('open-detail')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(backend.answerRequests, 1);
        expect(find.byType(CircularProgressIndicator), findsWidgets);

        response.complete(_jsonResponse(<Object>[]));
        await tester.pumpAndSettle();

        expect(
          find.text('No answers available for this question.'),
          findsOneWidget,
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Suggest an answer'), findsOneWidget);
      });

      _testWidgets('treats a null answer response as an empty list', (
        tester,
        backend,
      ) async {
        backend.handlers[_answersEndpoint] = (_) async => _jsonResponse(null);
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        final Hero hero = tester.widget<Hero>(find.byType(Hero).first);
        expect(hero.tag, 'question_text_7');

        expect(
          find.text('No answers available for this question.'),
          findsOneWidget,
        );
        expect(find.text('Answer before'), findsNothing);
      });

      for (final int status in <int>[403, 500]) {
        _testWidgets('answers $status shows a recoverable server error', (
          tester,
          backend,
        ) async {
          backend.answerStatus = status;
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
          );
          final int initialRevision = harness.cache.revision;
          await _openDetail(tester);

          expect(find.text('Server returned an error'), findsOneWidget);
          expect(find.text('Answer before'), findsNothing);
          expect(find.byType(QuestionDetailsPage), findsOneWidget);
          expect(harness.cache.revision, initialRevision);
          expect(harness.popResults, isEmpty);
        });
      }

      _testWidgets('malformed answers show the localized server error', (
        tester,
        backend,
      ) async {
        backend.handlers[_answersEndpoint] = (_) async =>
            http.Response('not json', 200);
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(find.text('Server returned an error'), findsOneWidget);
        expect(find.text('Answer before'), findsNothing);
      });

      _testWidgets('an answer timeout shows a localized connectivity error', (
        tester,
        backend,
      ) async {
        backend.handlers[_answersEndpoint] = (_) =>
            Future<http.Response>.error(TimeoutException('slow'));
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(find.text('Connection timed out'), findsOneWidget);
        expect(find.byType(QuestionDetailsPage), findsOneWidget);
      });

      _testWidgets(
        'initial public answers 404 invalidates and pops true without refetching',
        (tester, backend) async {
          backend.answerStatus = 404;
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
          );
          final int initialRevision = harness.cache.revision;

          await tester.tap(find.byKey(const Key('open-detail')));
          await tester.pumpAndSettle();

          expect(harness.cache.revision, initialRevision + 1);
          expect(harness.popResults, <bool?>[true]);
          expect(harness.parentReloads, 1);
          expect(find.byType(QuestionDetailsPage), findsNothing);
          expect(find.text('Question not found'), findsNothing);
          expect(find.text('Parent collection'), findsOneWidget);
          expect(find.text('Parent reloads: 1'), findsOneWidget);
          // The initial requests are expected; self-invalidation must not start
          // another answer/stat load while the detail is popping.
          expect(harness.backend.answerRequests, 1);
          expect(harness.backend.statsRequests, 1);
          expect(harness.backend.metaRequests, 1);
        },
      );
    });

    group('voting', () {
      for (final int status in <int>[200, 201]) {
        _testWidgets('$status vote records the answer and refreshes stats', (
          tester,
          backend,
        ) async {
          backend.voteStatus = status;
          final Completer<http.Response>? delayedResponse = status == 201
              ? Completer<http.Response>()
              : null;
          if (delayedResponse != null) {
            backend.handlers[_voteEndpoint] = (_) => delayedResponse.future;
          }
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
          );
          await _openDetail(tester);
          final int initialRevision = harness.cache.revision;

          if (delayedResponse == null) {
            await _tapAnswer(tester);
          } else {
            await tester.ensureVisible(find.text('Answer before'));
            await tester.tap(find.text('Answer before'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(backend.voteRequests, hasLength(1));
            expect(
              tester.widget<InkWell>(_answerInkWell()).onTap,
              isNull,
              reason: 'a submitting answer must not accept another tap',
            );
            expect(
              find.descendant(
                of: _answerInkWell(),
                matching: find.byType(CircularProgressIndicator),
              ),
              findsOneWidget,
            );
            delayedResponse.complete(_jsonResponse(<String, Object>{}));
            await tester.pumpAndSettle();
          }

          expect(backend.voteRequests, hasLength(1));
          expect(_requestBody(backend.voteRequests.single), <String, Object?>{
            'answer_id': 101,
          });
          expect(
            find.text('Vote for "Answer before" submitted!'),
            findsOneWidget,
          );
          expect(find.byIcon(Icons.check_circle), findsOneWidget);
          expect(
            find.widgetWithText(TextButton, 'Delete Answer'),
            findsOneWidget,
          );
          expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNull);
          expect(harness.questionUpdates, 1);
          expect(harness.cache.revision, initialRevision);
          expect(backend.answerRequests, 1);
          expect(backend.statsRequests, 2);
          expect(find.text('Stats after'), findsWidgets);
          expect(find.text('7 votes total'), findsOneWidget);
          await _clearSnackBars(tester);
        });
      }

      _testWidgets('409 vote marks the question answered without a new vote', (
        tester,
        backend,
      ) async {
        backend.voteStatus = 409;
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);
        final int initialRevision = harness.cache.revision;

        await _tapAnswer(tester);

        expect(
          find.text('You have already answered this question'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(
          find.widgetWithText(TextButton, 'Delete Answer'),
          findsOneWidget,
        );
        expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNotNull);
        expect(harness.questionUpdates, 1);
        expect(harness.cache.revision, initialRevision);
        expect(backend.statsRequests, 1);
        expect(backend.voteRequests, hasLength(1));
        await _clearSnackBars(tester);
      });

      for (final int status in <int>[403, 500]) {
        _testWidgets('$status vote shows failure and re-enables the answer', (
          tester,
          backend,
        ) async {
          backend.voteStatus = status;
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
          );
          await _openDetail(tester);

          await _tapAnswer(tester);

          expect(
            find.text('Failed to submit vote: Server returned an error'),
            findsOneWidget,
          );
          expect(find.byIcon(Icons.check_circle), findsNothing);
          expect(
            find.widgetWithText(TextButton, 'Delete Answer'),
            findsNothing,
          );
          expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNotNull);
          expect(harness.questionUpdates, 0);
          expect(backend.statsRequests, 1);
          await _clearSnackBars(tester);
        });
      }

      _testWidgets('vote transport failure shows a localized error', (
        tester,
        backend,
      ) async {
        backend.handlers[_voteEndpoint] = (_) =>
            Future<http.Response>.error(TimeoutException('slow'));
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);

        await _tapAnswer(tester);

        expect(
          find.text('Failed to submit vote: Connection timed out'),
          findsOneWidget,
        );
        expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNotNull);
        expect(harness.questionUpdates, 0);
        expect(backend.statsRequests, 1);
        await _clearSnackBars(tester);
      });
    });

    group('special-category consent', () {
      final Map<SpecialCategory, String> categories = <SpecialCategory, String>{
        SpecialCategory.racialOrEthnicOrigin: 'Racial or ethnic origin',
        SpecialCategory.politicalOpinion: 'Political opinion',
        SpecialCategory.religiousOrPhilosophicalBelief:
            'Religious or philosophical belief',
        SpecialCategory.tradeUnionMembership: 'Trade union membership',
        SpecialCategory.geneticData: 'Genetic data',
        SpecialCategory.biometricData: 'Biometric data',
        SpecialCategory.health: 'Health',
        SpecialCategory.sexLifeOrOrientation: 'Sex life or sexual orientation',
        SpecialCategory.criminalConvictions: 'Criminal convictions',
      };

      for (final MapEntry<SpecialCategory, String> entry
          in categories.entries) {
        _testWidgets('${entry.key.name} consent can be cancelled', (
          tester,
          backend,
        ) async {
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
            question: _question(specialCategory: entry.key),
          );
          await _openDetail(tester);

          await _tapAnswer(tester);

          expect(find.text('Sensitive question'), findsOneWidget);
          expect(
            find.textContaining('sensitive category "${entry.value}"'),
            findsOneWidget,
          );
          final Finder dialog = find.byType(AlertDialog);
          await tester.tap(
            find.descendant(
              of: dialog,
              matching: find.widgetWithText(TextButton, 'Cancel'),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AlertDialog), findsNothing);
          expect(backend.voteRequests, isEmpty);
          expect(harness.questionUpdates, 0);
          expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNotNull);
        });
      }

      _testWidgets('accepted consent is sent with the vote', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
          question: _question(specialCategory: SpecialCategory.health),
        );
        await _openDetail(tester);

        await _tapAnswer(tester);
        await tester.tap(
          find.widgetWithText(FilledButton, 'I consent and want to answer'),
        );
        await tester.pumpAndSettle();

        expect(backend.voteRequests, hasLength(1));
        expect(_requestBody(backend.voteRequests.single), <String, Object?>{
          'answer_id': 101,
          'special_category_consent': true,
        });
        expect(harness.questionUpdates, 1);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(
          find.text('Vote for "Answer before" submitted!'),
          findsOneWidget,
        );
        await _clearSnackBars(tester);
      });
    });

    group('answer deletion', () {
      _testWidgets(
        'an answered snapshot shows delete and cancel sends nothing',
        (tester, backend) async {
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
            question: _question(answered: true),
          );
          await _openDetail(tester);
          expect(
            find.widgetWithText(TextButton, 'Delete Answer'),
            findsOneWidget,
          );

          await _openDeleteAnswerDialog(tester);
          final Finder dialog = find.byType(AlertDialog);
          await tester.tap(
            find.descendant(
              of: dialog,
              matching: find.widgetWithText(TextButton, 'Cancel'),
            ),
          );
          await tester.pumpAndSettle();

          expect(backend.deleteAnswerRequests, isEmpty);
          expect(harness.questionUpdates, 0);
          expect(
            find.widgetWithText(TextButton, 'Delete Answer'),
            findsOneWidget,
          );
        },
      );

      _testWidgets('successful deletion clears the vote and refreshes stats', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);
        await _tapAnswer(tester);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        await _clearSnackBars(tester);
        final int initialRevision = harness.cache.revision;
        final Completer<http.Response> response = Completer<http.Response>();
        backend.handlers[_deleteAnswerEndpoint] = (_) => response.future;

        await _startDeleteAnswer(tester);

        expect(backend.deleteAnswerRequests, hasLength(1));
        expect(
          find.descendant(
            of: find.byType(QuestionDetailsPage),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        response.complete(_jsonResponse(<String, Object>{}));
        await tester.pumpAndSettle();

        expect(backend.deleteAnswerRequests.single.method, 'DELETE');
        expect(
          backend.deleteAnswerRequests.single.url.path,
          '/questions/7/answer',
        );
        expect(find.text('Answer deleted successfully'), findsOneWidget);
        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.widgetWithText(TextButton, 'Delete Answer'), findsNothing);
        expect(tester.widget<InkWell>(_answerInkWell()).onTap, isNotNull);
        expect(harness.questionUpdates, 2);
        expect(harness.cache.revision, initialRevision);
        expect(backend.answerRequests, 1);
        expect(backend.statsRequests, 3);
        await _clearSnackBars(tester);
      });

      _testWidgets('404 deletion shows failure and keeps delete available', (
        tester,
        backend,
      ) async {
        backend.deleteAnswerStatus = 404;
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
          question: _question(answered: true),
        );
        await _openDetail(tester);

        await _performDeleteAnswer(tester);

        expect(find.text('Failed to delete the answer'), findsOneWidget);
        expect(
          find.widgetWithText(TextButton, 'Delete Answer'),
          findsOneWidget,
        );
        expect(harness.questionUpdates, 0);
        expect(backend.statsRequests, 1);
        await _clearSnackBars(tester);
      });

      for (final int status in <int>[403, 409]) {
        _testWidgets('$status deletion shows the generic failure', (
          tester,
          backend,
        ) async {
          backend.deleteAnswerStatus = status;
          final _Harness harness = await _pumpDetail(
            tester,
            backend,
            role: UserRole.user,
            question: _question(answered: true),
          );
          await _openDetail(tester);

          await _performDeleteAnswer(tester);

          expect(find.text('Failed to delete the answer'), findsOneWidget);
          expect(
            find.widgetWithText(TextButton, 'Delete Answer'),
            findsOneWidget,
          );
          expect(harness.questionUpdates, 0);
          expect(backend.statsRequests, 1);
          await _clearSnackBars(tester);
        });
      }

      _testWidgets('delete transport failure shows the generic failure', (
        tester,
        backend,
      ) async {
        backend.handlers[_deleteAnswerEndpoint] = (_) =>
            Future<http.Response>.error(TimeoutException('slow'));
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
          question: _question(answered: true),
        );
        await _openDetail(tester);

        await _performDeleteAnswer(tester);

        expect(find.text('Failed to delete the answer'), findsOneWidget);
        expect(harness.questionUpdates, 0);
        expect(backend.statsRequests, 1);
        await _clearSnackBars(tester);
      });
    });

    group('answer suggestions and sign-in', () {
      _testWidgets('guest can cancel the sign-in prompt', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
          authenticated: false,
        );
        await _openDetail(tester);

        await _tapSuggestAnswer(tester);
        expect(find.text('Sign in to suggest an answer'), findsOneWidget);
        final Finder dialog = find.byType(AlertDialog);
        await tester.tap(
          find.descendant(
            of: dialog,
            matching: find.widgetWithText(TextButton, 'Cancel'),
          ),
        );
        await tester.pumpAndSettle();

        expect(harness.auth.logoutCalls, 0);
        expect(harness.auth.showLoginPage, isFalse);
        expect(backend.suggestionRequests, isEmpty);
        expect(find.byType(QuestionDetailsPage), findsOneWidget);
      });

      _testWidgets('guest confirmation requests the login page', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
          authenticated: false,
        );
        await _openDetail(tester);

        await _tapSuggestAnswer(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
        await tester.pumpAndSettle();

        expect(harness.auth.logoutCalls, 1);
        expect(harness.auth.showLoginPage, isTrue);
        expect(backend.suggestionRequests, isEmpty);
      });

      _testWidgets('authenticated user submits a trimmed answer suggestion', (
        tester,
        backend,
      ) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);

        await _tapSuggestAnswer(tester);
        expect(find.text('Suggest an Answer'), findsOneWidget);
        expect(find.text('Original question'), findsWidgets);
        await tester.enterText(find.byType(TextFormField), '  Team C  ');
        await tester.tap(find.widgetWithText(FilledButton, 'Submit'));
        await tester.pumpAndSettle();

        expect(backend.suggestionRequests, hasLength(1));
        expect(
          _requestBody(backend.suggestionRequests.single),
          <String, Object?>{'text': 'Team C'},
        );
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          find.text('Answer suggestion submitted for review'),
          findsOneWidget,
        );
        expect(harness.questionUpdates, 0);
        await _clearSnackBars(tester);
      });
    });

    group('statistics interactions', () {
      _testWidgets('switches between donut and bar charts without refetching', (
        tester,
        backend,
      ) async {
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);
        expect(backend.statsRequests, 1);

        await tester.ensureVisible(find.byTooltip('Donut'));
        await tester.tap(find.byTooltip('Donut'));
        await tester.pumpAndSettle();

        expect(find.text('2'), findsOneWidget);
        expect(find.text('votes'), findsOneWidget);
        expect(find.text('2 (100.0%)'), findsNothing);
        expect(backend.statsRequests, 1);

        await tester.tap(find.byTooltip('Bars'));
        await tester.pumpAndSettle();

        expect(find.text('2 (100.0%)'), findsOneWidget);
        expect(find.text('votes'), findsNothing);
        expect(backend.statsRequests, 1);
      });

      _testWidgets(
        'filters a segment and removes it using cached overall stats',
        (tester, backend) async {
          await _pumpDetail(tester, backend, role: UserRole.user);
          await _openDetail(tester);

          await tester.ensureVisible(find.text('Add filter'));
          await tester.tap(find.text('Add filter'));
          await tester.pumpAndSettle();
          expect(find.text('Break down the results'), findsOneWidget);

          final Finder female = find.widgetWithText(ChoiceChip, 'Female');
          await tester.ensureVisible(female);
          await tester.tap(female);
          await tester.pumpAndSettle();

          expect(backend.statsRequests, 2);
          expect(
            backend.statsHttpRequests.last.url.queryParameters,
            <String, String>{'gender': 'w'},
          );
          expect(find.text('Filtered stats'), findsWidgets);
          expect(find.text('3 votes'), findsOneWidget);
          expect(find.text('2 votes total'), findsOneWidget);

          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
          expect(find.text('Gender · Female'), findsOneWidget);
          FilterChip everyone = tester.widget<FilterChip>(
            find.widgetWithText(FilterChip, 'Everyone'),
          );
          expect(everyone.selected, isFalse);
          expect(everyone.onSelected, isNotNull);

          await tester.ensureVisible(find.text('Gender · Female'));
          await tester.tap(find.byTooltip('Remove filter'));
          await tester.pumpAndSettle();

          expect(find.text('Gender · Female'), findsNothing);
          everyone = tester.widget<FilterChip>(
            find.widgetWithText(FilterChip, 'Everyone'),
          );
          expect(everyone.selected, isTrue);
          expect(backend.statsRequests, 2);
          expect(find.text('Stats before'), findsWidgets);
        },
      );

      _testWidgets('404 statistics show the not-available state', (
        tester,
        backend,
      ) async {
        backend.statsStatus = 404;
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(find.text('Statistics not available'), findsOneWidget);
        expect(find.text('No votes'), findsOneWidget);
        expect(find.text('Answer before'), findsOneWidget);
      });

      _testWidgets('500 statistics show the load-failed state', (
        tester,
        backend,
      ) async {
        backend.statsStatus = 500;
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(find.text('Failed to load statistics'), findsOneWidget);
        expect(find.text('No votes'), findsOneWidget);
      });

      _testWidgets('insufficient statistics remain a non-error empty state', (
        tester,
        backend,
      ) async {
        backend.handlers[_statsEndpoint] = (_) async =>
            _jsonResponse(<String, Object>{'status': 'insufficient_data'});
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(
          find.text('Not enough responses yet to show statistics'),
          findsOneWidget,
        );
        expect(find.text('Failed to load statistics'), findsNothing);
        expect(find.text('No votes'), findsOneWidget);
      });

      _testWidgets('empty statistics show no votes yet', (
        tester,
        backend,
      ) async {
        backend.handlers[_statsEndpoint] = (_) async => _jsonResponse(
          <String, Object>{'status': 'ok', 'answers': <Object>[]},
        );
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        expect(find.text('No votes yet'), findsOneWidget);
        expect(find.text('No votes'), findsOneWidget);
      });

      _testWidgets('metadata failure keeps the built-in filter dimensions', (
        tester,
        backend,
      ) async {
        backend.metaStatus = 500;
        await _pumpDetail(tester, backend, role: UserRole.user);
        await _openDetail(tester);

        await tester.ensureVisible(find.text('Add filter'));
        await tester.tap(find.text('Add filter'));
        await tester.pumpAndSettle();

        expect(find.text('Gender'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Female'), findsOneWidget);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Everyone'));
        await tester.pumpAndSettle();
        expect(find.text('Break down the results'), findsNothing);
        expect(backend.statsRequests, 1);
        expect(backend.metaRequests, 1);
      });
    });

    group('admin outcomes', () {
      for (final _AdminAction action in _AdminAction.values) {
        _testWidgets(
          'successful ${action.label} invalidates the question cache',
          (tester, backend) async {
            final _Harness harness = await _pumpDetail(tester, backend);
            await _openDetail(tester);
            final int initialRevision = harness.cache.revision;

            await _performAction(tester, action);

            expect(harness.cache.revision, initialRevision + 1);
            expect(harness.popResults, <bool?>[true]);
            expect(harness.parentReloads, 1);
            expect(find.byType(QuestionDetailsPage), findsNothing);
            expect(find.text('Parent collection'), findsOneWidget);
            expect(find.text('Parent reloads: 1'), findsOneWidget);
            expect(harness.backend.mutationRequests, hasLength(1));
            _expectMutationRequest(harness.backend, action);
            await _clearSnackBars(tester);
          },
        );

        _testWidgets(
          '404 ${action.label} invalidates and pops true for parent reload',
          (tester, backend) async {
            backend.mutationStatus = 404;
            final _Harness harness = await _pumpDetail(tester, backend);
            await _openDetail(tester);
            final int initialRevision = harness.cache.revision;

            await _performAction(tester, action);

            expect(harness.cache.revision, initialRevision + 1);
            expect(harness.popResults, <bool?>[true]);
            expect(harness.parentReloads, 1);
            expect(find.byType(QuestionDetailsPage), findsNothing);
            expect(find.text('Parent collection'), findsOneWidget);
            expect(find.text('Parent reloads: 1'), findsOneWidget);
            expect(harness.backend.mutationRequests, hasLength(1));
            _expectMutationRequest(harness.backend, action);
            expect(harness.backend.answerRequests, 1);
            expect(harness.backend.statsRequests, 1);
            expect(harness.backend.metaRequests, 1);
          },
        );

        _testWidgets(
          '403 ${action.label} shows not authorized without logout',
          (tester, backend) async {
            backend.mutationStatus = 403;
            final _Harness harness = await _pumpDetail(tester, backend);
            await _openDetail(tester);
            final int initialRevision = harness.cache.revision;

            await _performAction(tester, action);

            expect(find.text(_notAuthorizedMessage), findsOneWidget);
            expect(find.byType(QuestionDetailsPage), findsOneWidget);
            expect(find.text('Parent collection'), findsNothing);
            expect(harness.auth.logoutCalls, 0);
            expect(harness.auth.showLoginPage, isFalse);
            expect(harness.cache.revision, initialRevision);
            expect(harness.popResults, isEmpty);
            expect(harness.parentReloads, 0);
            expect(harness.backend.mutationRequests, hasLength(1));
            await _clearSnackBars(tester);
          },
        );

        _testWidgets('409 ${action.label} shows its failure without popping', (
          tester,
          backend,
        ) async {
          backend.mutationStatus = 409;
          final _Harness harness = await _pumpDetail(tester, backend);
          await _openDetail(tester);
          final int initialRevision = harness.cache.revision;

          await _performAction(tester, action);

          expect(find.text(_adminFailureMessage(action)), findsOneWidget);
          expect(find.byType(QuestionDetailsPage), findsOneWidget);
          expect(harness.auth.logoutCalls, 0);
          expect(harness.cache.revision, initialRevision);
          expect(harness.popResults, isEmpty);
          expect(harness.backend.mutationRequests, hasLength(1));
          await _clearSnackBars(tester);
        });

        _testWidgets('cancelling ${action.label} sends no mutation', (
          tester,
          backend,
        ) async {
          final _Harness harness = await _pumpDetail(tester, backend);
          await _openDetail(tester);
          final int initialRevision = harness.cache.revision;

          await tester.tap(_actionButton(action));
          await tester.pumpAndSettle();
          final Finder dialog = find.byType(AlertDialog);
          expect(dialog, findsOneWidget);
          await tester.tap(
            find.descendant(
              of: dialog,
              matching: find.widgetWithText(TextButton, 'Cancel'),
            ),
          );
          await tester.pumpAndSettle();

          expect(harness.backend.mutationRequests, isEmpty);
          expect(harness.cache.revision, initialRevision);
          expect(harness.popResults, isEmpty);
          expect(find.byType(QuestionDetailsPage), findsOneWidget);
        });

        _testWidgets(
          '${action.label} exposes progress and recovers from transport errors',
          (tester, backend) async {
            final Completer<http.Response> response =
                Completer<http.Response>();
            backend.handlers[_mutationEndpoint(action)] = (_) =>
                response.future;
            final _Harness harness = await _pumpDetail(tester, backend);
            await _openDetail(tester);
            final int initialRevision = harness.cache.revision;

            await _startAction(tester, action);

            expect(harness.backend.mutationRequests, hasLength(1));
            final Finder button = _actionIconButton(action);
            expect(tester.widget<IconButton>(button).onPressed, isNull);
            expect(
              find.descendant(
                of: button,
                matching: find.byType(CircularProgressIndicator),
              ),
              findsOneWidget,
            );

            response.completeError(TimeoutException('slow'));
            await tester.pumpAndSettle();

            expect(find.text(_adminFailureMessage(action)), findsOneWidget);
            expect(tester.widget<IconButton>(button).onPressed, isNotNull);
            expect(harness.cache.revision, initialRevision);
            expect(harness.popResults, isEmpty);
            expect(harness.auth.logoutCalls, 0);
            await _clearSnackBars(tester);
          },
        );
      }
    });

    _testWidgets('401 responses handle every workflow in one auth zone', (
      tester,
      backend,
    ) async {
      // AuthMiddleware coordinates refreshes process-wide. Keeping these
      // scenarios in one fake-async zone avoids leaking that coordinator or
      // TokenStorage's mutation tail into an unrelated test zone.
      _Harness? activeHarness;
      addTearDown(() async {
        final _Harness? harness = activeHarness;
        if (harness != null) await _unmountDetail(tester, harness);
      });

      Future<_Harness> pump({
        UserRole role = UserRole.user,
        Question? question,
      }) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        ConfigurationController.resetAppConfiguration();
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: role,
          question: question,
          registerTeardown: false,
        );
        activeHarness = harness;
        return harness;
      }

      Future<void> cleanUp(_Harness harness) async {
        await _unmountDetail(tester, harness);
        if (identical(activeHarness, harness)) activeHarness = null;
      }

      backend.answerStatus = 401;
      _Harness harness = await pump();
      int initialRevision = harness.cache.revision;
      await _pushDetail(tester);
      _expectLogin();
      expect(backend.answerRequests, 1, reason: 'answers 401');
      expect(harness.cache.revision, initialRevision);
      expect(harness.parentReloads, 0);
      await cleanUp(harness);

      backend.reset();
      backend.voteStatus = 401;
      harness = await pump();
      await _openDetail(tester);
      await _tapAnswer(tester);
      _expectLogin();
      expect(backend.voteRequests, hasLength(1), reason: 'vote 401');
      expect(harness.questionUpdates, 0);
      await cleanUp(harness);

      backend.reset();
      backend.deleteAnswerStatus = 401;
      harness = await pump(question: _question(answered: true));
      await _openDetail(tester);
      await _performDeleteAnswer(tester);
      _expectLogin();
      expect(
        backend.deleteAnswerRequests,
        hasLength(1),
        reason: 'delete answer 401',
      );
      expect(harness.questionUpdates, 0);
      await cleanUp(harness);

      backend.reset();
      backend.suggestionStatus = 401;
      harness = await pump();
      await _openDetail(tester);
      await _tapSuggestAnswer(tester);
      await tester.enterText(find.byType(TextFormField), 'Team C');
      await tester.tap(find.widgetWithText(FilledButton, 'Submit'));
      await tester.pumpAndSettle();
      expect(backend.suggestionRequests, hasLength(1));
      expect(find.byType(AlertDialog), findsNothing);
      expect(harness.auth.logoutCalls, 1, reason: 'suggestion 401');
      expect(harness.auth.showLoginPage, isTrue);
      await cleanUp(harness);

      backend.reset();
      backend.statsStatus = 401;
      harness = await pump();
      await _pushDetail(tester);
      _expectLogin();
      expect(backend.statsRequests, 1, reason: 'statistics 401');
      expect(backend.answerRequests, 1);
      await cleanUp(harness);

      for (final _AdminAction action in _AdminAction.values) {
        backend.reset();
        backend.mutationStatus = 401;
        harness = await pump(role: UserRole.questionAdmin);
        await _openDetail(tester);
        initialRevision = harness.cache.revision;
        await _performAction(tester, action);
        expect(harness.auth.logoutCalls, 1, reason: '${action.label} 401');
        expect(harness.auth.showLoginPage, isTrue);
        expect(harness.cache.revision, initialRevision);
        expect(harness.popResults, isEmpty);
        expect(harness.parentReloads, 0);
        expect(backend.mutationRequests, hasLength(1));
        expect(find.byType(QuestionDetailsPage), findsOneWidget);
        await cleanUp(harness);
      }
    });

    _testWidgets(
      'cache revision refreshes answers and stats on the mounted detail',
      (tester, backend) async {
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);

        expect(find.text('Answer before'), findsOneWidget);
        expect(find.text('Stats before'), findsWidgets);
        expect(find.text('2 votes total'), findsOneWidget);
        expect(harness.backend.answerRequests, 1);
        expect(harness.backend.statsRequests, 1);
        final State<QuestionDetailsPage> mountedState = tester.state(
          find.byType(QuestionDetailsPage),
        );

        harness.cache.invalidate();
        await tester.pumpAndSettle();

        expect(
          identical(
            mountedState,
            tester.state(find.byType(QuestionDetailsPage)),
          ),
          isTrue,
        );
        expect(harness.backend.answerRequests, 2);
        expect(harness.backend.statsRequests, 2);
        expect(harness.backend.metaRequests, 1);
        expect(find.text('Answer after'), findsOneWidget);
        expect(find.text('Stats after'), findsWidgets);
        expect(find.text('7 votes total'), findsOneWidget);
        expect(find.text('Answer before'), findsNothing);
        expect(find.text('Stats before'), findsNothing);
        expect(find.text('2 votes total'), findsNothing);
      },
    );

    _testWidgets(
      'cache invalidation retries failed answers and refreshes stats',
      (tester, backend) async {
        backend.answerStatus = 500;
        final _Harness harness = await _pumpDetail(
          tester,
          backend,
          role: UserRole.user,
        );
        await _openDetail(tester);
        expect(find.text('Server returned an error'), findsOneWidget);
        final int initialRevision = harness.cache.revision;
        backend.answerStatus = 200;

        harness.cache.invalidate();
        await tester.pumpAndSettle();

        expect(harness.cache.revision, initialRevision + 1);
        expect(backend.answerRequests, 2);
        expect(backend.statsRequests, 2);
        expect(backend.metaRequests, 1);
        expect(find.text('Server returned an error'), findsNothing);
        expect(find.text('Answer after'), findsOneWidget);
        expect(find.text('Stats after'), findsWidgets);
      },
    );
  });
}

/// Keeps the complete test in the mock-client zone because the page creates
/// its own [AuthMiddleware], [AdminService], and statistics service.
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

Future<void> _unmountDetail(WidgetTester tester, _Harness harness) async {
  await _clearSnackBars(tester);
  // Unmount the page before disposing the provider-owned controllers.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  harness.dispose();
}

Future<_Harness> _pumpDetail(
  WidgetTester tester,
  _FakeBackend backend, {
  UserRole role = UserRole.questionAdmin,
  bool authenticated = true,
  Question? question,
  bool registerTeardown = true,
}) async {
  final _FakeAuthController auth = _FakeAuthController(
    role: role,
    isAuthenticated: authenticated,
  );
  final QuestionCacheController cache = QuestionCacheController();
  final ConfigurationController configuration = ConfigurationController();
  final _Harness harness = _Harness(backend, auth, cache, configuration);
  final Question detailQuestion = question ?? _question();

  if (registerTeardown) {
    addTearDown(() => _unmountDetail(tester, harness));
  }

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
        navigatorKey: NavigationService.navigatorKey,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routes: <String, WidgetBuilder>{
          '/login': (_) => const Scaffold(body: Text('Login destination')),
        },
        home: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return Scaffold(
              body: Column(
                children: [
                  const Text('Parent collection'),
                  Text('Parent reloads: ${harness.parentReloads}'),
                  FilledButton(
                    key: const Key('open-detail'),
                    onPressed: () async {
                      final bool? result = await Navigator.of(context)
                          .push<bool>(
                            MaterialPageRoute<bool>(
                              builder: (BuildContext _) => QuestionDetailsPage(
                                question: detailQuestion,
                                onQuestionUpdated: () {
                                  harness.questionUpdates++;
                                },
                              ),
                            ),
                          );
                      harness.popResults.add(result);
                      if (result == true) {
                        setState(() => harness.parentReloads++);
                      }
                    },
                    child: const Text('Open detail'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Question _question({
  SpecialCategory specialCategory = SpecialCategory.none,
  bool answered = false,
}) {
  return Question(
    id: 7,
    text: 'Original question',
    categoryId: 1,
    categoryName: 'General',
    language: 'en',
    specialCategory: specialCategory,
    answered: answered,
  );
}

Future<void> _pushDetail(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('open-detail')));
  await tester.pumpAndSettle();
}

Future<void> _openDetail(WidgetTester tester) async {
  await _pushDetail(tester);
  expect(find.byType(QuestionDetailsPage), findsOneWidget);
}

void _expectLogin() {
  expect(find.text('Login destination'), findsOneWidget);
  expect(find.byType(QuestionDetailsPage), findsNothing);
}

Finder _actionButton(_AdminAction action) {
  return find.byTooltip(
    action == _AdminAction.edit ? 'Change Question' : 'Delete Question',
  );
}

Finder _actionIconButton(_AdminAction action) {
  return find.ancestor(
    of: _actionButton(action),
    matching: find.byType(IconButton),
  );
}

String _mutationEndpoint(_AdminAction action) {
  return action == _AdminAction.edit
      ? 'PATCH /admin/questions/7/change'
      : 'POST /admin/questions/7/delete';
}

String _adminFailureMessage(_AdminAction action) {
  return action == _AdminAction.edit
      ? 'Failed to change the question text'
      : 'Failed to delete the question';
}

Future<void> _startAction(WidgetTester tester, _AdminAction action) async {
  await tester.tap(_actionButton(action));
  await tester.pumpAndSettle();

  final Finder dialog = find.byType(AlertDialog);
  expect(dialog, findsOneWidget);
  if (action == _AdminAction.edit) {
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '  Updated question  ',
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Change Question'),
      ),
    );
  } else {
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Delete Question'),
      ),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _performAction(WidgetTester tester, _AdminAction action) async {
  await _startAction(tester, action);
  await tester.pumpAndSettle();
}

void _expectMutationRequest(_FakeBackend backend, _AdminAction action) {
  final http.Request request = backend.mutationRequests.single;
  if (action == _AdminAction.edit) {
    expect(request.method, 'PATCH');
    expect(request.url.path, '/admin/questions/7/change');
    expect(jsonDecode(request.body), <String, Object?>{
      'text': 'Updated question',
    });
  } else {
    expect(request.method, 'POST');
    expect(request.url.path, '/admin/questions/7/delete');
  }
}

Finder _answerInkWell() {
  return find
      .ancestor(of: find.text('Answer before'), matching: find.byType(InkWell))
      .first;
}

Future<void> _tapAnswer(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Answer before'));
  await tester.tap(find.text('Answer before'));
  await tester.pumpAndSettle();
}

Future<void> _openDeleteAnswerDialog(WidgetTester tester) async {
  final Finder delete = find.widgetWithText(TextButton, 'Delete Answer').first;
  await tester.ensureVisible(delete);
  await tester.tap(delete);
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
}

Future<void> _startDeleteAnswer(WidgetTester tester) async {
  await _openDeleteAnswerDialog(tester);
  final Finder dialog = find.byType(AlertDialog);
  await tester.tap(
    find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Delete Answer'),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _performDeleteAnswer(WidgetTester tester) async {
  await _startDeleteAnswer(tester);
  await tester.pumpAndSettle();
}

Future<void> _tapSuggestAnswer(WidgetTester tester) async {
  final Finder suggest = find.widgetWithText(
    OutlinedButton,
    'Suggest an answer',
  );
  await tester.ensureVisible(suggest);
  await tester.tap(suggest);
  await tester.pumpAndSettle();
}

Map<String, Object?> _requestBody(http.Request request) {
  return jsonDecode(request.body) as Map<String, Object?>;
}

http.Response _jsonResponse(Object? body, [int statusCode = 200]) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: <String, String>{'content-type': 'application/json'},
  );
}

Future<void> _clearSnackBars(WidgetTester tester) async {
  final Finder messenger = find.byType(ScaffoldMessenger);
  if (messenger.evaluate().isEmpty) return;
  tester.state<ScaffoldMessengerState>(messenger.first).clearSnackBars();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

class _Harness {
  _Harness(this.backend, this.auth, this.cache, this.configuration);

  final _FakeBackend backend;
  final _FakeAuthController auth;
  final QuestionCacheController cache;
  final ConfigurationController configuration;
  final List<bool?> popResults = <bool?>[];
  int parentReloads = 0;
  int questionUpdates = 0;

  void dispose() {
    auth.dispose();
    cache.dispose();
    configuration.dispose();
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController({required this.role, required this.isAuthenticated});

  @override
  final UserRole role;

  @override
  final bool isAuthenticated;

  int logoutCalls = 0;
  bool _showLoginPage = false;

  @override
  bool get isLoading => false;

  @override
  bool get isAccountLocked => false;

  @override
  bool get showLoginPage => _showLoginPage;

  @override
  bool get canModerateQuestions =>
      isAuthenticated &&
      (role == UserRole.questionAdmin || role == UserRole.superAdmin);

  @override
  bool get isSuperAdmin => isAuthenticated && role == UserRole.superAdmin;

  @override
  Future<void> logout({bool showLoginPage = false}) async {
    logoutCalls++;
    _showLoginPage = showLoginPage;
  }
}

class _FakeBackend {
  final List<http.Request> requests = <http.Request>[];
  final List<http.Request> statsHttpRequests = <http.Request>[];
  final Map<String, _EndpointHandler> handlers = <String, _EndpointHandler>{};
  int mutationStatus = 200;
  int answerStatus = 200;
  int voteStatus = 200;
  int deleteAnswerStatus = 200;
  int statsStatus = 200;
  int metaStatus = 200;
  int suggestionStatus = 201;
  int answerRequests = 0;
  int statsRequests = 0;
  int metaRequests = 0;

  void reset() {
    requests.clear();
    statsHttpRequests.clear();
    handlers.clear();
    mutationStatus = 200;
    answerStatus = 200;
    voteStatus = 200;
    deleteAnswerStatus = 200;
    statsStatus = 200;
    metaStatus = 200;
    suggestionStatus = 201;
    answerRequests = 0;
    statsRequests = 0;
    metaRequests = 0;
  }

  List<http.Request> get mutationRequests => requests
      .where(
        (http.Request request) =>
            request.url.path == '/admin/questions/7/change' ||
            request.url.path == '/admin/questions/7/delete',
      )
      .toList();

  List<http.Request> get voteRequests => _requestsFor(_voteEndpoint);

  List<http.Request> get deleteAnswerRequests =>
      _requestsFor(_deleteAnswerEndpoint);

  List<http.Request> get suggestionRequests =>
      _requestsFor(_suggestionEndpoint);

  List<http.Request> _requestsFor(String endpoint) {
    return requests.where((http.Request request) {
      return '${request.method} ${request.url.path}' == endpoint;
    }).toList();
  }

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final String path = request.url.path;
    final String endpoint = '${request.method} $path';

    if (endpoint == _answersEndpoint) {
      answerRequests++;
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      if (answerStatus != 200) {
        return _jsonResponse(<String, Object>{
          'error': 'answers failed',
        }, answerStatus);
      }
      final bool refreshed = answerRequests > 1;
      return _jsonResponse(<Map<String, Object>>[
        <String, Object>{
          'id': 101,
          'question_id': 7,
          'text': refreshed ? 'Answer after' : 'Answer before',
        },
      ]);
    }
    if (endpoint == _statsEndpoint) {
      statsRequests++;
      statsHttpRequests.add(request);
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      if (statsStatus != 200) {
        return _jsonResponse(<String, Object>{
          'error': 'stats failed',
        }, statsStatus);
      }
      final bool refreshed = statsRequests > 1;
      final bool filtered = request.url.queryParameters.isNotEmpty;
      return _jsonResponse(<String, Object>{
        'status': 'ok',
        'answers': <Map<String, Object>>[
          <String, Object>{
            'answer_id': 101,
            'answer_text': filtered
                ? 'Filtered stats'
                : refreshed
                ? 'Stats after'
                : 'Stats before',
            'count': filtered
                ? 3
                : refreshed
                ? 7
                : 2,
            'percent': 100,
          },
        ],
      });
    }
    if (endpoint == _metaEndpoint) {
      metaRequests++;
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      if (metaStatus != 200) {
        return _jsonResponse(<String, Object>{
          'error': 'meta failed',
        }, metaStatus);
      }
      return _jsonResponse(<String, Object>{
        'age_bucket_size': 10,
        'min_answers': 5,
        'dimensions': <Object>[
          <String, Object>{
            'key': 'gender',
            'values': <String>['m', 'w', 'd'],
          },
          <String, Object>{
            'key': 'region',
            'values': <String>['DE-BE'],
          },
        ],
      });
    }
    if (endpoint == _voteEndpoint) {
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      return _jsonResponse(<String, Object>{
        'error': 'vote failed',
      }, voteStatus);
    }
    if (endpoint == _deleteAnswerEndpoint) {
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      return _jsonResponse(<String, Object>{
        'error': 'delete answer failed',
      }, deleteAnswerStatus);
    }
    if (endpoint == _suggestionEndpoint) {
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      if (suggestionStatus != 201) {
        return _jsonResponse(<String, Object>{
          'error': 'suggestion failed',
        }, suggestionStatus);
      }
      return _jsonResponse(<String, Object>{
        'id': 55,
        'question_id': 7,
        'question_text': 'Original question',
        'text': 'Team C',
        'language': 'en',
        'submission_status': 'pending',
        'created_at': '',
      }, suggestionStatus);
    }
    if (endpoint == 'PATCH /admin/questions/7/change' ||
        endpoint == 'POST /admin/questions/7/delete') {
      final _EndpointHandler? handler = handlers[endpoint];
      if (handler != null) return handler(request);
      return _jsonResponse(<String, Object>{
        'error': 'mutation failed',
      }, mutationStatus);
    }
    return _jsonResponse(<String, String>{
      'error': 'Unexpected request: ${request.method} $path',
    }, 500);
  }
}
