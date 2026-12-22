import 'crop_plan_models.dart';
import 'crop_season_model.dart';

/// Activity completion, deliberately independent of biological crop growth.
class CropJourneySummary {
  CropJourneySummary(Iterable<CropActivityModel> activities)
    : total = activities.length,
      completed = activities
          .where((item) => item.status == CropActivityStatus.completed)
          .length,
      skipped = activities
          .where((item) => item.status == CropActivityStatus.skipped)
          .length;

  final int total;
  final int completed;
  final int skipped;
  int get remaining => total - completed - skipped;
  double get fraction => total == 0 ? 0 : completed / total;
  double get percentage => fraction * 100;

  static CropStageModel? currentStage(
    CropSeasonModel crop,
    Iterable<CropStageModel> stages,
  ) {
    if (!crop.isActiveSeason) return null;
    return stages
        .where((stage) => stage.status == CropStageStatus.active)
        .firstOrNull;
  }
}
