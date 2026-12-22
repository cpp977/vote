import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:vote/controllers/auth_controller.dart';
import 'package:vote/controllers/configuration_controller.dart';
import 'package:vote/l10n/app_localizations.dart';
import 'package:vote/main.dart';
import 'package:vote/pages/reset_password_page.dart';
import 'package:vote/services/deep_link_service.dart';
import 'package:vote/services/navigation_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'warm links survive route stack replacement and disposal cancels listening',
    (tester) async {
      final _FakeDeepLinkInitializer deepLinks = _FakeDeepLinkInitializer();
      final _RecordingNavigatorObserver observer =
          _RecordingNavigatorObserver();
      final GlobalKey<State<DeepLinkWrapper>> wrapperKey =
          GlobalKey<State<DeepLinkWrapper>>();
      final AuthController authController = AuthController();
      final ConfigurationController configurationController =
          ConfigurationController();
      addTearDown(deepLinks.controller.close);
      addTearDown(authController.dispose);
      addTearDown(configurationController.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: authController),
            ChangeNotifierProvider<ConfigurationController>.value(
              value: configurationController,
            ),
          ],
          child: MaterialApp(
            navigatorKey: NavigationService.navigatorKey,
            navigatorObservers: [observer],
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => DeepLinkWrapper(
              key: wrapperKey,
              initDeepLinks: deepLinks.init,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const _LightweightRoute('Home'),
            routes: {
              '/admin/users': (_) => const _LightweightRoute('Admin users'),
              '/admin/answer-submissions': (_) =>
                  const _LightweightRoute('Answer submissions'),
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Home'), findsOneWidget);
      expect(deepLinks.initializationCount, 1);
      expect(deepLinks.controller.hasListener, isTrue);
      final State<DeepLinkWrapper>? initialWrapperState =
          wrapperKey.currentState;
      expect(initialWrapperState, isNotNull);
      final Route<dynamic> homeRoute = observer.pushedRoutes.first;
      expect(homeRoute.settings.name, '/');

      // Match login's successful-navigation behavior: the home route is
      // removed, while the builder-scoped wrapper must remain alive.
      unawaited(
        NavigationService.navigatorKey.currentState!.pushNamedAndRemoveUntil(
          '/admin/users',
          (route) => false,
        ),
      );
      await tester.pumpAndSettle();

      expect(observer.removedRoutes, contains(homeRoute));
      expect(find.text('Home'), findsNothing);
      expect(find.text('Admin users'), findsOneWidget);
      expect(wrapperKey.currentState, same(initialWrapperState));
      expect(deepLinks.initializationCount, 1);
      expect(deepLinks.controller.hasListener, isTrue);

      deepLinks.controller.add(
        Uri.parse('https://vote.app/admin/answer-submissions'),
      );
      // addPostFrameCallback does not request a frame itself.
      WidgetsBinding.instance.scheduleFrame();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(deepLinks.adminRoutes, contains('/admin/answer-submissions'));
      expect(wrapperKey.currentState, same(initialWrapperState));
      expect(NavigationService.navigatorKey.currentState, isNotNull);
      expect(
        observer.pushedRoutes.last.settings.name,
        '/admin/answer-submissions',
      );
      expect(find.text('Answer submissions'), findsOneWidget);

      const String resetToken = 'warm-reset-token';
      deepLinks.controller.add(
        Uri.parse('https://vote.app/reset-password?token=$resetToken'),
      );
      WidgetsBinding.instance.scheduleFrame();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(ResetPasswordPage), findsOneWidget);
      expect(
        tester.widget<ResetPasswordPage>(find.byType(ResetPasswordPage)).token,
        resetToken,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(deepLinks.cancelRequested, isTrue);
      expect(deepLinks.controller.hasListener, isFalse);
    },
  );
}

class _FakeDeepLinkInitializer {
  late final StreamController<Uri> controller = StreamController<Uri>(
    sync: true,
    onCancel: () {
      cancelRequested = true;
    },
  );

  int initializationCount = 0;
  bool cancelRequested = false;
  final List<String> adminRoutes = <String>[];

  Future<StreamSubscription<Uri>> init(
    void Function(String token) onResetTokenReceived, {
    void Function(String route)? onAdminRouteReceived,
  }) async {
    initializationCount += 1;
    return controller.stream.listen((Uri uri) {
      final String? token = DeepLinkService.extractResetToken(uri);
      if (token != null) {
        onResetTokenReceived(token);
        return;
      }
      final String? route = DeepLinkService.extractAdminRoute(uri);
      if (route != null) {
        adminRoutes.add(route);
        onAdminRouteReceived?.call(route);
      }
    });
  }
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushedRoutes = <Route<dynamic>>[];
  final List<Route<dynamic>> removedRoutes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushedRoutes.add(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    removedRoutes.add(route);
  }
}

class _LightweightRoute extends StatelessWidget {
  const _LightweightRoute(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}
