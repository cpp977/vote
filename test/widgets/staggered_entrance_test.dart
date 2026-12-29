import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:vote/widgets/staggered_entrance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildApp({required Widget child, bool disableAnimations = false}) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(body: Center(child: child)),
      ),
    );
  }

  double opacityOf(WidgetTester tester) {
    final FadeTransition fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(StaggeredEntrance),
        matching: find.byType(FadeTransition),
      ),
    );
    return fade.opacity.value;
  }

  testWidgets('fades and slides the child in after the delay', (tester) async {
    await tester.pumpWidget(
      buildApp(
        child: const StaggeredEntrance(
          delay: Duration(milliseconds: 100),
          child: Text('Item'),
        ),
      ),
    );
    expect(opacityOf(tester), 0);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 125));
    final double mid = opacityOf(tester);
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('starts immediately without a delay', (tester) async {
    await tester.pumpWidget(
      buildApp(child: const StaggeredEntrance(child: Text('Item'))),
    );
    expect(opacityOf(tester), lessThan(1));
    await tester.pump(const Duration(milliseconds: 125));
    expect(opacityOf(tester), greaterThan(0));
    await tester.pumpAndSettle();
    expect(opacityOf(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the child immediately when animations are disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildApp(
        disableAnimations: true,
        child: const StaggeredEntrance(
          delay: Duration(milliseconds: 100),
          child: Text('Item'),
        ),
      ),
    );
    expect(opacityOf(tester), 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancels a pending delay when disposed', (tester) async {
    await tester.pumpWidget(
      buildApp(
        child: const StaggeredEntrance(
          delay: Duration(milliseconds: 100),
          child: Text('Item'),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}
