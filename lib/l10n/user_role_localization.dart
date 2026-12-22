import '../models/auth_models.dart';
import 'app_localizations.dart';

/// Returns a localized label without ever converting an unknown role to admin.
String userRoleLabel(AppLocalizations l10n, UserRole? role) {
  return switch (role) {
    UserRole.user => l10n.userRoleUser,
    UserRole.questionAdmin => l10n.userRoleQuestionAdmin,
    UserRole.superAdmin => l10n.userRoleSuperAdmin,
    null => l10n.userRoleUnknown,
  };
}
