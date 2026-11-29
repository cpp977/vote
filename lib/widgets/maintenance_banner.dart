import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/maintenance_schedule_controller.dart';
import '../l10n/app_localizations.dart';

/// Banner announcing an upcoming maintenance window.
///
/// It shows the fixed, localized wording plus the scheduled period; the reason
/// is deliberately not part of the announcement, since free text cannot be
/// localized and the timestamps are the only actionable part. While a window is
/// actually running the maintenance screen is shown instead, so this only ever
/// appears *before* the deployment starts answering 503.
class MaintenanceBanner extends StatelessWidget {
  const MaintenanceBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final MaintenanceScheduleController controller =
        Provider.of<MaintenanceScheduleController>(context);
    final MaintenanceWindow? window = controller.bannerWindow;
    if (window == null) {
      return const SizedBox.shrink();
    }

    final AppLocalizations l10n = AppLocalizations.of(context);
    final MaterialLocalizations material = MaterialLocalizations.of(context);
    final TimeOfDay startTime = TimeOfDay.fromDateTime(
      window.startsAt.toLocal(),
    );
    final TimeOfDay endTime = TimeOfDay.fromDateTime(window.endsAt.toLocal());
    final String period =
        '${material.formatMediumDate(window.startsAt.toLocal())} · '
        '${material.formatTimeOfDay(startTime)} – '
        '${material.formatTimeOfDay(endTime)}';

    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.campaign_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.maintenancePlannedTitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.maintenancePlannedPeriod(period),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => controller.dismiss(window),
                child: Text(l10n.dismiss),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
