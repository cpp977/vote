import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/question.dart';
import 'package:vote/utils/constants.dart';
import 'package:vote/widgets/category_section.dart';
import 'package:vote/widgets/question_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CategorySection', () {
    testWidgets('displays its category and returns the tapped question', (
      tester,
    ) async {
      final Question first = _question(id: 1, text: 'First question');
      final Question second = _question(
        id: 2,
        text: 'Second question',
        answered: true,
      );
      final List<Question> taps = <Question>[];

      await _pumpSection(
        tester,
        categoryName: 'General',
        questions: <Question>[first, second],
        onQuestionTap: taps.add,
      );

      expect(find.text('General'), findsOneWidget);
      expect(find.byType(QuestionCard), findsNWidgets(2));
      expect(
        tester
            .widgetList<QuestionCard>(find.byType(QuestionCard))
            .map((QuestionCard card) => card.question)
            .toList(),
        <Question>[first, second],
      );
      expect(find.text('First question'), findsOneWidget);
      expect(find.text('Second question'), findsOneWidget);

      await tester.ensureVisible(find.text('Second question'));
      await tester.tap(find.text('Second question'));
      await tester.pump();

      expect(taps, <Question>[second]);
    });

    testWidgets('localizes the backend uncategorized fallback', (tester) async {
      final Question question = _question(
        id: 3,
        text: 'Uncategorized question',
        categoryName: uncategorizedFallback,
      );

      await _pumpSection(
        tester,
        categoryName: uncategorizedFallback,
        questions: <Question>[question],
        onQuestionTap: (_) {},
        locale: const Locale('de'),
      );

      expect(find.text('Ohne Kategorie'), findsOneWidget);
      expect(find.text(uncategorizedFallback), findsNothing);
      expect(find.text('Uncategorized question'), findsOneWidget);
    });
  });
}

Future<void> _pumpSection(
  WidgetTester tester, {
  required String categoryName,
  required List<Question> questions,
  required void Function(Question) onQuestionTap,
  Locale locale = const Locale('en'),
}) {
  return tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: CategorySection(
            categoryName: categoryName,
            questions: questions,
            onQuestionTap: onQuestionTap,
          ),
        ),
      ),
    ),
  );
}

Question _question({
  required int id,
  required String text,
  String categoryName = 'General',
  bool answered = false,
}) {
  return Question(
    id: id,
    text: text,
    categoryId: 1,
    categoryName: categoryName,
    language: 'en',
    answered: answered,
  );
}
