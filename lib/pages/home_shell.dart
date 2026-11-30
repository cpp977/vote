import 'package:material_ui/material_ui.dart';

import 'home_page.dart';
import '../pages/my_submissions_page.dart';
import '../pages/admin_maintenance_page.dart';
import '../pages/admin_submissions_page.dart';
import '../pages/admin_users_page.dart';
import '../widgets/maintenance_banner.dart';

/// Hosts the top-level destinations (public questions, user submissions,
/// admin review queue, admin user management and admin maintenance windows)
/// behind a single shared navigation.
///
/// Switching between them uses [setState] rather than the [Navigator]. This
/// keeps everything inside [AuthGate]'s `home`, so logging out (which swaps
/// `home` for the login screen) is never blocked by a leftover route sitting
/// on the navigation stack.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  void _onSelect(BuildContext context, String route) {
    setState(() {
      // Index 0 = public questions, 1 = own submissions,
      // 2 = admin review queue, 3 = admin user management,
      // 4 = admin maintenance windows.
      if (route == 'submissions') {
        _selectedIndex = 1;
      } else if (route == 'admin') {
        _selectedIndex = 2;
      } else if (route == 'users') {
        _selectedIndex = 3;
      } else if (route == 'maintenance') {
        _selectedIndex = 4;
      } else {
        _selectedIndex = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The announcement is shown above whichever destination is active, so an
    // upcoming window is visible regardless of the tab the user is on.
    return Column(
      children: [
        const MaintenanceBanner(),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_selectedIndex == 4) {
      return AdminMaintenancePage(onNavigate: _onSelect);
    }
    if (_selectedIndex == 3) {
      return AdminUsersPage(onNavigate: _onSelect);
    }
    if (_selectedIndex == 2) {
      return AdminSubmissionsPage(onNavigate: _onSelect);
    }
    if (_selectedIndex == 1) {
      return MySubmissionsPage(onNavigate: _onSelect);
    }
    return MyHomePage(title: 'Vote4It', onNavigate: _onSelect);
  }
}
