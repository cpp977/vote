import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/question.dart';
import 'package:vote/widgets/question_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuestionCard', () {
    testWidgets('presents an unanswered question as a prominent action', (
      tester,
    ) async {
      final Question question = _question(
        text: 'Should the city expand its bike lanes?',
        answered: false,
      );
      final List<Question> taps = <Question>[];
      await _pumpCard(tester, question, onTap: () => taps.add(question));

      expect(find.text(question.text), findsOneWidget);
      expect(find.text('Unanswered'), findsOneWidget);
      expect(find.text('Answered'), findsNothing);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_ios), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);

      final Hero hero = tester.widget<Hero>(
        find.descendant(of: find.byType(Card), matching: find.byType(Hero)),
      );
      expect(hero.tag, 'question_text_${question.id}');

      final BuildContext context = tester.element(find.byType(Card));
      final Card card = tester.widget<Card>(find.byType(Card));
      final RoundedRectangleBorder shape =
          card.shape! as RoundedRectangleBorder;
      expect(card.elevation, 3);
      expect(card.color, Theme.of(context).colorScheme.primaryContainer);
      expect(shape.side.color, Theme.of(context).colorScheme.primary);
      expect(shape.side.width, 1.5);

      await tester.tap(find.text(question.text));
      await tester.pump();

      expect(taps, <Question>[question]);
    });

    testWidgets('presents an answered question quietly and truncates long text', (
      tester,
    ) async {
      const String longText =
          'This is a particularly long question that should be limited to two lines';
      final Question question = _question(text: longText, answered: true);
      final List<Question> taps = <Question>[];
      await _pumpCard(tester, question, onTap: () => taps.add(question));

      expect(find.text(longText), findsOneWidget);
      expect(find.text('Answered'), findsOneWidget);
      expect(find.text('Unanswered'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsNothing);

      final Hero hero = tester.widget<Hero>(
        find.descendant(of: find.byType(Card), matching: find.byType(Hero)),
      );
      expect(hero.tag, 'question_text_${question.id}');

      final Text questionText = tester.widget<Text>(find.text(longText));
      expect(questionText.maxLines, 2);
      expect(questionText.overflow, TextOverflow.ellipsis);

      final BuildContext context = tester.element(find.byType(Card));
      final Card card = tester.widget<Card>(find.byType(Card));
      expect(card.elevation, 0);
      expect(card.color, Theme.of(context).colorScheme.surface);

      await tester.tap(find.text(longText));
      await tester.pump();

      expect(taps, <Question>[question]);
    });

    testWidgets('keeps the hero flight enabled by default', (tester) async {
      final Question question = _question(text: 'Question?', answered: false);
      await _pumpCard(tester, question, onTap: () {});

      final HeroMode heroMode = tester.widget<HeroMode>(find.byType(HeroMode));
      expect(heroMode.enabled, isTrue);
    });

    testWidgets(
      'disables the hero flight of an unanswered card when animations are disabled',
      (tester) async {
        final Question question = _question(text: 'Question?', answered: false);
        await _pumpCard(
          tester,
          question,
          onTap: () {},
          disableAnimations: true,
        );

        final HeroMode heroMode = tester.widget<HeroMode>(
          find.byType(HeroMode),
        );
        expect(heroMode.enabled, isFalse);
      },
    );

    testWidgets(
      'disables the hero flight of an answered card when animations are disabled',
      (tester) async {
        final Question question = _question(text: 'Question?', answered: true);
        await _pumpCard(
          tester,
          question,
          onTap: () {},
          disableAnimations: true,
        );

        final HeroMode heroMode = tester.widget<HeroMode>(
          find.byType(HeroMode),
        );
        expect(heroMode.enabled, isFalse);
      },
    );
  });
}

Future<void> _pumpCard(
  WidgetTester tester,
  Question question, {
  required VoidCallback onTap,
  bool disableAnimations = false,
}) {
  return tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: QuestionCard(question: question, onTap: onTap),
            ),
          ),
        ),
      ),
    ),
  );
}

Question _question({required String text, required bool answered}) {
  return Question(
    id: 7,
    text: text,
    categoryId: 1,
    categoryName: 'General',
    language: 'en',
    answered: answered,
  );
}
