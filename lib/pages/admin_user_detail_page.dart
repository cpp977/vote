import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/user_role_localization.dart';
import '../models/auth_models.dart';
import '../services/admin_service.dart';
import '../utils/countries.dart';
import '../widgets/configuration_menu.dart';
import '../widgets/snack_bars.dart';
import 'account_locked_page.dart';
import 'login_page.dart';
import 'not_authorized_page.dart';

/// Super-admin-only detail and account actions for one target user.
class AdminUserDetailPage extends StatefulWidget {
  final AdminUserListItem user;
  final void Function(User user)? onUserUpdated;
  final VoidCallback? onUserRemoved;
  final AdminService? adminService;

  const AdminUserDetailPage({
    super.key,
    required this.user,
    this.onUserUpdated,
    this.onUserRemoved,
    this.adminService,
  });

  @override
  State<AdminUserDetailPage> createState() => _AdminUserDetailPageState();
}

class _AdminUserDetailPageState extends State<AdminUserDetailPage> {
  late final AdminService _adminService = widget.adminService ?? AdminService();
  late User _user;
  bool _isLoading = true;
  bool _isMutating = false;
  bool _isForbidden = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _user = User(
      id: widget.user.id,
      username: widget.user.username,
      email: '',
      role: widget.user.role,
      isActive: widget.user.isActive,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadUserDetails();
    });
  }

  Future<void> _loadUserDetails() async {
    if (!mounted) return;
    final auth = context.read<AuthController>();
    if (!auth.isAuthenticated || auth.isAccountLocked || !auth.isSuperAdmin) {
      setState(() => _isLoading = false);
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isLoading = true;
      _isForbidden = false;
      _errorMessage = null;
    });
    try {
      final user = await _adminService.getUser(_user.id);
      if (!mounted) return;
      await auth.syncSessionFromStorage();
      if (!mounted) return;
      setState(() {
        _user = user;
        _isLoading = false;
      });
      // Keep the parent row synchronized after initial loads and 409 reloads.
      widget.onUserUpdated?.call(user);
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        setState(() => _isLoading = false);
        context.read<AuthController>().logout(showLoginPage: true);
        return;
      }
      if (e.statusCode == 423) {
        setState(() => _isLoading = false);
        return;
      }
      if (e.statusCode == 404) {
        widget.onUserRemoved?.call();
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _isForbidden = e.statusCode == 403;
        _errorMessage = e.statusCode == 403
            ? l10n.notAuthorizedMessage
            : l10n.adminUserDetailsLoadFailed;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.adminUserDetailsLoadFailed;
        _isLoading = false;
      });
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmationLabel,
  }) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmationLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _activateUser() async {
    final l10n = AppLocalizations.of(context);
    if (_isMutating ||
        !await _confirm(
          title: l10n.activateUser,
          message: l10n.activateUserConfirm(_user.username),
          confirmationLabel: l10n.activateUser,
        )) {
      return;
    }
    await _toggleActive(activate: true);
  }

  Future<void> _deactivateUser() async {
    final l10n = AppLocalizations.of(context);
    if (_isMutating ||
        !await _confirm(
          title: l10n.deactivateUser,
          message: l10n.deactivateUserConfirm(_user.username),
          confirmationLabel: l10n.deactivateUser,
        )) {
      return;
    }
    await _toggleActive(activate: false);
  }

  Future<void> _toggleActive({required bool activate}) async {
    final l10n = AppLocalizations.of(context);
    if (!mounted) return;
    setState(() => _isMutating = true);
    try {
      final updated = activate
          ? await _adminService.activateUser(_user.id)
          : await _adminService.deactivateUser(_user.id);
      if (!mounted) return;
      setState(() {
        _user = _user.copyWith(role: updated.role, isActive: updated.isActive);
      });
      widget.onUserUpdated?.call(_user);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            activate ? l10n.activateUserSuccess : l10n.deactivateUserSuccess,
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } on AdminException catch (e) {
      await _handleMutationError(
        e,
        fallbackMessage: activate
            ? l10n.activateUserFailed
            : l10n.deactivateUserFailed,
      );
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(
        context,
        activate ? l10n.activateUserFailed : l10n.deactivateUserFailed,
      );
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _promoteToQuestionAdmin() async {
    final l10n = AppLocalizations.of(context);
    if (_user.role != UserRole.user || _isMutating) return;
    final confirmed = await _confirm(
      title: l10n.promoteToQuestionAdmin,
      message: l10n.promoteUserConfirm(_user.username),
      confirmationLabel: l10n.promoteToQuestionAdmin,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isMutating = true);
    try {
      final promotion = await _adminService.promoteToQuestionAdmin(_user.id);
      if (!mounted) return;
      setState(() => _user = _user.copyWith(role: promotion.role));
      // Only the target row changes; the operator's own token/role is untouched.
      widget.onUserUpdated?.call(_user);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.promoteUserSuccess(_user.username)),
          duration: const Duration(seconds: 6),
        ),
      );
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 409) {
        showErrorSnackBar(context, l10n.promoteUserConflict);
        await _loadUserDetails();
      } else {
        await _handleMutationError(e, fallbackMessage: l10n.promoteUserFailed);
      }
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(context, l10n.promoteUserFailed);
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _handleMutationError(
    AdminException e, {
    required String fallbackMessage,
  }) async {
    if (!mounted) return;
    if (e.statusCode == 401) {
      context.read<AuthController>().logout(showLoginPage: true);
      return;
    }
    if (e.statusCode == 423) return;
    if (e.statusCode == 404) {
      widget.onUserRemoved?.call();
      Navigator.of(context).pop();
      return;
    }
    if (e.statusCode == 403) {
      setState(() {
        _isForbidden = true;
        _errorMessage = AppLocalizations.of(context).notAuthorizedMessage;
      });
      // Reconcile only when `/me` reports a different role; a correct-role
      // 403 never causes an automatic refresh loop.
      await context.read<AuthController>().loadUserDetails();
      return;
    }
    showErrorSnackBar(
      context,
      e.message.isNotEmpty ? e.message : fallbackMessage,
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
          _loadUserDetails();
        },
      );
    }

    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(l10n.adminUserDetailsTitle),
        actions: [const ConfigurationMenu()],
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
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _loadUserDetails,
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 40,
                          child: Text(
                            _user.username.isNotEmpty
                                ? _user.username[0].toUpperCase()
                                : '?',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _user.username,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            Chip(
                              label: Text(userRoleLabel(l10n, _user.role)),
                              backgroundColor: colorScheme.primaryContainer,
                              visualDensity: VisualDensity.compact,
                            ),
                            Chip(
                              label: Text(
                                _user.isActive
                                    ? l10n.adminUserActiveStatus
                                    : l10n.adminUserInactiveStatus,
                              ),
                              backgroundColor: _user.isActive
                                  ? Colors.green.shade100
                                  : Colors.red.shade100,
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _isMutating
                        ? null
                        : _user.isActive
                        ? _deactivateUser
                        : _activateUser,
                    icon: Icon(
                      _user.isActive
                          ? Icons.block_outlined
                          : Icons.check_circle_outline,
                    ),
                    label: Text(
                      _user.isActive ? l10n.deactivateUser : l10n.activateUser,
                    ),
                  ),
                  if (_user.role == UserRole.user) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _isMutating ? null : _promoteToQuestionAdmin,
                      icon: const Icon(Icons.upgrade_outlined),
                      label: Text(l10n.promoteToQuestionAdmin),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildDetailRow(
                            context,
                            Icons.badge_outlined,
                            l10n.adminUserId(_user.id),
                            '#${_user.id}',
                          ),
                          const Divider(height: 24),
                          _buildDetailRow(
                            context,
                            Icons.alternate_email_outlined,
                            l10n.emailLabel,
                            _user.email.isNotEmpty
                                ? _user.email
                                : l10n.notAvailable,
                          ),
                          const Divider(height: 24),
                          _buildDetailRow(
                            context,
                            Icons.cake_outlined,
                            l10n.birthYearLabel,
                            _user.birthYear?.toString() ?? l10n.notAvailable,
                          ),
                          const Divider(height: 24),
                          _buildDetailRow(
                            context,
                            Icons.wc_outlined,
                            l10n.genderLabel,
                            _user.gender != null
                                ? _genderLabel(_user.gender!, l10n)
                                : l10n.notAvailable,
                          ),
                          const Divider(height: 24),
                          _buildDetailRow(
                            context,
                            Icons.public_outlined,
                            l10n.nationalityLabel,
                            _user.nationality != null
                                ? countryDisplayName(l10n, _user.nationality!)
                                : l10n.notAvailable,
                          ),
                          const Divider(height: 24),
                          _buildDetailRow(
                            context,
                            Icons.map_outlined,
                            l10n.regionLabel,
                            _user.region != null
                                ? _regionLabel(_user.region!)
                                : l10n.notAvailable,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  String _regionLabel(String region) {
    final auth = context.read<AuthController>();
    for (final candidate in auth.regions) {
      if (candidate.code == region) return candidate.name;
    }
    return region;
  }

  Widget _buildDetailRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: Theme.of(context).textTheme.bodyLarge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _genderLabel(String gender, AppLocalizations l10n) {
  return switch (gender) {
    'm' => l10n.genderMale,
    'w' => l10n.genderFemale,
    'd' => l10n.genderDiverse,
    _ => gender,
  };
}
