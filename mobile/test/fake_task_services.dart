import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_offline_store.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';

// ============================================================
// FIXTURES
// ============================================================

ActivityProgressModel progressFixture({
  int total = 4,
  int completed = 2,
  int skipped = 0,
  int pending = 2,
  int overdue = 1,
  int today = 1,
  int? percentage = 50,
  String label = '50%',
}) {
  return ActivityProgressModel(
    total: total,
    completed: completed,
    skipped: skipped,
    pending: pending,
    overdue: overdue,
    today: today,
    resolved: completed + skipped,
    percentage: percentage,
    label: label,
  );
}

CropTaskSummaryModel cropFixture({
  String id = 'crop-1',
  String name = 'Rice',
  ActivityProgressModel? progress,
}) {
  return CropTaskSummaryModel(
    cropSeasonId: id,
    cropName: name,
    status: 'ACTIVE',
    isActive: true,
    stageName: 'Vegetative',
    progress: progress ?? progressFixture(),
  );
}

FarmTaskSummaryModel farmFixture({
  String id = 'farm-1',
  String name = 'North Field',
  ActivityProgressModel? progress,
  List<CropTaskSummaryModel>? crops,
}) {
  return FarmTaskSummaryModel(
    farmId: id,
    farmName: name,
    locationLabel: 'Nellore, Andhra Pradesh',
    landArea: 2.5,
    landUnit: 'Acres',
    isPrimary: true,
    timezone: 'Asia/Kolkata',
    farmToday: DateTime(2026, 12, 19),
    crops: crops ?? [cropFixture()],
    progress: progress ?? progressFixture(),
  );
}

FarmActivityItemModel activityFixture({
  String id = 'activity-1',
  String title = 'Irrigate field',
  TaskActivityStatus status = TaskActivityStatus.pending,
  DateTime? scheduledDate,
  DateTime? completedDate,
  TaskSkipReason? skipReason,
  String? skipReasonNote,
  bool overdue = false,
  int revision = 3,
  TaskPriority priority = TaskPriority.medium,
  int? reminderHour,
  int? reminderMinute,
  String? stageId,
}) {
  return FarmActivityItemModel(
    id: id,
    cropSeasonId: 'crop-1',
    cropName: 'Rice',
    stageId: stageId,
    stageName: 'Vegetative',
    activityType: 'IRRIGATION',
    title: title,
    status: status,
    scheduledDate: scheduledDate ?? DateTime(2026, 12, 19),
    completedDate: completedDate,
    skipReason: skipReason,
    skipReasonNote: skipReasonNote,
    isToday: true,
    isOverdue: overdue,
    overdueDays: overdue ? 2 : 0,
    priority: priority,
    cropScheduleRevision: revision,
    reminderHour: reminderHour,
    reminderMinute: reminderMinute,
  );
}

ScheduleTimelineModel timelineFixture({
  List<FarmActivityItemModel>? activities,
}) {
  return ScheduleTimelineModel(
    farmId: 'farm-1',
    farmToday: DateTime(2026, 12, 19),
    activities: activities ?? [activityFixture()],
  );
}

CropScheduleModel cropScheduleFixture({
  int revision = 3,
  List<FarmActivityItemModel>? activities,
}) {
  return CropScheduleModel(
    cropSeasonId: 'crop-1',
    cropName: 'Rice',
    status: 'ACTIVE',
    sowingDate: DateTime(2026, 11, 1),
    scheduleRevision: revision,
    farmToday: DateTime(2026, 12, 19),
    activities: activities ?? [activityFixture()],
    progress: progressFixture(),
  );
}

// ============================================================
// FAKE REPOSITORY
// ============================================================

class FakeTaskRepository extends TaskRepository {
  FakeTaskRepository();

  int overviewCalls = 0;
  int timelineCalls = 0;
  int completeCalls = 0;
  int skipCalls = 0;
  int rescheduleCalls = 0;

  Object? nextError;

  TasksOverviewModel overview = TasksOverviewModel(
    farms: [farmFixture()],
    totals: progressFixture(),
  );

  ScheduleTimelineModel timeline = timelineFixture();

  CropScheduleModel schedule = cropScheduleFixture();

  @override
  Future<TasksOverviewModel> getOverview() async {
    overviewCalls++;
    if (nextError != null) throw nextError!;
    return overview;
  }

  @override
  Future<FarmTaskSummaryModel> getFarmSummary(String farmId) async {
    if (nextError != null) throw nextError!;
    return farmFixture(id: farmId);
  }

  @override
  Future<ScheduleTimelineModel> getFarmTimeline(String farmId) async {
    timelineCalls++;
    if (nextError != null) throw nextError!;
    return timeline;
  }

  FarmActivityItemModel? activityById;
  Object? activityError;

  @override
  Future<FarmActivityItemModel> getActivity(String activityId) async {
    if (activityError != null) throw activityError!;
    return activityById ?? activityFixture(id: activityId);
  }

  @override
  Future<CropScheduleModel> getCropSchedule(String cropId) async {
    if (nextError != null) throw nextError!;
    return schedule;
  }

  @override
  Future<ScheduleMutationResultModel> completeActivity({
    required String activityId,
    DateTime? completedDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    if (nextError != null) throw nextError!;
    completeCalls++;
    return const ScheduleMutationResultModel(
      cropSeasonId: 'crop-1',
      scheduleRevision: 4,
    );
  }

  @override
  Future<ScheduleMutationResultModel> skipActivity({
    required String activityId,
    required TaskSkipReason reason,
    String? reasonNote,
    int? expectedRevision,
    String? operationId,
  }) async {
    if (nextError != null) throw nextError!;
    skipCalls++;
    return const ScheduleMutationResultModel(
      cropSeasonId: 'crop-1',
      scheduleRevision: 4,
    );
  }

  @override
  Future<ScheduleMutationResultModel> rescheduleActivity({
    required String activityId,
    required DateTime scheduledDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    if (nextError != null) throw nextError!;
    rescheduleCalls++;
    return const ScheduleMutationResultModel(
      cropSeasonId: 'crop-1',
      scheduleRevision: 4,
    );
  }
}

// ============================================================
// FAKE OFFLINE STORE
// ============================================================

class FakeTaskOfflineStore extends TaskOfflineStore {
  TasksOverviewModel? overview;
  final Map<String, ScheduleTimelineModel> timelines = {};
  final Map<String, CropScheduleModel> schedules = {};
  final Map<String, List<PendingTaskOperation>> queues = {};

  @override
  Future<void> saveQueue(
    String accountId,
    List<PendingTaskOperation> operations,
  ) async {
    queues[accountId] = List.of(operations);
  }

  @override
  Future<List<PendingTaskOperation>> loadQueue(String accountId) async {
    return List.of(queues[accountId] ?? const []);
  }

  @override
  Future<void> saveOverview(String accountId, TasksOverviewModel value) async {
    overview = value;
  }

  @override
  Future<TasksOverviewModel?> loadOverview(String accountId) async {
    return overview;
  }

  @override
  Future<void> saveTimeline(
    String accountId,
    ScheduleTimelineModel value,
  ) async {
    timelines[value.farmId] = value;
  }

  @override
  Future<ScheduleTimelineModel?> loadTimeline(
    String accountId,
    String farmId,
  ) async {
    return timelines[farmId];
  }

  @override
  Future<void> saveCropSchedule(
    String accountId,
    CropScheduleModel value,
  ) async {
    schedules[value.cropSeasonId] = value;
  }

  @override
  Future<CropScheduleModel?> loadCropSchedule(
    String accountId,
    String cropId,
  ) async {
    return schedules[cropId];
  }

  @override
  Future<void> clearAccount(String accountId) async {
    queues.remove(accountId);
  }
}
