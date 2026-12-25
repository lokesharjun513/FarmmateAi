import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../app/theme/theme_mode_provider.dart';
import '../../../../app/localization/locale_provider.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../notifications/presentation/screens/notification_preferences_screen.dart';
import '../../../notifications/providers/notification_provider.dart';
import '../../../tasks/providers/task_provider.dart';
import '../../../../shared/widgets/app_version_label.dart';
import '../../../../shared/widgets/farm_mate_brand_tile.dart';

/// Profile and settings hub.
///
/// Reached from the Home header (the bottom navigation has five tabs and no
/// Profile tab). Grouped iOS-Settings-inspired sections preserve the existing
/// profile, appearance and logout functionality.
class ProfileTabScreen extends StatelessWidget {
  const ProfileTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final authProvider = context.watch<AuthProvider>();
    final user = authProvider.user;

    final name = user?.fullName.trim() ?? '';
    final displayName = name.isNotEmpty ? name : l10n.t('farmer');

    final mobile = user?.mobile.trim() ?? '';
    final displayMobile = mobile.isNotEmpty ? mobile : l10n.t('mobileNumber');

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
          physics: const BouncingScrollPhysics(),
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('profile_back'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(
                    Icons.chevron_left_rounded,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  l10n.t('profile'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _ProfileHeader(name: displayName, mobile: displayMobile),
            const SizedBox(height: 22),
            _SettingsSection(
              title: l10n.t('account'),
              rows: [
                _SettingsRow(
                  key: const Key('profile_edit'),
                  icon: Icons.person_outline_rounded,
                  color: colors.blue,
                  title: l10n.t('personalInformation'),
                  subtitle: l10n.t('personalInformationHint'),
                  onTap: () => context.push('/edit-profile'),
                ),
                _SettingsRow(
                  icon: Icons.lock_outline_rounded,
                  color: colors.textSecondary,
                  title: l10n.t('accountSecurity'),
                  subtitle: l10n.t('accountSecurityHint'),
                  onTap: () {
                    _notYet(context, l10n.t('accountSecurity'));
                  },
                ),
              ],
            ),
            _SettingsSection(
              title: l10n.t('preferences'),
              rows: [
                _SettingsRow(
                  icon: Icons.translate_rounded,
                  color: colors.primaryAction,
                  title: l10n.t('language'),
                  subtitle: 'English · తెలుగు · हिन्दी',
                  onTap: () => _pickLanguage(context),
                ),
                _SettingsRow(
                  key: const Key('profile_appearance'),
                  icon: Icons.brightness_6_outlined,
                  color: colors.orange,
                  title: l10n.t('appearance'),
                  subtitle: _appearanceLabel(context),
                  onTap: () => _pickAppearance(context),
                ),
                _SettingsRow(
                  icon: Icons.notifications_none_rounded,
                  color: colors.critical,
                  title: l10n.t('notifications'),
                  subtitle: l10n.t('notificationsRowHint'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NotificationPreferencesScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
            _SettingsSection(
              title: l10n.t('support'),
              rows: [
                _SettingsRow(
                  icon: Icons.help_outline_rounded,
                  color: colors.textSecondary,
                  title: l10n.t('helpSupport'),
                  subtitle: l10n.t('helpSupportHint'),
                  onTap: () => _notYet(context, l10n.t('helpSupport')),
                ),
                _SettingsRow(
                  icon: Icons.info_outline_rounded,
                  color: colors.textSecondary,
                  title: l10n.t('aboutApp'),
                  subtitle: '',
                  subtitleWidget: AppVersionLabel(
                    builder: (context, value) => Text(
                      l10n.t('versionLabel', {'value': value}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      icon: const Center(child: FarmMateBrandTile(size: 64)),
                      title: Text(l10n.t('aboutApp')),
                      content: AppVersionLabel(
                        builder: (_, value) => Text(
                          l10n.t('versionLabel', {'value': value}),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            MaterialLocalizations.of(context).closeButtonLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _LogoutButton(),
            const SizedBox(height: 20),
            Center(
              child: Text(
                'FarmMate AI',
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _pickLanguage(BuildContext context) async {
    final provider = context.read<LocaleProvider>();

    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.colors;

        const options = [('en', 'English'), ('te', 'తెలుగు'), ('hi', 'हिन्दी')];

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.t('language'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                for (final (code, label) in options)
                  ListTile(
                    key: Key('language_$code'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      label,
                      style: TextStyle(color: colors.textPrimary, fontSize: 16),
                    ),
                    trailing: provider.languageCode == code
                        ? Icon(Icons.check_rounded, color: colors.primaryAction)
                        : null,
                    onTap: () {
                      provider.setLanguageCode(code);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _appearanceLabel(BuildContext context) {
    final mode = context.watch<ThemeModeProvider>().mode;

    return switch (mode) {
      ThemeMode.light => context.l10n.t('light'),
      ThemeMode.dark => context.l10n.t('dark'),
      ThemeMode.system => context.l10n.t('system'),
    };
  }

  static Future<void> _pickAppearance(BuildContext context) async {
    final provider = context.read<ThemeModeProvider>();

    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.colors;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.t('appearance'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                for (final mode in ThemeMode.values)
                  ListTile(
                    key: Key('appearance_${mode.name}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      switch (mode) {
                        ThemeMode.light => context.l10n.t('light'),
                        ThemeMode.dark => context.l10n.t('dark'),
                        ThemeMode.system => context.l10n.t('system'),
                      },
                      style: TextStyle(color: colors.textPrimary, fontSize: 16),
                    ),
                    subtitle: Text(
                      switch (mode) {
                        ThemeMode.light => context.l10n.t('lightHint'),
                        ThemeMode.dark => context.l10n.t('darkHint'),
                        ThemeMode.system => context.l10n.t('systemHint'),
                      },
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    trailing: provider.mode == mode
                        ? Icon(Icons.check_rounded, color: colors.primaryAction)
                        : null,
                    onTap: () {
                      provider.setMode(mode);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static void _notYet(BuildContext context, String label) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.t('comingLater', {'label': label})),
        ),
      );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.name, required this.mobile});

  final String name;
  final String mobile;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase())
        .take(2)
        .join();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              initials.isEmpty ? 'F' : initials,
              style: TextStyle(
                color: colors.primaryAction,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  mobile,
                  style: TextStyle(color: colors.textSecondary, fontSize: 14),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(FarmMateMetrics.groupRadius),
            ),
            child: Column(
              children: [
                for (var index = 0; index < rows.length; index++) ...[
                  rows[index],
                  if (index != rows.length - 1)
                    Divider(height: 0.6, indent: 56, color: colors.separator),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.subtitleWidget,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget? subtitleWidget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FarmMateMetrics.groupRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    subtitleWidget ??
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoutButton extends StatelessWidget {
  Future<void> _handleLogout(BuildContext context) async {
    final colors = context.colors;

    final pending = context.read<TaskProvider>().pendingCount;

    final l10n = context.l10n;

    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            l10n.t('logoutQuestion'),
            style: TextStyle(color: colors.textPrimary),
          ),
          content: Text(
            pending > 0
                ? l10n.t('logoutPending', {'count': pending})
                : l10n.t('logoutMessage'),
            style: TextStyle(color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.t('cancel')),
            ),
            FilledButton(
              key: const Key('logout_confirm'),
              style: FilledButton.styleFrom(backgroundColor: colors.critical),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.t('logout')),
            ),
          ],
        );
      },
    );

    if (shouldLogout != true || !context.mounted) return;

    final taskProvider = context.read<TaskProvider>();
    final notificationProvider = context.read<NotificationProvider>();
    final authProvider = context.read<AuthProvider>();

    // Isolate this account's local reminders/state before the token goes.
    await taskProvider.bindAccount(null);
    notificationProvider.reset();

    await authProvider.logout();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.groupRadius),
        child: InkWell(
          key: const Key('profile_logout'),
          borderRadius: BorderRadius.circular(FarmMateMetrics.groupRadius),
          onTap: () => _handleLogout(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.logout_rounded, size: 20, color: colors.critical),
                const SizedBox(width: 8),
                Text(
                  context.l10n.t('logout'),
                  style: TextStyle(
                    color: colors.critical,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
