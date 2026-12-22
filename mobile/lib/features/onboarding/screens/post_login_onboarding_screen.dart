import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/utils/secure_logging.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../app/theme/farmmate_theme.dart';
import '../../../features/weather/location_service.dart';
import '../../../shared/widgets/ios/ios_controls.dart';
import '../../../shared/widgets/ios/ios_layout.dart';
import '../../../shared/widgets/ios/ios_states.dart';
import '../../auth/providers/auth_provider.dart';
import '../../farm/data/farm_repository.dart';
import '../../farm/data/models/farm_model.dart';
import '../../farm/presentation/widgets/add_farm_form.dart';
import '../../farmer/data/farmer_repository.dart';
import '../../farmer/data/models/farmer_profile_model.dart';

class PostLoginOnboardingScreen extends StatefulWidget {
  const PostLoginOnboardingScreen({
    super.key,
    this.locationService,
    this.farmerRepository,
    this.farmRepository,
  });

  final LocationService? locationService;
  final FarmerRepository? farmerRepository;
  final FarmRepository? farmRepository;

  @override
  State<PostLoginOnboardingScreen> createState() =>
      _PostLoginOnboardingScreenState();
}

class _PostLoginOnboardingScreenState extends State<PostLoginOnboardingScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final LocationService _locationService;
  late final FarmerRepository _farmerRepository;

  late final AnimationController _animationController;

  int _step = 0;

  String? _selectedLanguage;
  String? _selectedExperience;

  LocationData? _locationData;

  bool _locationLoading = false;
  bool _locationCompleted = false;
  bool _isSubmitting = false;
  String? _locationError;
  DeviceLocationAccess _locationAccess = DeviceLocationAccess.unknown;
  int? _farmFormGeneration;

  final List<String> _languages = const [
    'English',
    'Telugu',
    'Hindi',
    'Tamil',
    'Kannada',
    'Malayalam',
  ];

  final List<_ExperienceOption> _experiences = const [
    _ExperienceOption(
      id: 'new',
      titleKey: 'onboardingExpNewTitle',
      subtitleKey: 'onboardingExpNewSubtitle',
      icon: Icons.spa_rounded,
      years: 0,
    ),
    _ExperienceOption(
      id: '1-3',
      titleKey: 'onboardingExp1to3Title',
      subtitleKey: 'onboardingExp1to3Subtitle',
      icon: Icons.eco_rounded,
      years: 2,
    ),
    _ExperienceOption(
      id: '3-10',
      titleKey: 'onboardingExp3to10Title',
      subtitleKey: 'onboardingExp3to10Subtitle',
      icon: Icons.agriculture_rounded,
      years: 6,
    ),
    _ExperienceOption(
      id: '10+',
      titleKey: 'onboardingExp10Title',
      subtitleKey: 'onboardingExp10Subtitle',
      icon: Icons.landscape_rounded,
      years: 10,
    ),
  ];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _locationService = widget.locationService ?? const LocationService();
    _farmerRepository = widget.farmerRepository ?? FarmerRepository();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _animationController.forward();
      _requestLocation();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _animationController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from the system settings page: refresh the access state
    // so the location step offers "Try Again" once the farmer enabled
    // permission or location services.
    if (state == AppLifecycleState.resumed &&
        _step == 0 &&
        !_locationLoading &&
        !_locationCompleted) {
      _refreshLocationAccess();
    }
  }

  Future<void> _refreshLocationAccess() async {
    try {
      final access = await _locationService.checkAccess();

      if (!mounted || _step != 0) {
        return;
      }

      setState(() {
        _locationAccess = access;

        if (access == DeviceLocationAccess.granted) {
          _locationError = null;
        }
      });
    } catch (_) {
      // Keep the previous state; the farmer can still continue without
      // location.
    }
  }

  // ============================================================
  // LOCATION
  // ============================================================

  Future<void> _requestLocation() async {
    if (_locationLoading) {
      return;
    }

    setState(() {
      _locationLoading = true;
      _locationError = null;
    });

    LocationData? location;
    Object? failure;

    try {
      location = await _locationService.getCurrentLocation();
    } catch (e) {
      failure = e;
    }

    if (!mounted) {
      return;
    }

    // The service returns null (instead of throwing) for permission
    // problems. Check the access state so the UI can offer the right
    // action: retry, open settings, or continue without location.
    var access = DeviceLocationAccess.unknown;

    if (location == null) {
      try {
        access = await _locationService.checkAccess();
      } catch (_) {
        access = DeviceLocationAccess.unknown;
      }

      if (!mounted) {
        return;
      }
    }

    setState(() {
      _locationLoading = false;
      _locationAccess = access;

      if (location != null) {
        _locationData = location;
        _locationCompleted = true;
        _step = 1;
      } else {
        _locationCompleted = false;
        _locationError = _locationErrorMessage(access, failure);
      }
    });

    if (location == null) {
      // Stay on the location step so the farmer can retry or choose
      // "Continue Without Location" explicitly. Never auto-advance on
      // failure: the previous behavior silently skipped the decision.
      return;
    }

    secureDebugPrint('--------------------------------');
    secureDebugPrint('FarmMate Onboarding Location');
    secureDebugPrint('Location: ${location.locationName}');
    secureDebugPrint('Latitude: [REDACTED]');
    secureDebugPrint('Longitude: [REDACTED]');
    secureDebugPrint('State: ${location.state}');
    secureDebugPrint('District: ${location.district}');
    secureDebugPrint('Mandal: ${location.mandal}');
    secureDebugPrint('Village: ${location.village}');
    secureDebugPrint('--------------------------------');

    _restartAnimation();
  }

  String _locationErrorMessage(DeviceLocationAccess access, Object? failure) {
    final l10n = context.l10n;

    if (failure is TimeoutException) {
      return l10n.t('onboardingLocationTimeout');
    }

    switch (access) {
      case DeviceLocationAccess.deniedForever:
        return l10n.t('onboardingLocationDeniedForever');
      case DeviceLocationAccess.denied:
        return l10n.t('onboardingLocationDenied');
      case DeviceLocationAccess.serviceDisabled:
        return l10n.t('onboardingLocationServiceOff');
      case DeviceLocationAccess.granted:
        return l10n.t('onboardingLocationNotFound');
      case DeviceLocationAccess.unknown:
        if (failure != null) {
          return _extractErrorMessage(failure);
        }

        return l10n.t('onboardingLocationUnknown');
    }
  }

  void _continueWithoutLocation() {
    setState(() {
      _step = 1;
    });

    _restartAnimation();
  }

  Future<void> _openSettings({required bool appSettings}) async {
    try {
      final opened = appSettings
          ? await _locationService.openAppSettings()
          : await _locationService.openLocationSettings();

      if (!opened && mounted) {
        _showMessage(context.l10n.t('onboardingOpenSettingsFailed'));
      }
    } catch (_) {
      if (mounted) {
        _showMessage(context.l10n.t('onboardingOpenSettingsFailed'));
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  String _extractErrorMessage(Object error) {
    final message = error.toString().trim();

    if (message.startsWith('Exception: ')) {
      return message.substring('Exception: '.length).trim();
    }

    return message.isEmpty
        ? context.l10n.t('onboardingLocationUnable')
        : message;
  }

  // ============================================================
  // NEXT
  // ============================================================

  void _next() {
    // ----------------------------------------------------------
    // LANGUAGE
    // ----------------------------------------------------------

    if (_step == 1) {
      if (_selectedLanguage == null) {
        return;
      }

      setState(() {
        _step = 2;
      });

      _restartAnimation();
      return;
    }

    // ----------------------------------------------------------
    // EXPERIENCE
    // ----------------------------------------------------------

    if (_step == 2) {
      if (_selectedExperience == null) {
        return;
      }

      setState(() {
        _step = 3;
      });

      _restartAnimation();
      return;
    }

    // ----------------------------------------------------------
    // FARM SETUP
    // ----------------------------------------------------------

    if (_step == 3) {
      _showFarmChoiceSheet();
    }
  }

  // ============================================================
  // BACK
  // ============================================================

  void _back() {
    if (_step <= 1) {
      return;
    }

    setState(() {
      _step--;
    });

    _restartAnimation();
  }

  // ============================================================
  // ANIMATION
  // ============================================================

  void _restartAnimation() {
    _animationController
      ..reset()
      ..forward();
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }

        // Step 4 is owned by AddFarmForm's own PopScope so backing out can
        // confirm discard and return to this step instead of popping the
        // onboarding route.
        if (_step == 4) {
          return;
        }

        _back();
      },
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FarmMateMetrics.screenMargin,
            ),
            child: Column(
              children: [
                _buildTopBar(),

                Expanded(
                  child: AnimatedBuilder(
                    animation: _animationController,
                    builder: (context, child) {
                      final animation = CurvedAnimation(
                        parent: _animationController,
                        curve: Curves.easeOutCubic,
                      );

                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.025),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: _buildCurrentStep(),
                  ),
                ),

                _buildBottomButton(),

                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // TOP BAR
  // ============================================================

  Widget _buildTopBar() {
    final colors = context.colors;

    return SizedBox(
      height: 64,
      child: Row(
        children: [
          if (_step > 1) _buildBackButton() else const SizedBox(width: 44),

          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.primaryAction.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: colors.primaryAction,
                      size: 16,
                    ),
                  ),

                  const SizedBox(width: 8),

                  Text(
                    'FarmMate AI',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 44),
        ],
      ),
    );
  }

  Widget _buildBackButton() {
    final colors = context.colors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _back,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: colors.textPrimary,
          ),
        ),
      ),
    );
  }

  // ============================================================
  // CURRENT STEP
  // ============================================================

  Widget _buildCurrentStep() {
    switch (_step) {
      case 0:
        return _buildLocationStep();

      case 1:
        return _buildLanguageStep();

      case 2:
        return _buildExperienceStep();

      case 3:
        return _buildFarmSetupStep();

      case 4:
        return _buildFarmFormStep();

      default:
        return const SizedBox.shrink();
    }
  }

  // ============================================================
  // LOCATION
  // ============================================================

  Widget _buildLocationStep() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildLargeIcon(Icons.location_on_rounded),

            const SizedBox(height: 28),

            Text(
              l10n.t('onboardingLocationTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
              ),
            ),

            const SizedBox(height: 10),

            Text(
              l10n.t('onboardingLocationBody'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),

            const SizedBox(height: 30),

            if (_locationLoading)
              _buildLocationLoading()
            else if (_locationData != null)
              _buildDetectedLocation(_locationData!)
            else
              _buildLocationUnavailableWithErrorActions(),

            const SizedBox(height: 18),

            Text(
              l10n.t('onboardingLocationContinueHint'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationLoading() {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 23,
            height: 23,
            child: CircularProgressIndicator(
              strokeWidth: 2.3,
              color: colors.primaryAction,
            ),
          ),

          const SizedBox(width: 13),

          Expanded(
            child: Text(
              context.l10n.t('onboardingFindingLocation'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetectedLocation(LocationData location) {
    final colors = context.colors;
    final l10n = context.l10n;

    final parts = <String>[
      if (location.village?.trim().isNotEmpty == true) location.village!.trim(),
      if (location.mandal?.trim().isNotEmpty == true) location.mandal!.trim(),
      if (location.district?.trim().isNotEmpty == true)
        location.district!.trim(),
      if (location.state?.trim().isNotEmpty == true) location.state!.trim(),
    ];

    final displayLocation = parts.isNotEmpty
        ? parts.join(', ')
        : location.locationName;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              Icons.location_on_rounded,
              color: colors.primaryAction,
              size: 23,
            ),
          ),

          const SizedBox(width: 13),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('onboardingLocationDetected'),
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  displayLocation,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),

          Icon(
            Icons.check_circle_rounded,
            color: colors.primaryAction,
            size: 22,
          ),
        ],
      ),
    );
  }

  Widget _buildLocationUnavailable() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.fillSubtle,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              Icons.location_off_rounded,
              color: colors.textSecondary,
              size: 22,
            ),
          ),

          const SizedBox(width: 13),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('onboardingLocationUnavailable'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  _locationError ?? l10n.t('onboardingLocationLaterHint'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationUnavailableWithErrorActions() {
    final l10n = context.l10n;

    final permanentlyDenied =
        _locationAccess == DeviceLocationAccess.deniedForever;
    final serviceDisabled =
        _locationAccess == DeviceLocationAccess.serviceDisabled;

    return Column(
      children: [
        _buildLocationUnavailable(),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: IOSSecondaryButton(
                label: permanentlyDenied
                    ? l10n.t('onboardingOpenSettings')
                    : serviceDisabled
                    ? l10n.t('onboardingTurnOnLocation')
                    : l10n.t('onboardingTryAgain'),
                onPressed: permanentlyDenied || serviceDisabled
                    ? () => _openSettings(appSettings: permanentlyDenied)
                    : _requestLocation,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: IOSPrimaryButton(
                label: l10n.t('onboardingContinueWithoutLocation'),
                onPressed: _continueWithoutLocation,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ============================================================
  // LANGUAGE
  // ============================================================

  Widget _buildLanguageStep() {
    final colors = context.colors;
    final l10n = context.l10n;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 30),

          _buildStepLabel(l10n.t('onboardingStepLanguage')),

          const SizedBox(height: 12),

          Text(
            l10n.t('onboardingLanguageTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.12,
              letterSpacing: -0.8,
            ),
          ),

          const SizedBox(height: 10),

          Text(
            l10n.t('onboardingLanguageBody'),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),

          const SizedBox(height: 20),

          IOSGroupedSection(
            children: _languages.map(_buildLanguageOption).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageOption(String language) {
    final colors = context.colors;
    final selected = _selectedLanguage == language;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedLanguage = language;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        color: selected
            ? colors.primaryAction.withValues(alpha: 0.08)
            : Colors.transparent,
        child: Row(
          children: [
            Expanded(
              child: Text(
                _languageDisplayName(language),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),

            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.primaryAction : Colors.transparent,
                border: Border.all(
                  color: selected ? colors.primaryAction : colors.separator,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Icon(Icons.check_rounded, size: 14, color: colors.onAccent)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  /// Language names are proper nouns, so each is shown in its own script.
  String _languageDisplayName(String language) {
    switch (language) {
      case 'Telugu':
        return 'తెలుగు';
      case 'Hindi':
        return 'हिन्दी';
      case 'Tamil':
        return 'தமிழ்';
      case 'Kannada':
        return 'ಕನ್ನಡ';
      case 'Malayalam':
        return 'മലയാളം';
      default:
        return language;
    }
  }

  // ============================================================
  // EXPERIENCE
  // ============================================================

  Widget _buildExperienceStep() {
    final colors = context.colors;
    final l10n = context.l10n;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 30),

          _buildStepLabel(l10n.t('onboardingStepExperience')),

          const SizedBox(height: 12),

          Text(
            l10n.t('onboardingExperienceTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.12,
              letterSpacing: -0.8,
            ),
          ),

          const SizedBox(height: 10),

          Text(
            l10n.t('onboardingExperienceBody'),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),

          const SizedBox(height: 20),

          IOSGroupedSection(
            children: _experiences.map(_buildExperienceOption).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildExperienceOption(_ExperienceOption experience) {
    final colors = context.colors;
    final l10n = context.l10n;
    final selected = _selectedExperience == experience.id;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedExperience = experience.id;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(14),
        color: selected
            ? colors.primaryAction.withValues(alpha: 0.08)
            : Colors.transparent,
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                experience.icon,
                color: colors.primaryAction,
                size: 21,
              ),
            ),

            const SizedBox(width: 13),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.t(experience.titleKey),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const SizedBox(height: 2),

                  Text(
                    l10n.t(experience.subtitleKey),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),

            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: selected
                  ? Icon(
                      Icons.check_circle_rounded,
                      key: const ValueKey('selected'),
                      color: colors.primaryAction,
                      size: 23,
                    )
                  : Icon(
                      Icons.radio_button_unchecked_rounded,
                      key: const ValueKey('unselected'),
                      color: colors.separator,
                      size: 23,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // FARM SETUP
  // ============================================================

  Widget _buildFarmSetupStep() {
    final colors = context.colors;
    final l10n = context.l10n;

    return Center(
      child: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 12),

            _buildFarmHero(),

            const SizedBox(height: 30),

            Text(
              l10n.t('onboardingFarmSetupTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 29,
                fontWeight: FontWeight.w800,
                height: 1.12,
                letterSpacing: -0.9,
              ),
            ),

            const SizedBox(height: 12),

            Text(
              l10n.t('onboardingFarmSetupBody'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),

            const SizedBox(height: 26),

            _buildPersonalizationCard(),

            const SizedBox(height: 18),

            Text(
              l10n.t('onboardingFarmLater'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textTertiary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFarmFormStep() {
    return AddFarmForm(
      repository: widget.farmRepository,
      initialLocation: _locationData?.toFarmLocationData(),
      successActionLabel: context.l10n.t('farmGoToDashboard'),
      onContinue: _finishOnboardingWithFarm,
      onExit: _leaveFarmForm,
    );
  }

  void _leaveFarmForm() {
    if (!mounted || _step != 4) {
      return;
    }

    setState(() {
      _step = 3;
    });

    _restartAnimation();
  }

  void _finishOnboardingWithFarm(FarmModel farm) {
    if (!mounted) {
      return;
    }

    final generation = _farmFormGeneration;

    if (generation != null && !AuthSession.isCurrentGeneration(generation)) {
      return;
    }

    context.read<AuthProvider>().markFarmerProfileCreated();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.t('farmAddedSuccess', {'name': farm.farmName}),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );

    context.go('/dashboard');
  }

  Widget _buildFarmHero() {
    final colors = context.colors;

    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primaryAction.withValues(alpha: 0.05),
          ),
        ),

        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primaryAction.withValues(alpha: 0.12),
          ),
          child: Icon(
            Icons.agriculture_rounded,
            color: colors.primaryAction,
            size: 52,
          ),
        ),

        Positioned(
          right: 4,
          top: 8,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: colors.primaryAction,
              size: 17,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPersonalizationCard() {
    final l10n = context.l10n;

    return IOSCard(
      child: Column(
        children: [
          _buildBenefitRow(
            icon: Icons.psychology_alt_rounded,
            title: l10n.t('onboardingBenefitAiTitle'),
            subtitle: l10n.t('onboardingBenefitAiSubtitle'),
          ),

          const SizedBox(height: 14),

          _buildBenefitRow(
            icon: Icons.eco_rounded,
            title: l10n.t('onboardingBenefitCropsTitle'),
            subtitle: l10n.t('onboardingBenefitCropsSubtitle'),
          ),

          const SizedBox(height: 14),

          _buildBenefitRow(
            icon: Icons.cloud_rounded,
            title: l10n.t('onboardingBenefitLocalTitle'),
            subtitle: l10n.t('onboardingBenefitLocalSubtitle'),
          ),
        ],
      ),
    );
  }

  Widget _buildBenefitRow({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final colors = context.colors;

    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.primaryAction.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: colors.primaryAction, size: 21),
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
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),

              const SizedBox(height: 2),

              Text(
                subtitle,
                style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ============================================================
  // BOTTOM BUTTON
  // ============================================================

  Widget _buildBottomButton() {
    if (_step == 0) {
      return const SizedBox(height: 52);
    }

    if (_step == 4) {
      return const SizedBox.shrink();
    }

    final enabled =
        !_isSubmitting &&
        (_step == 1
            ? _selectedLanguage != null
            : _step == 2
            ? _selectedExperience != null
            : true);

    return IOSPrimaryButton(
      label: context.l10n.t('onboardingContinue'),
      icon: Icons.arrow_forward_rounded,
      loading: _isSubmitting,
      onPressed: enabled ? _next : null,
    );
  }

  // ============================================================
  // FARM CHOICE
  // ============================================================

  Future<void> _showFarmChoiceSheet() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return _buildFarmChoiceSheet(sheetContext);
      },
    );

    if (!mounted || result == null) return;

    if (result) {
      await _completeOnboarding(showFarmSetupMessage: true);
      return;
    }

    await _openFarmForm();
  }

  Future<void> _openFarmForm() async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
    });

    final generation = AuthSession.currentGeneration;

    final saved = await _saveFarmerProfile();

    if (!_canMutateState(generation)) return;

    setState(() {
      _isSubmitting = false;

      if (saved) {
        _step = 4;
        _farmFormGeneration = generation;
      }
    });

    if (saved) {
      _restartAnimation();
    }
  }

  Future<void> _completeOnboarding({required bool showFarmSetupMessage}) async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
    });

    final generation = AuthSession.currentGeneration;

    final saved = await _saveFarmerProfile();

    if (!_canMutateState(generation)) return;

    if (!saved) {
      setState(() {
        _isSubmitting = false;
      });

      return;
    }

    if (!mounted) return;

    context.read<AuthProvider>().markFarmerProfileCreated();

    if (showFarmSetupMessage) {
      _showMessage(context.l10n.t('onboardingProfileSaved'));
    }

    context.go('/dashboard');
  }

  Future<bool> _saveFarmerProfile() async {
    final language = _selectedLanguage;
    final experienceId = _selectedExperience;

    if (language == null || experienceId == null) {
      return false;
    }

    final experience = _experiences.firstWhere(
      (option) => option.id == experienceId,
    );

    final generation = AuthSession.currentGeneration;

    try {
      final existingProfile = await _farmerRepository.getProfile();

      if (!_canMutateState(generation)) {
        return false;
      }

      FarmerProfileModel saved;

      if (existingProfile == null) {
        try {
          saved = await _farmerRepository.createProfile(
            preferredLanguage: language,
            experienceYears: experience.years,
            completeOnboarding: true,
          );
        } on FarmerProfileAlreadyExistsException {
          // A duplicate submission or a lost response: the profile was
          // already committed. Refresh and continue idempotently
          // instead of creating a second profile.
          final recovered = await _farmerRepository.getProfile(
            forceRefresh: true,
          );

          if (!_canMutateState(generation)) {
            return false;
          }

          if (recovered == null) {
            rethrow;
          }

          saved = await _farmerRepository.updateProfile(
            preferredLanguage: language,
            experienceYears: experience.years,
            completeOnboarding: true,
          );
        }
      } else {
        saved = await _farmerRepository.updateProfile(
          preferredLanguage: language,
          experienceYears: experience.years,
          completeOnboarding: true,
        );
      }

      if (!_canMutateState(generation)) {
        return false;
      }

      if (!saved.onboardingCompleted) {
        if (mounted) {
          _showMessage(context.l10n.t('onboardingIncomplete'));
        }

        return false;
      }

      return true;
    } catch (e) {
      if (!_canMutateState(generation)) {
        return false;
      }

      _showMessage(_extractErrorMessage(e));

      return false;
    }
  }

  /// True only when the widget is still mounted and the authentication
  /// session has not changed since [generation] was captured. Prevents a
  /// delayed response from a previous account from mutating the state of
  /// the current one (logout / account switch during onboarding).
  bool _canMutateState(int generation) {
    return mounted && AuthSession.isCurrentGeneration(generation);
  }

  Widget _buildFarmChoiceSheet(BuildContext sheetContext) {
    final colors = sheetContext.colors;
    final l10n = sheetContext.l10n;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: colors.separator,
                borderRadius: BorderRadius.circular(10),
              ),
            ),

            const SizedBox(height: 24),

            Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.agriculture_outlined,
                color: colors.primaryAction,
                size: 29,
              ),
            ),

            const SizedBox(height: 18),

            Text(
              l10n.t('onboardingSkipFarmTitle'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),

            const SizedBox(height: 9),

            Text(
              l10n.t('onboardingSkipFarmBody'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),

            const SizedBox(height: 22),

            _buildSkipInfo(sheetContext),

            const SizedBox(height: 22),

            // --------------------------------------------------
            // CONFIRM SKIP
            // --------------------------------------------------
            IOSPrimaryButton(
              label: l10n.t('onboardingSkipConfirm'),
              onPressed: () {
                Navigator.pop(sheetContext, true);
              },
            ),

            const SizedBox(height: 10),

            // --------------------------------------------------
            // ADD FARM
            // --------------------------------------------------
            IOSSecondaryButton(
              label: l10n.t('onboardingAddMyFarm'),
              onPressed: () {
                Navigator.pop(sheetContext, false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkipInfo(BuildContext sheetContext) {
    return IOSNotice(
      icon: Icons.info_outline_rounded,
      color: sheetContext.colors.primaryAction,
      text: sheetContext.l10n.t('onboardingSkipInfo'),
    );
  }

  // ============================================================
  // UI HELPERS
  // ============================================================

  Widget _buildStepLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        color: context.colors.primaryAction,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.3,
      ),
    );
  }

  Widget _buildLargeIcon(IconData icon) {
    final colors = context.colors;

    return Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 39, color: colors.primaryAction),
    );
  }
}

// ============================================================
// EXPERIENCE MODEL
// ============================================================

class _ExperienceOption {
  final String id;
  final String titleKey;
  final String subtitleKey;
  final IconData icon;
  final int years;

  const _ExperienceOption({
    required this.id,
    required this.titleKey,
    required this.subtitleKey,
    required this.icon,
    required this.years,
  });
}
