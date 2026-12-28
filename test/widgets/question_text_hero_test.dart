import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
}
