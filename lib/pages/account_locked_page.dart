import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../l10n/app_localizations.dart';
import '../services/navigation_service.dart';
import '../widgets/configuration_menu.dart';

class AccountLockedPage extends StatelessWidget {
  const AccountLockedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.accountLockedTitle),
        actions: [const ConfigurationMenu()],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock_outline, size: 72, color: Colors.redAccent),
            const SizedBox(height: 16),
            Text(
              l10n.accountLockedMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () async {
                // Ensure local storage is cleared and navigate to login.
                final auth = Provider.of<AuthController>(
                  context,
                  listen: false,
                );
                await auth.logout();
                NavigationService.navigatorKey.currentState
                    ?.pushNamedAndRemoveUntil('/login', (r) => false);
              },
              child: Text(l10n.goToLogin),
            ),
          ],
        ),
      ),
    );
  }
}
