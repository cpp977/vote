import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../controllers/question_cache_controller.dart';
import '../widgets/maintenance_banner.dart';
import 'account_locked_page.dart';
import 'admin_maintenance_page.dart';
import 'admin_submissions_page.dart';
import 'admin_users_page.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'my_submissions_page.dart';
import 'not_authorized_page.dart';

/// Hosts public, personal, and explicitly role-guarded admin destinations.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialRoute = 'questions'});

  final String initialRoute;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late String _selectedRoute = widget.initialRoute;
  late int _selectedIndex = _indexForRoute(widget.initialRoute);

  static int _indexForRoute(String route) {
    return switch (route) {
      'submissions' => 1,
      'admin' || 'answers' => 2,
      'users' => 3,
      'maintenance' => 4,
      _ => 0,
    };
  }

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialRoute != widget.initialRoute) {
      _selectedRoute = widget.initialRoute;
      _selectedIndex = _indexForRoute(widget.initialRoute);
    }
  }

  void _onSelect(BuildContext context, String route) {
    setState(() {
      _selectedRoute = route;
      _selectedIndex = _indexForRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const MaintenanceBanner(),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    final auth = context.watch<AuthController>();
    if (_selectedIndex == 4) {
      return _guardAdmin(
        auth,
        allowed: auth.isSuperAdmin,
        page: AdminMaintenancePage(onNavigate: _onSelect),
      );
    }
    if (_selectedIndex == 3) {
      return _guardAdmin(
        auth,
        allowed: auth.isSuperAdmin,
        page: AdminUsersPage(onNavigate: _onSelect),
      );
    }
    if (_selectedIndex == 2) {
      return _guardAdmin(
        auth,
        allowed: auth.canModerateQuestions,
        page: AdminSubmissionsPage(
          onNavigate: _onSelect,
          initialTab: _selectedRoute == 'answers' ? 1 : 0,
        ),
      );
    }
    if (_selectedIndex == 1) {
      return MySubmissionsPage(onNavigate: _onSelect);
    }
    final cacheRevision =
        context.watch<QuestionCacheController?>()?.revision ?? 0;
    return MyHomePage(
      key: ValueKey('public-questions-$cacheRevision'),
      title: 'Vote4It',
      onNavigate: _onSelect,
    );
  }

  Widget _guardAdmin(
    AuthController auth, {
    required bool allowed,
    required Widget page,
  }) {
    if (auth.isAccountLocked) return const AccountLockedPage();
    if (!auth.isAuthenticated) return const LoginPage();
    // Constructing the page only after this check also prevents its initial
    // administrative API request for unauthorized direct entry.
    if (!allowed) return const NotAuthorizedPage();
    return page;
  }
}
