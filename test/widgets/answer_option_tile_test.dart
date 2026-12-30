import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/widgets/answer_option_tile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildApp({
    required AnswerOptionTile tile,
    bool disableAnimations = false,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(body: Center(child: tile)),
      ),
    );
  }

  AnswerOptionTile tile({
    required String text,
    bool isVoted = false,
    bool isSubmitting = false,
    required VoidCallback onVote,
  }) {
    return AnswerOptionTile(
      text: text,
      isVoted: isVoted,
      isSubmitting: isSubmitting,
      onVote: onVote,
    );
  }

  double scaleOf(WidgetTester tester) {
    final ScaleTransition scale = tester.widget<ScaleTransition>(
      find.descendant(
        of: find.byType(AnswerOptionTile),
        matching: find.byType(ScaleTransition),
      ),
    );
    return scale.scale.value;
  }

  testWidgets('pulses while pressed and releases back', (tester) async {
    await tester.pumpWidget(
      buildApp(
        tile: tile(text: 'Option A', onVote: () {}),
      ),
    );
    expect(scaleOf(tester), 1);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(AnswerOptionTile)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(scaleOf(tester), greaterThan(1));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no pulse when animations are disabled', (tester) async {
    await tester.pumpWidget(
      buildApp(
        disableAnimations: true,
        tile: tile(text: 'Option A', onVote: () {}),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(AnswerOptionTile)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(scaleOf(tester), 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('calls onVote on tap and not when already voted', (tester) async {
    var votes = 0;
    await tester.pumpWidget(
      buildApp(
        tile: tile(text: 'Option A', onVote: () => votes++),
      ),
    );
    await tester.tap(find.byType(AnswerOptionTile));
    expect(votes, 1);

    await tester.pumpWidget(
      buildApp(
        tile: tile(text: 'Option A', isVoted: true, onVote: () => votes++),
      ),
    );
    await tester.tap(find.byType(AnswerOptionTile));
    expect(votes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the voted colors after the transition', (tester) async {
    await tester.pumpWidget(
      buildApp(
        tile: tile(text: 'Option A', isVoted: true, onVote: () {}),
      ),
    );
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.byType(AnswerOptionTile));
    final colorScheme = Theme.of(context).colorScheme;
    final AnimatedContainer background = tester.widget<AnimatedContainer>(
      find.byWidgetPredicate((Widget w) {
        return w is AnimatedContainer && w.padding == const EdgeInsets.all(16);
      }),
    );
    final BoxDecoration decoration = background.decoration! as BoxDecoration;
    expect(
      decoration.color,
      colorScheme.primaryContainer.withValues(alpha: 0.4),
    );
    expect(tester.takeException(), isNull);
  });
}
