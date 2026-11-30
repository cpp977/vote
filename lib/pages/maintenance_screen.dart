import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/maintenance_controller.dart';
import '../l10n/app_localizations.dart';

/// Full-screen blocking UI shown while the backend is in a maintenance window.
///
/// The state itself is owned by [MaintenanceController], which polls
/// `GET /maintenance/status` and retries automatically; this widget only
/// renders that state and offers a manual retry. A one-second ticker is used to
/// count down to the next scheduled attempt, so the user can see that the app
/// is still trying instead of appearing frozen.
class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key});

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Rebuild once per second so the countdown to the next attempt stays
    // current even though the controller only notifies on state changes.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final MaintenanceController controller = Provider.of<MaintenanceController>(
      context,
    );
    final DateTime? nextAttempt = controller.nextAttemptAt;
    final int remaining = nextAttempt == null
        ? 0
        : nextAttempt.difference(DateTime.now()).inSeconds;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.build_outlined, size: 72),
              const SizedBox(height: 16),
              Text(
                l10n.maintenanceTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.maintenanceMessage,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              Text(
                remaining > 0
                    ? l10n.maintenanceRetryIn(remaining)
                    : l10n.maintenanceRetryPaused,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Provider.of<MaintenanceController>(
                  context,
                  listen: false,
                ).refresh(),
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
