import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/auth_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/user_role_localization.dart';
import '../models/auth_models.dart';
import '../services/admin_service.dart';
import '../widgets/app_drawer.dart';
import '../widgets/configuration_menu.dart';
import '../widgets/user_menu_button.dart';
import 'account_locked_page.dart';
import 'admin_user_detail_page.dart';
import 'login_page.dart';
import 'not_authorized_page.dart';

/// Super-admin-only user list backed by `GET /admin/users`.
class AdminUsersPage extends StatefulWidget {
  final void Function(BuildContext context, String route) onNavigate;
  final AdminService? adminService;

  const AdminUsersPage({
    super.key,
    required this.onNavigate,
    this.adminService,
  });

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  late final AdminService _adminService = widget.adminService ?? AdminService();
  List<AdminUserListItem> _users = [];
  bool _isLoading = true;
  bool _isForbidden = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadUsers();
    });
  }

  Future<void> _loadUsers() async {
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
      final users = await _adminService.getUsers();
      if (!mounted) return;
      // Reconcile a role rotated by the middleware while the request was away.
      await auth.syncSessionFromStorage();
      if (!mounted) return;
      setState(() {
        _users = users;
        _isLoading = false;
      });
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
      setState(() {
        _isForbidden = e.statusCode == 403;
        _errorMessage = e.statusCode == 403
            ? l10n.notAuthorizedMessage
            : l10n.adminUsersLoadFailed;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.adminUsersLoadFailed;
        _isLoading = false;
      });
    }
  }

  void _openDetails(AdminUserListItem user) {
    if (!context.read<AuthController>().isSuperAdmin) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AdminUserDetailPage(
          user: user,
          adminService: _adminService,
          onUserUpdated: _updateUser,
          onUserRemoved: () => _loadUsers(),
        ),
      ),
    );
  }

  void _updateUser(User updated) {
    if (!mounted) return;
    setState(() {
      final index = _users.indexWhere((user) => user.id == updated.id);
      if (index != -1) {
        _users[index] = AdminUserListItem.fromUser(updated);
      }
    });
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
          _loadUsers();
        },
      );
    }

    final l10n = AppLocalizations.of(context);
    return Scaffold(
      drawer: AppDrawer(selectedRoute: 'users', onSelect: widget.onNavigate),
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(l10n.adminUsers),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _loadUsers,
            icon: const Icon(Icons.refresh),
            tooltip: l10n.reload,
          ),
          const ConfigurationMenu(),
          const UserMenuButton(),
        ],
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
                    onPressed: _loadUsers,
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            )
          : _users.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.adminUsersEmpty,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _users.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final user = _users[index];
                return Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: InkWell(
                    onTap: () => _openDetails(user),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            child: Text(
                              user.username.isNotEmpty
                                  ? user.username[0].toUpperCase()
                                  : '?',
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.username,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${l10n.roleLabel}: ${userRoleLabel(l10n, user.role)}',
                                ),
                                Text(
                                  user.isActive
                                      ? l10n.adminUserActiveStatus
                                      : l10n.adminUserInactiveStatus,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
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
