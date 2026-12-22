import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../services/navigation_service.dart';
import 'account_locked_page.dart';
import 'home_shell.dart';
import 'login_page.dart';
import 'not_authorized_page.dart';

/// Administrative areas that can be opened through direct named routes.
enum AdminArea {
  moderation('/admin', 'admin'),
  questionModeration('/admin/questions', 'admin'),
  answerModeration('/admin/answer-submissions', 'answers'),
  users('/admin/users', 'users'),
  maintenance('/admin/maintenance', 'maintenance');

  const AdminArea(this.routeName, this.homeRoute);

  final String routeName;
  final String homeRoute;
}

/// Guards both direct admin URLs and the shell used to display their content.
class AdminRouteGuard extends StatelessWidget {
  const AdminRouteGuard({super.key, required this.area});

  final AdminArea area;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    if (auth.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (auth.isAccountLocked) {
      return const AccountLockedPage();
    }
    if (!auth.isAuthenticated) {
      // Preserve the requested URL for the existing login flow.
      NavigationService.intendedDestination = area.routeName;
      return const LoginPage();
    }

    final allowed = switch (area) {
      AdminArea.moderation ||
      AdminArea.questionModeration ||
      AdminArea.answerModeration => auth.canModerateQuestions,
      AdminArea.users || AdminArea.maintenance => auth.isSuperAdmin,
    };
    if (!allowed) return const NotAuthorizedPage();
    return HomeShell(initialRoute: area.homeRoute);
  }
}
