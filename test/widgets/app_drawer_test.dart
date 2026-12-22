import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/models/auth_models.dart';
import 'package:vote/widgets/app_drawer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppDrawer', () {
    testWidgets('offers no admin entries to a regular user', (tester) async {
      await _openDrawer(tester, role: UserRole.user);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsNothing);
      expect(find.text('Users'), findsNothing);
      expect(find.text('Maintenance windows'), findsNothing);
    });

    testWidgets('offers only review to a question admin', (tester) async {
      await _openDrawer(tester, role: UserRole.questionAdmin);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsOneWidget);
      expect(find.text('Users'), findsNothing);
      expect(find.text('Maintenance windows'), findsNothing);
    });

    testWidgets('offers every admin entry to a super admin', (tester) async {
      await _openDrawer(tester, role: UserRole.superAdmin);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsOneWidget);
      expect(find.text('Users'), findsOneWidget);
      expect(find.text('Maintenance windows'), findsOneWidget);
    });

    testWidgets('offers no admin entries when the role is missing', (
      tester,
    ) async {
      await _openDrawer(tester, role: null);

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsNothing);
      expect(find.text('Users'), findsNothing);
      expect(find.text('Maintenance windows'), findsNothing);
    });

    testWidgets('offers no admin entries for an unknown role', (tester) async {
      await _openDrawer(tester, role: UserRole.tryParse('unknown'));

      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('My Submissions'), findsOneWidget);
      expect(find.text('Review Queue'), findsNothing);
      expect(find.text('Users'), findsNothing);
      expect(find.text('Maintenance windows'), findsNothing);
    });

    testWidgets('reports the maintenance destination of a super admin', (
      tester,
    ) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        role: UserRole.superAdmin,
        onSelect: (_, route) => routes.add(route),
      );

      await tester.tap(find.text('Maintenance windows'));
      await tester.pumpAndSettle();

      expect(routes, <String>['maintenance']);
    });

    testWidgets('reports the destination of a regular user', (tester) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        role: UserRole.user,
        onSelect: (_, route) => routes.add(route),
      );

      await tester.tap(find.text('My Submissions'));
      await tester.pumpAndSettle();

      expect(routes, <String>['submissions']);
    });

    testWidgets('marks the destination the user is viewing', (tester) async {
      await _openDrawer(
        tester,
        role: UserRole.superAdmin,
        selectedRoute: 'users',
      );

      expect(_tile(tester, 'Users').selected, isTrue);
      expect(_tile(tester, 'Questions').selected, isFalse);
    });

    testWidgets('does not navigate again when the current tile is tapped', (
      tester,
    ) async {
      final List<String> routes = <String>[];
      await _openDrawer(
        tester,
        role: UserRole.user,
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
  required UserRole? role,
  String selectedRoute = 'questions',
  void Function(BuildContext context, String route)? onSelect,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(
          value: _FakeAuthController(role: role),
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

/// [AuthController] exposing an explicit, nullable role and its capabilities.
class _FakeAuthController extends AuthController {
  _FakeAuthController({required this.role});

  @override
  final UserRole? role;

  @override
  bool get canModerateQuestions =>
      role == UserRole.questionAdmin || role == UserRole.superAdmin;

  @override
  bool get isSuperAdmin => role == UserRole.superAdmin;
}
