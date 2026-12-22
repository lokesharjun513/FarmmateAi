import 'package:flutter/material.dart';

/// Semantic icon roles used across the Home Dashboard.
///
/// Widgets never reference Material [Icons] directly; they ask for a role.
/// When custom icon assets replace the current Material set, only the
/// [DashboardGlyph._icons] mapping changes — layouts, call sites, and tests
/// stay untouched.
enum DashboardIconRole {
  // Brand / header
  brandLogo,
  notification,
  profile,
  daySun,
  nightMoon,

  // Quick actions
  quickAddCrop,
  quickAddFarm,
  quickTasks,
  quickAskAi,

  // Weather carousel
  weatherLocationDevice,
  weatherLocationFarm,
  weatherChevronRight,
  weatherRefresh,
  weatherClear,
  weatherCloudy,
  weatherRain,
  weatherStorm,
  weatherFog,
  weatherSnow,
  weatherUnavailable,
  metricHumidity,
  metricRainChance,
  metricWind,
  metricSunrise,
  metricSunset,

  // Farms
  farm,
  farmLandArea,
  farmCrops,
  farmTasks,
  farmOverflow,
  farmView,
  farmEdit,
  farmDelete,
  locationPin,

  // Crop overview
  cropPlaceholder,
  cropAdvice,
  add,

  // Tasks
  taskIrrigation,
  taskFertilizer,
  taskPest,
  taskHarvest,
  taskDefault,
  taskDone,
  tasksEmpty,

  // AI banner
  ai,
  arrowForward,

  // Bottom navigation (outlined + filled states)
  navHomeOutlined,
  navHomeFilled,
  navFarmsOutlined,
  navFarmsFilled,
  navAskAiOutlined,
  navAskAiFilled,
  navCropsOutlined,
  navCropsFilled,
  navTasksOutlined,
  navTasksFilled,
  navProfileOutlined,
  navProfileFilled,
}

/// Renders a dashboard icon from its semantic role.
///
/// This is the single swap point for custom icon assets: replace the
/// [Icon] path below with an `Image.asset` lookup keyed by role — nothing
/// else in the dashboard changes.
class DashboardGlyph extends StatelessWidget {
  const DashboardGlyph(this.role, {super.key, this.size = 24, this.color});

  final DashboardIconRole role;
  final double size;
  final Color? color;

  static const Map<DashboardIconRole, IconData> _icons = {
    DashboardIconRole.brandLogo: Icons.grass_rounded,
    DashboardIconRole.notification: Icons.notifications_none_rounded,
    DashboardIconRole.profile: Icons.person_rounded,
    DashboardIconRole.daySun: Icons.wb_sunny_rounded,
    DashboardIconRole.nightMoon: Icons.nightlight_round,

    DashboardIconRole.quickAddCrop: Icons.spa_rounded,
    DashboardIconRole.quickAddFarm: Icons.agriculture_rounded,
    DashboardIconRole.quickTasks: Icons.calendar_month_rounded,
    DashboardIconRole.quickAskAi: Icons.smart_toy_rounded,

    DashboardIconRole.weatherLocationDevice: Icons.near_me_rounded,
    DashboardIconRole.weatherLocationFarm: Icons.location_on_rounded,
    DashboardIconRole.weatherChevronRight: Icons.chevron_right_rounded,
    DashboardIconRole.weatherRefresh: Icons.refresh_rounded,
    DashboardIconRole.weatherClear: Icons.wb_sunny_rounded,
    DashboardIconRole.weatherCloudy: Icons.wb_cloudy_rounded,
    DashboardIconRole.weatherRain: Icons.water_drop_rounded,
    DashboardIconRole.weatherStorm: Icons.thunderstorm_rounded,
    DashboardIconRole.weatherFog: Icons.foggy,
    DashboardIconRole.weatherSnow: Icons.ac_unit_rounded,
    DashboardIconRole.weatherUnavailable: Icons.cloud_off_rounded,
    DashboardIconRole.metricHumidity: Icons.water_drop_rounded,
    DashboardIconRole.metricRainChance: Icons.umbrella_rounded,
    DashboardIconRole.metricWind: Icons.air_rounded,
    DashboardIconRole.metricSunrise: Icons.wb_sunny_rounded,
    DashboardIconRole.metricSunset: Icons.nightlight_round,

    DashboardIconRole.farm: Icons.agriculture_rounded,
    DashboardIconRole.farmLandArea: Icons.straighten_rounded,
    DashboardIconRole.farmCrops: Icons.grass_rounded,
    DashboardIconRole.farmTasks: Icons.task_alt_rounded,
    DashboardIconRole.farmOverflow: Icons.more_vert_rounded,
    DashboardIconRole.farmView: Icons.visibility_outlined,
    DashboardIconRole.farmEdit: Icons.edit_outlined,
    DashboardIconRole.farmDelete: Icons.delete_outline_rounded,
    DashboardIconRole.locationPin: Icons.location_on_outlined,

    DashboardIconRole.cropPlaceholder: Icons.grass_rounded,
    DashboardIconRole.cropAdvice: Icons.auto_awesome_rounded,
    DashboardIconRole.add: Icons.add_rounded,

    DashboardIconRole.taskIrrigation: Icons.water_drop_rounded,
    DashboardIconRole.taskFertilizer: Icons.eco_rounded,
    DashboardIconRole.taskPest: Icons.bug_report_rounded,
    DashboardIconRole.taskHarvest: Icons.shopping_basket_rounded,
    DashboardIconRole.taskDefault: Icons.schedule_rounded,
    DashboardIconRole.taskDone: Icons.check_rounded,
    DashboardIconRole.tasksEmpty: Icons.event_available_rounded,

    DashboardIconRole.ai: Icons.auto_awesome_rounded,
    DashboardIconRole.arrowForward: Icons.arrow_forward_rounded,

    DashboardIconRole.navHomeOutlined: Icons.home_outlined,
    DashboardIconRole.navHomeFilled: Icons.home_rounded,
    DashboardIconRole.navFarmsOutlined: Icons.agriculture_outlined,
    DashboardIconRole.navFarmsFilled: Icons.agriculture_rounded,
    DashboardIconRole.navAskAiOutlined: Icons.auto_awesome_outlined,
    DashboardIconRole.navAskAiFilled: Icons.auto_awesome_rounded,
    DashboardIconRole.navCropsOutlined: Icons.grass_outlined,
    DashboardIconRole.navCropsFilled: Icons.grass_rounded,
    DashboardIconRole.navTasksOutlined: Icons.fact_check_outlined,
    DashboardIconRole.navTasksFilled: Icons.fact_check_rounded,
    DashboardIconRole.navProfileOutlined: Icons.person_outline_rounded,
    DashboardIconRole.navProfileFilled: Icons.person_rounded,
  };

  /// Material glyph for [role]. Swap point for future custom assets.
  static IconData iconFor(DashboardIconRole role) => _icons[role]!;

  @override
  Widget build(BuildContext context) {
    return Icon(_icons[role], size: size, color: color);
  }
}
