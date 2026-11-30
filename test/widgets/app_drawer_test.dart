import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/widgets/app_drawer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppDrawer', () {
    testWidgets('offers only the public destinations to a normal user', (
      tester,
    ) async {
      await _openDrawer(tester, isAdmin: false);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsNothing);
      expect(find.text('Users'), findsNothing);
      expect(find.text('Maintenance windows'), findsNothing);
    });

    testWidgets('offers the administrator destinations to an admin', (
      tester,
    ) async {
      await _openDrawer(tester, isAdmin: true);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsOneWidget);
      expect(find.text('Users'), findsOneWidget);
      expect(find.text('Maintenance windows'), findsOneWidget);
    });

    testWidgets('reports the maintenance destination of an admin', (
      tester,
    ) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        isAdmin: true,
        onSelect: (_, route) => routes.add(route),
      );

      await tester.tap(find.text('Maintenance windows'));
      await tester.pumpAndSettle();

      expect(routes, <String>['maintenance']);
    });

    testWidgets('reports the destination of a normal user', (tester) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        isAdmin: false,
        onSelect: (_, route) => routes.add(route),
      );

      await tester.tap(find.text('My Submissions'));
      await tester.pumpAndSettle();

      expect(routes, <String>['submissions']);
    });

    testWidgets('marks the destination the user is viewing', (tester) async {
      await _openDrawer(tester, isAdmin: true, selectedRoute: 'users');

      expect(_tile(tester, 'Users').selected, isTrue);
      expect(_tile(tester, 'Questions').selected, isFalse);
    });

    testWidgets('does not navigate again when the current tile is tapped', (
      tester,
    ) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        isAdmin: false,
        selectedRoute: 'questions',
        onSelect: (_, route) => routes.add(route),
      );

      await tester.tap(find.text('Questions'));
      await tester.pumpAndSettle();

      expect(routes, isEmpty);
    });
  });
}

/// The [ListTile] of the drawer destination labelled [label].
ListTile _tile(WidgetTester tester, String label) {
  return tester.widget<ListTile>(
    find.ancestor(of: find.text(label), matching: find.byType(ListTile)),
  );
}

/// Pumps a host with the drawer open and returns nothing; the drawer is opened
/// through the app bar's leading button, as the pages using it do.
Future<void> _openDrawer(
  WidgetTester tester, {
  required bool isAdmin,
  String selectedRoute = 'questions',
  void Function(BuildContext context, String route)? onSelect,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(
          value: _FakeAuthController(isAdmin: isAdmin),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(),
          drawer: AppDrawer(
            selectedRoute: selectedRoute,
            onSelect: onSelect ?? (_, _) {},
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
}

/// [AuthController] answering only the administrator flag the drawer reads.
class _FakeAuthController extends AuthController {
  _FakeAuthController({required bool isAdmin}) : _admin = isAdmin;

  final bool _admin;

  @override
  bool get isAdmin => _admin;
}
