import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../data/farmer_repository.dart';
import '../../data/models/farmer_profile_model.dart';

/// Edit the farmer's language preference and farming experience.
///
/// Stored values stay language-independent; the repository and save/rollback
/// behaviour are unchanged from the original form.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final FarmerRepository _repository = FarmerRepository();

  FarmerProfileModel? _profile;

  String _selectedLanguage = 'English';
  int _experienceYears = 1;

  bool _isLoading = true;
  bool _isSaving = false;

  static const List<String> _languages = [
    'English',
    'తెలుగు',
    'தமிழ்',
    'हिन्दी',
    'ಕನ್ನಡ',
    'मराठी',
    'বাংলা',
    'ਪੰਜਾਬੀ',
    'ગુજરાતી',
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final profile = await _repository.getProfile();

      if (!mounted) return;

      if (profile == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.t('profileNotFound'))),
        );

        Navigator.of(context).pop();
        return;
      }

      setState(() {
        _profile = profile;
        _selectedLanguage = profile.preferredLanguage;
        _experienceYears = profile.experienceYears.clamp(1, 50);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _saveProfile() async {
    if (_profile == null || _isSaving) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final updatedProfile = await _repository.updateProfile(
        preferredLanguage: _selectedLanguage,
        experienceYears: _experienceYears,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _profile = updatedProfile;
        _selectedLanguage = updatedProfile.preferredLanguage;
        _experienceYears = updatedProfile.experienceYears.clamp(1, 50);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.t('profileUpdated')),
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Return to Profile screen.
      context.pop();
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _pickLanguage() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        final l10n = sheetContext.l10n;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('preferredLanguage'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    children: [
                      for (final language in _languages)
                        ListTile(
                          key: Key('edit_profile_language_$language'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            language,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 15,
                            ),
                          ),
                          trailing: _selectedLanguage == language
                              ? Icon(
                                  Icons.check_rounded,
                                  color: colors.primaryAction,
                                )
                              : null,
                          onTap: () => Navigator.of(sheetContext).pop(language),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;

    setState(() {
      _selectedLanguage = selected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return IOSPage(
      title: context.l10n.t('editProfile'),
      child: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: colors.primaryAction),
            )
          : _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final l10n = context.l10n;
    final user = context.read<AuthProvider>().user;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      physics: const BouncingScrollPhysics(),
      children: [
        const _ProfileHeader(),
        const SizedBox(height: 20),
        IOSGroupedSection(
          title: l10n.t('personalInformation'),
          children: [
            _ReadOnlyRow(
              icon: Icons.person_outline_rounded,
              label: l10n.t('name'),
              value: user?.fullName ?? l10n.t('farmer'),
            ),
            _ReadOnlyRow(
              icon: Icons.phone_outlined,
              label: l10n.t('mobileNumber'),
              value: user?.mobile ?? l10n.t('mobileNumber'),
            ),
          ],
        ),
        IOSGroupedSection(
          title: l10n.t('farmingProfile'),
          children: [
            IOSSettingsRow(
              key: const Key('edit_profile_language'),
              icon: Icons.language_rounded,
              title: l10n.t('preferredLanguage'),
              subtitle: _selectedLanguage,
              onTap: _pickLanguage,
            ),
            _ExperienceRow(
              years: _experienceYears,
              onDecrease: _experienceYears > 1
                  ? () {
                      setState(() {
                        _experienceYears--;
                      });
                    }
                  : null,
              onIncrease: _experienceYears < 50
                  ? () {
                      setState(() {
                        _experienceYears++;
                      });
                    }
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 6),
        IOSPrimaryButton(
          label: l10n.t('saveChanges'),
          icon: Icons.check_rounded,
          loading: _isSaving,
          onPressed: _saveProfile,
        ),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return IOSCard(
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.agriculture_rounded,
              color: colors.primaryAction,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              context.l10n.t('updateFarmingProfile'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: colors.primaryAction),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.lock_outline_rounded,
            color: colors.textTertiary,
            size: 16,
          ),
        ],
      ),
    );
  }
}

class _ExperienceRow extends StatelessWidget {
  const _ExperienceRow({
    required this.years,
    required this.onDecrease,
    required this.onIncrease,
  });

  final int years;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.agriculture_outlined,
                color: colors.primaryAction,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                context.l10n.t('farmingExperience'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _StepButton(icon: Icons.remove_rounded, onTap: onDecrease),
              const SizedBox(width: 24),
              AnimatedSwitcher(
                duration: FarmMotion.duration(context),
                switchInCurve: FarmMotion.enter,
                switchOutCurve: FarmMotion.exit.flipped,
                transitionBuilder: (child, animation) {
                  return ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  );
                },
                child: Container(
                  key: ValueKey(years),
                  width: 96,
                  height: 74,
                  decoration: BoxDecoration(
                    color: colors.primaryAction.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$years',
                        style: TextStyle(
                          color: colors.primaryAction,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.t('years'),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 24),
              _StepButton(icon: Icons.add_rounded, onTap: onIncrease),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;

    return PressScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.fillSubtle,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: enabled ? colors.primaryAction : colors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}
