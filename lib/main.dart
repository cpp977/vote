import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'controllers/auth_controller.dart';
import 'controllers/configuration_controller.dart';
import 'controllers/maintenance_controller.dart';
import 'controllers/maintenance_schedule_controller.dart';
import 'controllers/question_cache_controller.dart';
import 'pages/login_page.dart';
import 'pages/admin_route_guard.dart';
import 'pages/home_shell.dart';
import 'pages/forgot_password_page.dart';
import 'pages/reset_password_page.dart';
import 'pages/maintenance_screen.dart';
import 'l10n/app_localizations.dart';
import 'services/navigation_service.dart';
import 'services/deep_link_service.dart';
import 'services/tutorial_controller.dart';
import 'widgets/intro_carousel.dart';
import 'pages/account_locked_page.dart';

import 'gen/dart_define.gen.dart';

void main() {
  final bool allowBadCerts =
      Dartdefine.flavor == Flavor.development && !kReleaseMode;

  if (allowBadCerts) {
    http.runWithClient(
      () {
        WidgetsFlutterBinding.ensureInitialized();
        runApp(const MyApp());
      },
      () => IOClient(
        HttpClient()..badCertificateCallback = (cert, host, port) => true,
      ),
    );
  } else {
    WidgetsFlutterBinding.ensureInitialized();
    runApp(const MyApp());
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MaintenanceController()..start()),
        ChangeNotifierProvider(
          create: (context) => AuthController(
            maintenanceController: context.read<MaintenanceController>(),
          )..checkAuthStatus(),
        ),
        ChangeNotifierProvider(
          create: (_) => ConfigurationController()
            ..registerAsAppConfiguration()
            ..loadSavedConfiguration(),
        ),
        ChangeNotifierProvider(create: (_) => TutorialController()..load()),
        ChangeNotifierProvider(create: (_) => QuestionCacheController()),
        ChangeNotifierProvider(
          create: (_) => MaintenanceScheduleController()..start(),
        ),
      ],
      child: Consumer<ConfigurationController>(
        builder: (context, config, _) {
          final ThemeData lightTheme = ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: config.seedColor),
            useMaterial3: true,
          );
          final ThemeData darkTheme = ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: config.seedColor,
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          );
          // Resolve the theme that is actually in effect for the current
          // [ThemeMode] so the system bars can be styled to match it.
          final bool isDark =
              config.themeMode == ThemeMode.dark ||
              (config.themeMode == ThemeMode.system &&
                  MediaQuery.platformBrightnessOf(context) == Brightness.dark);
          final Brightness navBarIconBrightness = isDark
              ? Brightness.light
              : Brightness.dark;
          final Color navBarColor = isDark
              ? darkTheme.colorScheme.surface
              : lightTheme.colorScheme.surface;

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              systemNavigationBarColor: navBarColor,
              systemNavigationBarIconBrightness: navBarIconBrightness,
              systemNavigationBarContrastEnforced: true,
            ),
            child: MaterialApp(
              title: 'Vote4It',
              navigatorKey: NavigationService.navigatorKey,
              theme: lightTheme,
              darkTheme: darkTheme,
              themeMode: config.themeMode,
              locale: config.locale,
              // Wrap the Navigator itself so maintenance also covers named routes.
              builder: (context, child) =>
                  DeepLinkWrapper(child: MaintenanceGate(child: child)),
              home: const TutorialGate(),
              routes: {
                '/login': (context) => const LoginPage(),
                '/forgot-password': (context) => const ForgotPasswordPage(),
                '/account-locked': (context) => const AccountLockedPage(),
                '/admin': (context) =>
                    const AdminRouteGuard(area: AdminArea.moderation),
                '/admin/questions': (context) =>
                    const AdminRouteGuard(area: AdminArea.questionModeration),
                '/admin/answer-submissions': (context) =>
                    const AdminRouteGuard(area: AdminArea.answerModeration),
                '/admin/users': (context) =>
                    const AdminRouteGuard(area: AdminArea.users),
                '/admin/maintenance': (context) =>
                    const AdminRouteGuard(area: AdminArea.maintenance),
                '/intro': (context) => const IntroCarouselPage(),
              },
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          );
        },
      ),
    );
  }
}

/// Wraps the Navigator so active maintenance covers home and named routes.
class MaintenanceGate extends StatelessWidget {
  const MaintenanceGate({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final maintenance = context.watch<MaintenanceController>();
    if (maintenance.isActive) return const MaintenanceScreen();
    return child ?? const SizedBox.shrink();
  }
}

/// Decides what to show at app launch based on the [TutorialController].
///
/// * While the persisted completion flag is still being loaded, a splash
///   (a centred [CircularProgressIndicator]) is shown so the home screen is
///   never briefly exposed before the decision is known — this avoids a
///   flash on returning users.
/// * When the introduction has never been completed (first run, or after a
///   manual reset from the configuration menu), [IntroCarousel] is shown.
///   Completing it marks the tutorial done and hands control over to the
///   normal app ([AuthGate]).
/// * Otherwise the regular app ([AuthGate]) is shown immediately.
class TutorialGate extends StatelessWidget {
  const TutorialGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<TutorialController>(
      builder: (context, tutorial, _) {
        if (!tutorial.isInitialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (tutorial.shouldShowTutorial) {
          // Returning users whose completed tour revision is older than the
          // current one start at the first page they have not seen yet, so
          // an update that adds pages replays only those.
          return IntroCarousel(
            initialPage: IntroCarousel.startPageForSeenRevision(
              AppLocalizations.of(context),
              tutorial.seenRevision,
            ),
            onComplete: tutorial.complete,
          );
        }
        return const AuthGate();
      },
    );
  }
}

/// Widget that shows login page or home page based on auth state.
///
/// Unauthenticated users see [HomeShell] (the public question listing)
/// by default.  When [AuthController.showLoginPage] is `true` (e.g.
/// after a 401 on a restricted endpoint) the [LoginPage] is shown
/// instead so the user can sign in.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthController>(
      builder: (context, auth, _) {
        if (auth.isLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (auth.isAccountLocked) {
          return const AccountLockedPage();
        }
        if (auth.isAuthenticated) {
          return const HomeShell();
        }
        if (auth.showLoginPage) {
          return const LoginPage();
        }
        return const HomeShell();
      },
    );
  }
}

/// Initializes reset-password and admin deep-link callbacks.
typedef DeepLinkInitializer =
    Future<StreamSubscription<Uri>> Function(
      void Function(String token) onResetTokenReceived, {
      void Function(String route)? onAdminRouteReceived,
    });

/// App-scoped deep-link listener that survives route stack replacement.
///
/// On startup this initialises [DeepLinkService], reads the initial URI, and
/// subscribes to warm links. Reset-password and recognized admin links are
/// dispatched through [NavigationService.navigatorKey]. Because this widget
/// wraps the Navigator in [MaterialApp.builder], logging in or opening an admin
/// route does not cancel the subscription.
class DeepLinkWrapper extends StatefulWidget {
  const DeepLinkWrapper({
    super.key,
    required this.child,
    this.initDeepLinks = DeepLinkService.init,
  });

  final Widget child;
  final DeepLinkInitializer initDeepLinks;

  @override
  State<DeepLinkWrapper> createState() => _DeepLinkWrapperState();
}

class _DeepLinkWrapperState extends State<DeepLinkWrapper> {
  StreamSubscription<Uri?>? _subscription;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    final subscription = await widget.initDeepLinks(
      _handleResetToken,
      onAdminRouteReceived: _handleAdminRoute,
    );
    if (mounted) {
      setState(() => _subscription = subscription);
    } else {
      await subscription.cancel();
    }
  }

  /// Navigates to the [ResetPasswordPage] with the token extracted from the
  /// deep link. A post-frame callback is used so that [MaterialApp]'s
  /// navigator is available before we push.
  void _handleResetToken(String token) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NavigationService.navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => ResetPasswordPage(token: token)),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// Opens a recognized admin link through its existing role guard.
  void _handleAdminRoute(String route) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NavigationService.navigatorKey.currentState?.pushNamed(route);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
