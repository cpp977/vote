import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/question.dart';
import 'package:vote/widgets/question_card.dart';
import 'package:vote/widgets/question_text_hero.dart';

void main() {
  testWidgets('blends the text size on push and pop', (tester) async {
    const String text = 'Should the city expand its bike lanes?';

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Hero(
            tag: 'question',
            flightShuttleBuilder: questionTextFlight,
            child: Text(text, style: TextStyle(fontSize: 16)),
          ),
        ),
      ),
    );
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator),
    );

    Future<void> expectBlendedSize() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final Text flying = tester.widget<Text>(find.text(text));
      expect(flying.style!.fontSize, greaterThan(16));
      expect(flying.style!.fontSize, lessThan(24));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => const Scaffold(
          body: Center(
            child: Hero(
              tag: 'question',
              child: Text(text, style: TextStyle(fontSize: 24)),
            ),
          ),
        ),
      ),
    );
    await expectBlendedSize();

    navigator.pop();
    await expectBlendedSize();
  });

  testWidgets(
    'blends the text size through the card when animations are enabled',
    (tester) async {
      const String text = 'Should the city expand its bike lanes?';
      final double sourceSize = await _pumpCardApp(
        tester,
        disableAnimations: false,
      );
      _pushDetailHero(tester);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final Text flying = tester.widget<Text>(find.text(text));
      expect(flying.style!.fontSize, greaterThan(sourceSize));
      expect(flying.style!.fontSize, lessThan(24));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no hero flight through the card when animations are disabled', (
    tester,
  ) async {
    const String text = 'Should the city expand its bike lanes?';
    final double sourceSize = await _pumpCardApp(
      tester,
      disableAnimations: true,
    );
    _pushDetailHero(tester);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Without a flight every visible copy stays at an endpoint size.
    for (final Text t in tester.widgetList<Text>(find.text(text))) {
      final double? size = t.style?.fontSize;
      if (size == null) continue;
      expect(
        size > sourceSize && size < 24,
        isFalse,
        reason: 'blended font size $size despite reduce motion',
      );
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// Pumps a [QuestionCard] for question 7 and returns the card text's font size.
Future<double> _pumpCardApp(
  WidgetTester tester, {
  required bool disableAnimations,
}) async {
  const String text = 'Should the city expand its bike lanes?';
  final Question question = Question(
    id: 7,
    text: text,
    categoryId: 1,
    categoryName: 'General',
    language: 'en',
  );
  await tester.pumpWidget(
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
              child: QuestionCard(question: question, onTap: () {}),
            ),
          ),
        ),
      ),
    ),
  );
  return tester.widget<Text>(find.text(text)).style!.fontSize ?? 16;
}

/// Pushes a detail route whose hero matches the card's tag with a larger text.
void _pushDetailHero(WidgetTester tester) {
  const String text = 'Should the city expand its bike lanes?';
  final NavigatorState navigator = tester.state<NavigatorState>(
    find.byType(Navigator),
  );
  navigator.push(
    MaterialPageRoute<void>(
      builder: (context) => const Scaffold(
        body: Center(
          child: Hero(
            tag: 'question_text_7',
            child: Text(text, style: TextStyle(fontSize: 24)),
          ),
        ),
      ),
    ),
  );
}
