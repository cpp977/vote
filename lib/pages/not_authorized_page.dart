import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../l10n/app_localizations.dart';
import '../services/navigation_service.dart';

/// Shown when an authenticated role cannot access the requested destination.
class NotAuthorizedPage extends StatelessWidget {
  const NotAuthorizedPage({super.key, this.message, this.onRefreshed});

  final String? message;

  /// Clears a page-local 403 state and reloads after a successful reconciliation.
  final VoidCallback? onRefreshed;

  Future<void> _refreshSession(BuildContext context) async {
    final auth = context.read<AuthController>();
    final result = await auth.refreshSessionWithStatus();
    if (!context.mounted) return;
    if (result == AuthRefreshResult.success && !auth.isAccountLocked) {
      onRefreshed?.call();
    } else if (result == AuthRefreshResult.accountLocked ||
        auth.isAccountLocked) {
      NavigationService.navigatorKey.currentState?.pushReplacementNamed(
        '/account-locked',
      );
    } else if (result == AuthRefreshResult.invalidSession) {
      NavigationService.navigateToLogin();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).serverError)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AuthController>();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.notAuthorizedTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.lock_outline,
                size: 72,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text(
                message ?? l10n.notAuthorizedMessage,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 24),
              if (auth.isAuthenticated)
                OutlinedButton.icon(
                  onPressed: auth.isLoading
                      ? null
                      : () => _refreshSession(context),
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.refreshSession),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => NavigationService.navigatorKey.currentState
                    ?.pushNamedAndRemoveUntil('/', (route) => false),
                child: Text(l10n.backToQuestions),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
