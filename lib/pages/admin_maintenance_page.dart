import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../controllers/maintenance_schedule_controller.dart';
import '../l10n/app_localizations.dart';
import '../models/maintenance_window.dart';
import '../services/admin_service.dart';
import '../utils/maintenance_period.dart';
import '../widgets/app_drawer.dart';
import '../widgets/configuration_menu.dart';
import '../widgets/maintenance_window_dialog.dart';
import '../widgets/snack_bars.dart';
import '../widgets/user_menu_button.dart';
import 'account_locked_page.dart';
import 'login_page.dart';
import 'not_authorized_page.dart';

/// The administrator maintenance-window management page.
///
/// Lists the announced windows via `GET /admin/maintenance` — upcoming and
/// current ones, plus the history once the toggle in the app bar asks for it.
/// The floating action button announces a new window, tapping a card corrects
/// its period, and a window that has not elapsed can be withdrawn.
///
/// Every change also refreshes [MaintenanceScheduleController], so the
/// announcement banner reflects it without waiting for the next poll.
///
/// Direct routes and this page both require [AuthController.isSuperAdmin].
class AdminMaintenancePage extends StatefulWidget {
  /// Called when the user picks a destination from the [AppDrawer]. Supplied by
  /// the composition root so this page never imports the questions page
  /// directly (avoiding a circular dependency).
  final void Function(BuildContext context, String route) onNavigate;

  /// Service the page talks to; replaceable in tests.
  final AdminService? adminService;

  /// Controller whose announcement is refreshed after a change; replaceable in
  /// tests. When neither this nor a provider is available the banner simply
  /// keeps polling on its own.
  final MaintenanceScheduleController? scheduleController;

  const AdminMaintenancePage({
    super.key,
    required this.onNavigate,
    this.adminService,
    this.scheduleController,
  });

  @override
  State<AdminMaintenancePage> createState() => _AdminMaintenancePageState();
}

class _AdminMaintenancePageState extends State<AdminMaintenancePage> {
  late final AdminService _adminService = widget.adminService ?? AdminService();
  List<MaintenanceWindow> _windows = <MaintenanceWindow>[];
  bool _isLoading = true;
  bool _includePast = false;
  bool _isForbidden = false;
  String? _errorMessage;

  /// Ids of the windows whose cancellation is in flight, so their buttons can
  /// show a progress indicator.
  final Set<int> _cancellingIds = <int>{};

  @override
  void initState() {
    super.initState();
    // Defer the initial fetch until after the first frame so
    // `AppLocalizations` and `AuthController` are available via the inherited
    // widgets.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  /// Loads the announced windows from the backend.
  Future<void> _load() async {
    if (!mounted) return;
    final auth = context.read<AuthController>();
    if (!auth.isAuthenticated || auth.isAccountLocked || !auth.isSuperAdmin) {
      setState(() => _isLoading = false);
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() {
      _isLoading = true;
      _isForbidden = false;
      _errorMessage = null;
    });
    try {
      final List<MaintenanceWindow> windows = await _adminService
          .getMaintenanceWindows(includePast: _includePast);
      if (!mounted) return;
      await auth.syncSessionFromStorage();
      if (!mounted) return;
      setState(() {
        _windows = windows;
        _isLoading = false;
      });
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        // Token refresh failed – the user has to log in again.
        setState(() => _isLoading = false);
        context.read<AuthController>().logout(showLoginPage: true);
        return;
      }
      if (e.statusCode == 423) {
        setState(() => _isLoading = false);
        return;
      }
      setState(() {
        _isForbidden = e.statusCode == 403;
        _errorMessage = e.statusCode == 403
            ? l10n.notAuthorizedMessage
            : l10n.adminMaintenanceLoadFailed;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.adminMaintenanceLoadFailed;
        _isLoading = false;
      });
    }
  }

  /// Announces a new window, or corrects [window] when one is given.
  Future<void> _edit([
    MaintenanceWindow? window,
    MaintenanceWindowPeriod? initialPeriod,
    String? errorMessage,
  ]) async {
    var rejectedPeriod = initialPeriod;
    var validationMessage = errorMessage;
    final l10n = AppLocalizations.of(context);

    while (mounted) {
      if (!mounted) return;
      final period = await showMaintenanceWindowDialog(
        context,
        window: window,
        initialPeriod: rejectedPeriod,
        errorMessage: validationMessage,
      );
      if (period == null || !mounted) return;

      try {
        if (window == null) {
          await _adminService.createMaintenanceWindow(
            startsAt: period.startsAt,
            endsAt: period.endsAt,
          );
        } else {
          await _adminService.updateMaintenanceWindow(
            window.id,
            startsAt: period.startsAt,
            endsAt: period.endsAt,
          );
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.adminMaintenanceSaved),
            backgroundColor: Colors.green,
          ),
        );
        _refreshAnnouncement();
        await _load();
        return;
      } on AdminException catch (e) {
        if (!mounted) return;
        if (e.statusCode == 401) {
          context.read<AuthController>().logout(showLoginPage: true);
          return;
        }
        if (e.statusCode == 423) return;
        if (e.statusCode == 403) {
          setState(() {
            _isForbidden = true;
            _errorMessage = l10n.notAuthorizedMessage;
          });
          return;
        }
        if (e.statusCode == 400) {
          // Keep the same iterative editor flow and preserve all rejected input.
          rejectedPeriod = period;
          validationMessage = e.message.isNotEmpty
              ? e.message
              : l10n.adminMaintenanceSaveFailed;
          continue;
        }
        if (e.statusCode == 404 || e.statusCode == 409) {
          _refreshAnnouncement();
          await _load();
          if (!mounted) return;
        }
        showErrorSnackBar(
          context,
          e.message.isNotEmpty ? e.message : l10n.adminMaintenanceSaveFailed,
        );
        return;
      } catch (_) {
        if (!mounted) return;
        showErrorSnackBar(context, l10n.adminMaintenanceSaveFailed);
        return;
      }
    }
  }

  /// Withdraws [window] after a confirmation.
  Future<void> _cancel(MaintenanceWindow window) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.adminMaintenanceCancelTitle),
        content: Text(l10n.adminMaintenanceCancelConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(l10n.adminMaintenanceCancelWindow),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancellingIds.add(window.id));
    try {
      await _adminService.cancelMaintenanceWindow(window.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.adminMaintenanceCancelled),
          backgroundColor: Colors.green,
        ),
      );
      _refreshAnnouncement();
      await _load();
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        context.read<AuthController>().logout(showLoginPage: true);
        return;
      }
      if (e.statusCode == 423) return;
      if (e.statusCode == 403) {
        setState(() {
          _isForbidden = true;
          _errorMessage = l10n.notAuthorizedMessage;
        });
        return;
      }
      if (e.statusCode == 404 || e.statusCode == 409) {
        _refreshAnnouncement();
        await _load();
        if (!mounted) return;
      }
      showErrorSnackBar(
        context,
        e.message.isNotEmpty ? e.message : l10n.adminMaintenanceCancelFailed,
      );
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(context, l10n.adminMaintenanceCancelFailed);
    } finally {
      if (mounted) {
        setState(() => _cancellingIds.remove(window.id));
      }
    }
  }

  /// Re-polls the announced window so the banner follows a change at once
  /// instead of up to [MaintenanceScheduleController.pollInterval] later.
  ///
  /// A null result means no controller was injected and none is provided,
  /// which is the case in tests that do not care about the banner.
  void _refreshAnnouncement() {
    final MaintenanceScheduleController? controller =
        widget.scheduleController ??
        Provider.of<MaintenanceScheduleController?>(context, listen: false);
    controller?.refresh();
  }

  /// Builds the status chip (upcoming / running / past) of a window.
  Widget _statusChip(BuildContext context, MaintenanceWindowState state) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    late final Color color;
    late final String label;
    switch (state) {
      case MaintenanceWindowState.upcoming:
        color = Colors.orange;
        label = l10n.maintenanceWindowUpcoming;
      case MaintenanceWindowState.running:
        color = colorScheme.error;
        label = l10n.maintenanceWindowRunning;
      case MaintenanceWindowState.past:
        color = colorScheme.onSurfaceVariant;
        label = l10n.maintenanceWindowPast;
    }
    return Chip(
      label: Text(label),
      labelStyle: TextStyle(
        color: color,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
      backgroundColor: color.withValues(alpha: 0.15),
      visualDensity: VisualDensity.compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    if (auth.isAccountLocked) return const AccountLockedPage();
    if (!auth.isAuthenticated) return const LoginPage();
    if (!auth.isSuperAdmin || _isForbidden) {
      return NotAuthorizedPage(
        message: _errorMessage,
        onRefreshed: () {
          setState(() {
            _isForbidden = false;
            _errorMessage = null;
          });
          _load();
        },
      );
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      drawer: AppDrawer(
        selectedRoute: 'maintenance',
        onSelect: widget.onNavigate,
      ),
      appBar: AppBar(
        backgroundColor: colorScheme.inversePrimary,
        title: Text(l10n.adminMaintenance),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: l10n.reload,
          ),
          IconButton(
            onPressed: _isLoading
                ? null
                : () {
                    setState(() => _includePast = !_includePast);
                    _load();
                  },
            icon: Icon(_includePast ? Icons.history_toggle_off : Icons.history),
            tooltip: _includePast
                ? l10n.adminMaintenanceHidePast
                : l10n.adminMaintenanceShowPast,
          ),
          const ConfigurationMenu(),
          const UserMenuButton(),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(),
        tooltip: l10n.adminMaintenanceNew,
        child: const Icon(Icons.add),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(onPressed: _load, child: Text(l10n.retry)),
                ],
              ),
            )
          : _windows.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.event_busy_outlined,
                      size: 64,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.adminMaintenanceEmpty,
                      style: Theme.of(context).textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _windows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final MaintenanceWindow window = _windows[index];
                final DateTime now = DateTime.now();
                final bool isCancelling = _cancellingIds.contains(window.id);
                return Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: InkWell(
                    onTap: isCancelling ? null : () => _edit(window),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.maintenanceWindowPeriod(
                              formatMaintenancePeriod(
                                MaterialLocalizations.of(context),
                                window.startsAt,
                                window.endsAt,
                              ),
                            ),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _statusChip(context, window.stateAt(now)),
                              // A window that has elapsed can no longer
                              // announce anything, so cancelling it would only
                              // rewrite history.
                              if (isCancelling)
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              else ...[
                                TextButton.icon(
                                  onPressed: () => _edit(window),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  label: Text(l10n.edit),
                                ),
                                if (!window.hasEnded(now))
                                  TextButton.icon(
                                    onPressed: () => _cancel(window),
                                    icon: const Icon(
                                      Icons.event_busy_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      l10n.adminMaintenanceCancelWindow,
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: colorScheme.error,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
