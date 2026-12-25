import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../widgets/seedling_illustration.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../data/models/crop_recommendation_model.dart';
import '../../providers/crop_provider.dart';
import '../../providers/crop_recommendation_provider.dart';
import '../crop_creation_outcome.dart';
import '../crop_form_utils.dart';
import 'ai_loading_screen.dart';
import 'crop_create_screen.dart';
import 'crop_season_details_screen.dart';

/// Screen 04: AI Recommended Crops (premium redesign).
///
/// Shows the AI-recommended crops for the farm with the real AI confidence
/// score ("88% Match"), a radio-style selection, a re-recommend action that
/// bypasses the cache, and navigation into either the crop season details
/// (Screen 05) or manual entry (Screen 05A).
///
/// The [cropProvider] is passed explicitly (not read from the context)
/// because this screen is pushed as its own route: the app-wide providers
/// live inside the dashboard route, so an implicit context lookup would fail
/// on device and make the action buttons appear dead.
class RecommendedCropsScreen extends StatefulWidget {
  const RecommendedCropsScreen({
    super.key,
    required this.farm,
    required this.sowingDate,
    required this.provider,
    required this.cropProvider,
  });

  final FarmModel farm;
  final DateTime sowingDate;
  final CropRecommendationProvider provider;
  final CropProvider cropProvider;

  @override
  State<RecommendedCropsScreen> createState() => _RecommendedCropsScreenState();
}

class _RecommendedCropsScreenState extends State<RecommendedCropsScreen> {
  RecommendedCropModel? _selectedRecommendation;
  bool _isOpeningDetails = false;
  bool _isRefreshing = false;

  /// Local/alternative names shown when the AI returns a formal crop name
  /// (e.g. "Chickpea" -> "Bengal gram"). Never fabricated; only present here.
  static const Map<String, String> _localNames = {
    'chickpea': 'Bengal gram',
    'blackgram': 'Urad dal',
    'urad': 'Urad dal',
    'rice': 'Paddy',
    'maize': 'Corn',
    'sugarcane': 'Sugar cane',
    'coriander': 'Cilantro',
    'sunflower': 'Surajmukhi',
  };

  @override
  void initState() {
    super.initState();
    // If a refresh drops the crop that was selected, clear the selection so
    // the user can never continue with a crop that is no longer recommended.
    widget.provider.addListener(_syncSelectionWithRecommendations);
  }

  @override
  void dispose() {
    widget.provider.removeListener(_syncSelectionWithRecommendations);
    super.dispose();
  }

  void _syncSelectionWithRecommendations() {
    final selected = _selectedRecommendation;

    if (selected == null || !mounted) {
      return;
    }

    final stillAvailable = widget.provider.recommendedCrops.any(
      (crop) => crop.cropName.trim() == selected.cropName.trim(),
    );

    if (!stillAvailable) {
      setState(() {
        _selectedRecommendation = null;
      });
    }
  }

  bool get _canContinue =>
      _selectedRecommendation != null && !_isOpeningDetails && !_isRefreshing;

  /// Opens the dedicated AI loading screen for a Re-recommend request.
  ///
  /// The screen drives the fresh request itself (forceRefresh) and pops back
  /// here when it finishes, so this screen never leaves the navigation stack
  /// and no duplicate recommendations screen can be created.
  Future<void> _openRefresh() async {
    if (_isOpeningDetails || _isRefreshing) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _isRefreshing = true;
    });

    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => RecommendationRefreshScreen(
            farm: widget.farm,
            sowingDate: widget.sowingDate,
            provider: widget.provider,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _continueToDetails() async {
    final recommendation = _selectedRecommendation;

    if (recommendation == null || _isOpeningDetails) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final cropProvider = widget.cropProvider;

    setState(() {
      _isOpeningDetails = true;
    });

    final outcome = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          // The details screen reads CropProvider from the context when it
          // submits, so it must be available above this pushed route too.
          value: cropProvider,
          child: CropSeasonDetailsScreen(
            farm: widget.farm,
            recommendation: recommendation,
            sowingDate: widget.sowingDate,
            provider: cropProvider,
          ),
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _isOpeningDetails = false;
    });

    if (outcome ?? false) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _enterManually() async {
    if (_isOpeningDetails) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final cropProvider = widget.cropProvider;

    setState(() {
      _isOpeningDetails = true;
    });

    final outcome = await Navigator.of(context).push<CropCreationOutcome>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: cropProvider,
          child: CropCreateScreen(
            farm: widget.farm,
            initialCropName: '',
            initialSowingDate: widget.sowingDate,
          ),
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _isOpeningDetails = false;
    });

    final cropWasSaved =
        outcome?.cropWasSaved ?? cropProvider.createdCrop != null;

    if (cropWasSaved) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return PopScope(
      canPop: !_isOpeningDetails,
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.fillSubtle,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                key: const Key('recommended_crops_back_button'),
                padding: EdgeInsets.zero,
                onPressed: _isOpeningDetails
                    ? null
                    : () => Navigator.of(context).pop(false),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: colors.textPrimary,
                  size: 21,
                ),
              ),
            ),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                l10n.t('recTitle'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: colors.primaryAction,
                    size: 15,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      l10n.t('recSubtitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: SingleChildScrollView(
            key: const Key('recommended_crops_scroll'),
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              FarmMateMetrics.screenMargin,
              4,
              FarmMateMetrics.screenMargin,
              24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FarmBanner(
                      farmName: widget.farm.farmName,
                      sowingDate: widget.sowingDate,
                    ),
                    const SizedBox(height: 10),
                    _RecommendationToolbar(
                      isRefreshing: _isRefreshing || widget.provider.isLoading,
                      onRefresh: _openRefresh,
                    ),
                    const SizedBox(height: 2),
                    ListenableBuilder(
                      listenable: widget.provider,
                      builder: (context, _) {
                        return _buildRecommendations(widget.provider);
                      },
                    ),
                    const SizedBox(height: 16),
                    const _AiInfoCard(),
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _BottomActionBar(
          selectedCropName: _selectedRecommendation?.cropName,
          isLoading: _isOpeningDetails,
          canContinue: _canContinue,
          onContinue: _continueToDetails,
          onManualEntry: _enterManually,
        ),
      ),
    );
  }

  Widget _buildRecommendations(CropRecommendationProvider provider) {
    final farm = widget.farm;
    final l10n = context.l10n;

    final crops = provider.recommendedCrops.take(3).toList(growable: false);

    return Column(
      key: const Key('crop_recommendations'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.isInitialLoading)
          const _RecommendationSkeleton()
        else if (provider.hasError && !provider.hasLoaded)
          _RecommendationError(
            message: provider.errorMessage ?? l10n.t('recErrorFallback'),
            onRetry: provider.retry,
            onChooseManually: _enterManually,
          )
        else if (provider.hasLoaded && crops.isEmpty)
          _RecommendationEmpty(
            farmName: farm.farmName,
            onChooseManually: _enterManually,
          )
        else if (crops.isNotEmpty) ...[
          for (var index = 0; index < crops.length; index++)
            Padding(
              padding: EdgeInsets.only(
                bottom: index == crops.length - 1 ? 0 : 12,
              ),
              child: ListEntrance(
                index: index,
                child: PressScale(
                  child: _RecommendationCard(
                    crop: crops[index],
                    index: index,
                    localName: _localNameFor(crops[index].cropName),
                    // The first recommendation is the highest-ranked one from the
                    // AI response; the badge reflects that ranking, never the
                    // user's selection.
                    showTopPick: index == 0,
                    isSelected:
                        _selectedRecommendation?.cropName.trim() ==
                        crops[index].cropName.trim(),
                    onSelect: () {
                      final selected = _selectedRecommendation;

                      if (selected?.cropName.trim() ==
                          crops[index].cropName.trim()) {
                        setState(() {
                          _selectedRecommendation = null;
                        });
                      } else {
                        setState(() {
                          _selectedRecommendation = crops[index];
                        });
                      }
                    },
                  ),
                ),
              ),
            ),
          if (provider.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: context.colors.textSecondary,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.t('recRefreshFailed'),
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('crop_recommendation_retry_button'),
                    onPressed: provider.retry,
                    child: Text(l10n.t('retry')),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  String? _localNameFor(String cropName) {
    final normalized = cropName.toLowerCase().trim();

    for (final entry in _localNames.entries) {
      if (normalized.contains(entry.key)) {
        final localName = entry.value;

        if (localName.toLowerCase() != normalized) {
          return localName;
        }
      }
    }

    return null;
  }
}

/// Farm context banner: farm name and a calendar + planned sowing date on the
/// left, decorative seedling on the right. The illustration is clipped inside
/// the banner so it can never overlap content below.
class _FarmBanner extends StatelessWidget {
  const _FarmBanner({required this.farmName, required this.sowingDate});

  final String farmName;
  final DateTime sowingDate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_recommendation_farm_banner'),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        color: colors.primaryAction,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        farmName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      color: colors.textSecondary,
                      size: 13.5,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.l10n.t('plannedSowingDate', {
                          'date': formatDate(sowingDate),
                        }),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 64,
              height: 64,
              color: colors.surface.withValues(alpha: 0.6),
              alignment: Alignment.center,
              child: const SeedlingIllustration(width: 54, height: 52),
            ),
          ),
        ],
      ),
    );
  }
}

/// Section header between the banner and the cards: title + subtitle on the
/// left, the compact outline Re-recommend button on the right. The button
/// opens the dedicated AI loading screen instead of refreshing inline, so the
/// previous recommendations stay visible until fresh ones arrive.
class _RecommendationToolbar extends StatelessWidget {
  const _RecommendationToolbar({
    required this.isRefreshing,
    required this.onRefresh,
  });

  final bool isRefreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.t('recToolbarTitle'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                l10n.t('recToolbarSubtitle'),
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 148,
          height: 40,
          child: OutlinedButton.icon(
            key: const Key('crop_recommendation_refresh_button'),
            onPressed: isRefreshing ? null : onRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(l10n.t('recRefresh')),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.primaryAction,
              side: BorderSide(color: colors.primaryAction, width: 1.3),
              disabledForegroundColor: colors.primaryAction.withValues(
                alpha: 0.4,
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AiInfoCard extends StatelessWidget {
  const _AiInfoCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_recommendation_ai_info_card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: colors.primaryAction,
                size: 15,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  context.l10n.t('recInfoTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            context.l10n.t('recInfoBody'),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendationSkeleton extends StatelessWidget {
  const _RecommendationSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      key: const Key('crop_recommendation_loading'),
      children: [
        for (var index = 0; index < 3; index++)
          Padding(
            padding: EdgeInsets.only(bottom: index == 2 ? 0 : 12),
            child: Container(
              height: 108,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: colors.fillSubtle,
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            height: 14,
                            width: 120,
                            decoration: BoxDecoration(
                              color: colors.fillSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 10,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: colors.fillSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            height: 10,
                            width: 140,
                            decoration: BoxDecoration(
                              color: colors.fillSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RecommendationEmpty extends StatelessWidget {
  const _RecommendationEmpty({
    required this.farmName,
    required this.onChooseManually,
  });

  final String farmName;
  final VoidCallback onChooseManually;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      key: const Key('crop_recommendation_empty'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: colors.textSecondary,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.t('recEmpty', {'farm': farmName}),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextButton(
            key: const Key('crop_recommendation_empty_manual_button'),
            onPressed: onChooseManually,
            child: Text(l10n.t('recEnterManually')),
          ),
        ],
      ),
    );
  }
}

class _RecommendationError extends StatelessWidget {
  const _RecommendationError({
    required this.message,
    required this.onRetry,
    required this.onChooseManually,
  });

  final String message;
  final Future<void> Function() onRetry;
  final VoidCallback onChooseManually;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      key: const Key('crop_recommendation_error'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.warning.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.wb_cloudy_outlined, color: colors.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.t('recErrorTitle'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('crop_recommendation_retry_button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(l10n.t('tryAgain')),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              key: const Key('crop_recommendation_error_manual_button'),
              onPressed: onChooseManually,
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: Text(l10n.t('recEnterManually')),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({
    required this.crop,
    required this.index,
    required this.localName,
    required this.showTopPick,
    required this.isSelected,
    required this.onSelect,
  });

  final RecommendedCropModel crop;
  final int index;
  final String? localName;
  final bool showTopPick;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reason = crop.reason.trim();
    final season = crop.season?.trim();
    final localName = this.localName;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          key: Key('crop_recommendation_card_$index'),
          duration: FarmMotion.duration(context),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected
                ? colors.primaryAction.withValues(alpha: 0.08)
                : colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected ? colors.primaryAction : colors.separator,
              width: isSelected ? 1.5 : 1,
            ),
            boxShadow: isSelected || colors.isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CropThumbnail(cropName: crop.cropName, size: 84),
                  if (showTopPick)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: _TopPickBadge(
                        key: Key('crop_recommendation_top_pick_$index'),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            crop.cropName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedSwitcher(
                          duration: FarmMotion.duration(context),
                          switchInCurve: FarmMotion.enter,
                          switchOutCurve: FarmMotion.exit.flipped,
                          child: Icon(
                            isSelected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            key: ValueKey<bool>(isSelected),
                            color: isSelected
                                ? colors.primaryAction
                                : colors.textTertiary,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                    if (localName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        localName,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _MatchChip(confidence: crop.confidence),
                        _LabelChip(
                          text: crop.suitabilityLabel,
                          background: colors.fillSubtle,
                          foreground: colors.textSecondary,
                        ),
                        if (season != null && season.isNotEmpty)
                          _LabelChip(
                            text: season,
                            background: colors.fillSubtle,
                            foreground: colors.textSecondary,
                          ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    _ExpandableReason(text: reason),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Recommendation reason with a compact "Read more" toggle: shows up to 3
/// lines by default, expands fully on demand so important advice is never
/// permanently truncated.
class _ExpandableReason extends StatefulWidget {
  const _ExpandableReason({required this.text});

  final String text;

  @override
  State<_ExpandableReason> createState() => _ExpandableReasonState();
}

class _ExpandableReasonState extends State<_ExpandableReason> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _expanded ? null : 3,
          overflow: _expanded ? null : TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12.5,
            height: 1.4,
          ),
        ),
        // The toggle only appears for text long enough to wrap past 3 lines
        // (roughly 180 characters at card width); short reasons stay clean.
        if (widget.text.length > 180)
          GestureDetector(
            onTap: () {
              setState(() {
                _expanded = !_expanded;
              });
            },
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _expanded
                    ? context.l10n.t('recShowLess')
                    : context.l10n.t('recReadMore'),
                style: TextStyle(
                  color: colors.primaryAction,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TopPickBadge extends StatelessWidget {
  const _TopPickBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return IOSBadge(
      label: context.l10n.t('recTopPick'),
      color: context.colors.orange,
      icon: Icons.star_rounded,
    );
  }
}

class _MatchChip extends StatelessWidget {
  const _MatchChip({required this.confidence});

  final int confidence;

  @override
  Widget build(BuildContext context) {
    return IOSBadge(
      label: context.l10n.t('recMatch', {'confidence': confidence}),
      color: context.colors.primaryAction,
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Realistic crop photograph, resolved by normalized crop name.
///
/// Preferred asset is a bundled `.webp` photo (e.g. `chickpea.webp`); if it
/// is not bundled yet, the old `.png` photos are used, and as a last resort
/// a neutral grass icon in a tinted box is shown. All assets are bundled -
/// nothing is fetched from the network during rendering.
class CropThumbnail extends StatelessWidget {
  const CropThumbnail({super.key, required this.cropName, required this.size});

  final String cropName;
  final double size;

  /// Canonical asset key for a crop name, including alternative names.
  /// Matching tries the longest alias first so "blackgram" never resolves to
  /// the shorter "gram" key.
  static const Map<String, String> _aliasKeys = {
    'sugarcane': 'sugarcane',
    'sugar cane': 'sugarcane',
    'bengal gram': 'chickpea',
    'chickpea': 'chickpea',
    'sunflower': 'sunflower',
    'surajmukhi': 'sunflower',
    'blackgram': 'blackgram',
    'black gram': 'blackgram',
    'coriander': 'coriander',
    'cilantro': 'coriander',
    'groundnut': 'groundnut',
    'peanut': 'groundnut',
    'chana': 'chickpea',
    'dhania': 'coriander',
    'urad': 'blackgram',
    'paddy': 'rice',
    'maize': 'maize',
    'tomato': 'tomato',
    'cotton': 'cotton',
    'banana': 'banana',
    'chilli': 'chili',
    'chili': 'chili',
    'wheat': 'wheat',
    'corn': 'maize',
    'rice': 'rice',
    'gram': 'chickpea',
  };

  String get _assetKey {
    final normalized = cropName.toLowerCase().trim();
    final keys = _aliasKeys.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final key in keys) {
      if (normalized.contains(key)) {
        return _aliasKeys[key]!;
      }
    }

    return 'generic';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final assetKey = _assetKey;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.asset(
        'assets/crops/$assetKey.webp',
        key: const Key('crop_thumbnail_image'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          // -- webp photo not bundled yet; fall back to the legacy png.
          return Image.asset(
            'assets/crops/$assetKey.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              return Container(
                width: size,
                height: size,
                color: colors.fillSubtle,
                child: Icon(
                  Icons.grass_rounded,
                  color: colors.primaryAction,
                  size: 34,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.selectedCropName,
    required this.isLoading,
    required this.canContinue,
    required this.onContinue,
    required this.onManualEntry,
  });

  final String? selectedCropName;
  final bool isLoading;
  final bool canContinue;
  final Future<void> Function() onContinue;
  final Future<void> Function() onManualEntry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            // IMPORTANT: mainAxisSize.min keeps the bar to its content
            // height. The Scaffold gives bottomNavigationBar unbounded
            // height constraints (up to the full screen); with stretch the
            // buttons would be forced to the full screen height (RenderFlex
            // gives stretch children tight cross-axis constraints matching
            // the incoming max extent), hiding the app bar and body.
            mainAxisSize: MainAxisSize.min,
            children: [
              _ManualEntryButton(onPressed: isLoading ? null : onManualEntry),
              const SizedBox(height: 10),
              _ContinueButton(
                cropName: selectedCropName,
                onPressed: canContinue ? onContinue : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Outlined manual-entry button. Minimum height 60 and no fixed maximum, so
/// the label wraps instead of clipping under large text scales.
class _ManualEntryButton extends StatelessWidget {
  const _ManualEntryButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return OutlinedButton.icon(
      key: const Key('crop_recommendation_manual_button'),
      onPressed: onPressed,
      icon: const Icon(Icons.edit_outlined, size: 18),
      label: Text(
        context.l10n.t('recManualEntry'),
        textAlign: TextAlign.center,
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.primaryAction,
        side: BorderSide(color: colors.primaryAction, width: 1.4),
        minimumSize: const Size.fromHeight(52),
        // Bounded height: grows with accessibility text but never stretches
        // to fill the screen (the bottom bar must stay compact).
        maximumSize: const Size.fromHeight(150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
      ),
    );
  }
}

/// Primary continue button with two separate lines ("Continue with" + the
/// selected crop name) and a right arrow. Never ellipsizes the name.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.cropName, required this.onPressed});

  final String? cropName;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final selected = cropName;

    return ElevatedButton(
      key: const Key('crop_recommendation_continue_button'),
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.primaryAction,
        foregroundColor: colors.onAccent,
        disabledBackgroundColor: colors.primaryAction.withValues(alpha: 0.45),
        disabledForegroundColor: colors.onAccent.withValues(alpha: 0.85),
        elevation: 0,
        minimumSize: const Size.fromHeight(52),
        // Bounded height: grows with accessibility text but never stretches
        // to fill the screen (the bottom bar must stay compact).
        maximumSize: const Size.fromHeight(150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: selected == null
          ? Text(
              l10n.t('recSelectCrop'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('recContinueWith'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                          color: colors.onAccent.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        selected,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: colors.onAccent,
                  size: 20,
                ),
              ],
            ),
    );
  }
}
