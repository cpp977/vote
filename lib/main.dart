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
import 'pages/login_page.dart';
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
        ChangeNotifierProvider(
          create: (_) => AuthController()..checkAuthStatus(),
        ),
        ChangeNotifierProvider(
          create: (_) => ConfigurationController()
            ..registerAsAppConfiguration()
            ..loadSavedConfiguration(),
        ),
        ChangeNotifierProvider(create: (_) => TutorialController()..load()),
        ChangeNotifierProvider(create: (_) => MaintenanceController()..start()),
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
              // The maintenance gate sits above the Navigator so it covers
              // every route, including the named ones.
              home: const MaintenanceGate(),
              routes: {
                '/login': (context) => const LoginPage(),
                '/forgot-password': (context) => const ForgotPasswordPage(),
                '/account-locked': (context) => const AccountLockedPage(),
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

/// Blocks the whole app while the backend is in a maintenance window.
///
/// While [MaintenanceController] reports an active window (or has not yet
/// determined the state) the [MaintenanceScreen] is shown instead of
/// [TutorialGate]; as soon as the controller reports the window is over the
/// regular app is rendered. Because this sits above the [MaterialApp]'s
/// navigator it covers every route.
class MaintenanceGate extends StatelessWidget {
  const MaintenanceGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<MaintenanceController>(
      builder: (context, maintenance, _) {
        if (maintenance.isActive) {
          return const MaintenanceScreen();
        }
        return const TutorialGate();
      },
    );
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
///   normal app ([DeepLinkWrapper]).
/// * Otherwise the regular app ([DeepLinkWrapper]) is shown immediately.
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
        return const DeepLinkWrapper();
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

/// Wraps [AuthGate] and listens for password-reset deep links.
///
/// On startup this initialises [DeepLinkService], which:
/// - reads the initial URI (cold-start link on mobile, `Uri.base` on web), and
/// - subscribes to [DeepLinkService.uriStream] for links received while the
///   app is already running (mobile only).
///
/// When a URI pointing at `/reset-password?token=…` is detected the
/// [ResetPasswordPage] is pushed onto the navigation stack via
/// [NavigationService.navigatorKey]. The subscription is stored in state so
/// it is automatically disposed when the widget is unmounted.
class DeepLinkWrapper extends StatefulWidget {
  const DeepLinkWrapper({super.key});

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
    final subscription = await DeepLinkService.init(_handleResetToken);
    if (mounted) {
      setState(() => _subscription = subscription);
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
  }

  @override
  Widget build(BuildContext context) {
    return const AuthGate();
  }
}
