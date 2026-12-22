// Models for the farm-first Tasks workspace and dynamic schedule.
//
// Wire values mirror the FastAPI `/schedule` contracts. Dates from the
// backend are farm-local calendar dates without a time component; they
// are parsed as local date-only values and never shifted by UTC.

DateTime? parseFarmDate(dynamic value) {
  if (value == null) return null;

  final text = value.toString().trim();

  if (text.isEmpty) return null;

  final parsed = DateTime.tryParse(text);

  if (parsed == null) return null;

  return DateTime(parsed.year, parsed.month, parsed.day);
}

String formatFarmDate(DateTime? date) {
  if (date == null) return '';

  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String formatIsoDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

String humanizeWireValue(String? value) {
  final text = (value ?? '').trim();

  if (text.isEmpty) return '';

  return text
      .replaceAll('_', ' ')
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
}

// ============================================================
// ENUMS
// ============================================================

enum TaskActivityStatus {
  pending('PENDING', 'Upcoming'),
  inProgress('IN_PROGRESS', 'In progress'),
  completed('COMPLETED', 'Completed'),
  skipped('SKIPPED', 'Skipped');

  const TaskActivityStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  bool get isOpen => this == pending || this == inProgress;
  bool get isResolved => this == completed || this == skipped;

  static TaskActivityStatus fromWire(dynamic value) {
    final wire = value?.toString().trim().toUpperCase() ?? '';

    for (final status in values) {
      if (status.wireValue == wire) return status;
    }

    return TaskActivityStatus.pending;
  }
}

enum TaskSkipReason {
  rainOrWeather('RAIN_OR_WEATHER', 'Rain or weather conditions'),
  notRequired('NOT_REQUIRED', 'Activity not required'),
  resourcesUnavailable('RESOURCES_UNAVAILABLE', 'Resources unavailable'),
  labourUnavailable('LABOUR_UNAVAILABLE', 'Labour unavailable'),
  missedWindow('MISSED_WINDOW', 'Missed suitable time'),
  other('OTHER', 'Other reason');

  const TaskSkipReason(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static TaskSkipReason? fromWire(dynamic value) {
    final wire = value?.toString().trim().toUpperCase() ?? '';

    if (wire.isEmpty) return null;

    for (final reason in values) {
      if (reason.wireValue == wire) return reason;
    }

    return null;
  }
}

enum TaskPriority {
  low('LOW', 'Optional', 1),
  medium('MEDIUM', 'Recommended', 2),
  high('HIGH', 'Important', 3),
  critical('CRITICAL', 'Critical', 4);

  const TaskPriority(this.wireValue, this.label, this.weight);

  final String wireValue;
  final String label;
  final int weight;

  bool get isCritical => this == TaskPriority.critical;

  static TaskPriority fromWire(dynamic value) {
    final wire = value?.toString().trim().toUpperCase() ?? '';

    for (final priority in values) {
      if (priority.wireValue == wire) return priority;
    }

    return TaskPriority.medium;
  }
}

// ============================================================
// PROGRESS
// ============================================================

class ActivityProgressModel {
  const ActivityProgressModel({
    this.total = 0,
    this.completed = 0,
    this.skipped = 0,
    this.pending = 0,
    this.overdue = 0,
    this.today = 0,
    this.resolved = 0,
    this.percentage,
    this.label = 'No activities planned',
  });

  final int total;
  final int completed;
  final int skipped;
  final int pending;
  final int overdue;
  final int today;
  final int resolved;

  /// Null when no activities are planned - never a misleading 0/100.
  final int? percentage;
  final String label;

  bool get hasActivities => total > 0;

  Map<String, dynamic> toJson() => {
    'total': total,
    'completed': completed,
    'skipped': skipped,
    'pending': pending,
    'overdue': overdue,
    'today': today,
    'resolved': resolved,
    'percentage': percentage,
    'label': label,
  };

  factory ActivityProgressModel.fromJson(Map<String, dynamic> json) {
    final raw = json['percentage'];

    return ActivityProgressModel(
      total: (json['total'] as num?)?.toInt() ?? 0,
      completed: (json['completed'] as num?)?.toInt() ?? 0,
      skipped: (json['skipped'] as num?)?.toInt() ?? 0,
      pending: (json['pending'] as num?)?.toInt() ?? 0,
      overdue: (json['overdue'] as num?)?.toInt() ?? 0,
      today: (json['today'] as num?)?.toInt() ?? 0,
      resolved: (json['resolved'] as num?)?.toInt() ?? 0,
      percentage: raw is num ? raw.toInt() : null,
      label: json['label']?.toString() ?? 'No activities planned',
    );
  }
}

// ============================================================
// TASKS OVERVIEW
// ============================================================

class CropTaskSummaryModel {
  const CropTaskSummaryModel({
    required this.cropSeasonId,
    required this.cropName,
    this.cropVariety,
    required this.status,
    required this.isActive,
    this.stageId,
    this.stageName,
    required this.progress,
  });

  final String cropSeasonId;
  final String cropName;
  final String? cropVariety;
  final String status;
  final bool isActive;
  final String? stageId;
  final String? stageName;
  final ActivityProgressModel progress;

  Map<String, dynamic> toJson() => {
    'crop_season_id': cropSeasonId,
    'crop_name': cropName,
    'crop_variety': cropVariety,
    'status': status,
    'is_active': isActive,
    'stage_id': stageId,
    'stage_name': stageName,
    'progress': progress.toJson(),
  };

  factory CropTaskSummaryModel.fromJson(Map<String, dynamic> json) {
    return CropTaskSummaryModel(
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      cropName: json['crop_name']?.toString() ?? '',
      cropVariety: json['crop_variety']?.toString(),
      status: json['status']?.toString() ?? '',
      isActive: json['is_active'] == true,
      stageId: json['stage_id']?.toString(),
      stageName: json['stage_name']?.toString(),
      progress: ActivityProgressModel.fromJson(
        (json['progress'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

class FarmTaskSummaryModel {
  const FarmTaskSummaryModel({
    required this.farmId,
    required this.farmName,
    this.locationLabel,
    this.landArea,
    this.landUnit,
    this.isPrimary = false,
    this.timezone,
    this.farmToday,
    this.timezoneResolved = true,
    this.crops = const [],
    required this.progress,
  });

  final String farmId;
  final String farmName;
  final String? locationLabel;
  final double? landArea;
  final String? landUnit;
  final bool isPrimary;
  final String? timezone;
  final DateTime? farmToday;
  final bool timezoneResolved;
  final List<CropTaskSummaryModel> crops;
  final ActivityProgressModel progress;

  int get activeCropCount => crops.length;

  Map<String, dynamic> toJson() => {
    'farm_id': farmId,
    'farm_name': farmName,
    'location_label': locationLabel,
    'land_area': landArea,
    'land_unit': landUnit,
    'is_primary': isPrimary,
    'timezone': timezone,
    'farm_today': farmToday == null ? null : formatIsoDate(farmToday!),
    'timezone_resolved': timezoneResolved,
    'crops': crops.map((item) => item.toJson()).toList(),
    'progress': progress.toJson(),
  };

  String get cropLabel {
    if (crops.isEmpty) return 'No active crops';
    if (crops.length == 1) return crops.first.cropName;
    return '${crops.length} active crops';
  }

  factory FarmTaskSummaryModel.fromJson(Map<String, dynamic> json) {
    return FarmTaskSummaryModel(
      farmId: json['farm_id']?.toString() ?? '',
      farmName: json['farm_name']?.toString() ?? '',
      locationLabel: json['location_label']?.toString(),
      landArea: (json['land_area'] as num?)?.toDouble(),
      landUnit: json['land_unit']?.toString(),
      isPrimary: json['is_primary'] == true,
      timezone: json['timezone']?.toString(),
      farmToday: parseFarmDate(json['farm_today']),
      timezoneResolved: json['timezone_resolved'] != false,
      crops: ((json['crops'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                CropTaskSummaryModel.fromJson(item.cast<String, dynamic>()),
          )
          .toList(),
      progress: ActivityProgressModel.fromJson(
        (json['progress'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

class TasksOverviewModel {
  const TasksOverviewModel({this.farms = const [], required this.totals});

  final List<FarmTaskSummaryModel> farms;
  final ActivityProgressModel totals;

  Map<String, dynamic> toJson() => {
    'farms': farms.map((item) => item.toJson()).toList(),
    'totals': totals.toJson(),
  };

  factory TasksOverviewModel.fromJson(Map<String, dynamic> json) {
    return TasksOverviewModel(
      farms: ((json['farms'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                FarmTaskSummaryModel.fromJson(item.cast<String, dynamic>()),
          )
          .toList(),
      totals: ActivityProgressModel.fromJson(
        (json['totals'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

// ============================================================
// FARM ACTIVITY
// ============================================================

class FarmActivityItemModel {
  const FarmActivityItemModel({
    required this.id,
    required this.cropSeasonId,
    required this.cropName,
    this.cropVariety,
    this.stageId,
    this.stageName,
    required this.activityType,
    required this.title,
    this.description,
    this.notes,
    required this.priority,
    required this.status,
    required this.scheduledDate,
    this.originalScheduledDate,
    this.completedDate,
    this.actualStartDate,
    this.skipReason,
    this.skipReasonNote,
    this.isToday = false,
    this.isOverdue = false,
    this.isUpcoming = false,
    this.overdueDays = 0,
    this.cropStatus = '',
    this.cropScheduleRevision = 0,
    this.estimatedDurationMinutes,
    this.reminderHour,
    this.reminderMinute,
    this.updatedAt,
  });

  final String id;
  final String cropSeasonId;
  final String cropName;
  final String? cropVariety;
  final String? stageId;
  final String? stageName;
  final String activityType;
  final String title;
  final String? description;
  final String? notes;
  final TaskPriority priority;
  final TaskActivityStatus status;
  final DateTime scheduledDate;
  final DateTime? originalScheduledDate;
  final DateTime? completedDate;
  final DateTime? actualStartDate;
  final TaskSkipReason? skipReason;
  final String? skipReasonNote;
  final bool isToday;
  final bool isOverdue;
  final bool isUpcoming;
  final int overdueDays;
  final String cropStatus;
  final int cropScheduleRevision;
  final int? estimatedDurationMinutes;
  final int? reminderHour;
  final int? reminderMinute;
  final DateTime? updatedAt;

  bool get isOpen => status.isOpen;
  bool get isResolved => status.isResolved;
  bool get isCompleted => status == TaskActivityStatus.completed;
  bool get isSkipped => status == TaskActivityStatus.skipped;

  String get importanceLabel => priority.label;

  Map<String, dynamic> toJson() => {
    'id': id,
    'crop_season_id': cropSeasonId,
    'crop_name': cropName,
    'crop_variety': cropVariety,
    'stage_id': stageId,
    'stage_name': stageName,
    'activity_type': activityType,
    'title': title,
    'description': description,
    'notes': notes,
    'priority': priority.wireValue,
    'status': status.wireValue,
    'scheduled_date': formatIsoDate(scheduledDate),
    'original_scheduled_date': originalScheduledDate == null
        ? null
        : formatIsoDate(originalScheduledDate!),
    'completed_date': completedDate == null
        ? null
        : formatIsoDate(completedDate!),
    'actual_start_date': actualStartDate == null
        ? null
        : formatIsoDate(actualStartDate!),
    'skip_reason': skipReason?.wireValue,
    'skip_reason_note': skipReasonNote,
    'is_today': isToday,
    'is_overdue': isOverdue,
    'is_upcoming': isUpcoming,
    'overdue_days': overdueDays,
    'crop_status': cropStatus,
    'crop_schedule_revision': cropScheduleRevision,
    'estimated_duration_minutes': estimatedDurationMinutes,
    'reminder_hour': reminderHour,
    'reminder_minute': reminderMinute,
    'updated_at': updatedAt?.toIso8601String(),
  };

  FarmActivityItemModel copyWith({
    TaskActivityStatus? status,
    DateTime? scheduledDate,
    DateTime? completedDate,
    TaskSkipReason? skipReason,
    String? skipReasonNote,
    bool clearSkipReason = false,
    bool clearCompletedDate = false,
    int? reminderHour,
    int? reminderMinute,
  }) {
    return FarmActivityItemModel(
      id: id,
      cropSeasonId: cropSeasonId,
      cropName: cropName,
      cropVariety: cropVariety,
      stageId: stageId,
      stageName: stageName,
      activityType: activityType,
      title: title,
      description: description,
      notes: notes,
      priority: priority,
      status: status ?? this.status,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      originalScheduledDate: originalScheduledDate,
      completedDate: clearCompletedDate
          ? null
          : (completedDate ?? this.completedDate),
      actualStartDate: actualStartDate,
      skipReason: clearSkipReason ? null : (skipReason ?? this.skipReason),
      skipReasonNote: clearSkipReason
          ? null
          : (skipReasonNote ?? this.skipReasonNote),
      isToday: isToday,
      isOverdue: isOverdue,
      isUpcoming: isUpcoming,
      overdueDays: overdueDays,
      cropStatus: cropStatus,
      cropScheduleRevision: cropScheduleRevision,
      estimatedDurationMinutes: estimatedDurationMinutes,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
      updatedAt: updatedAt,
    );
  }

  factory FarmActivityItemModel.fromJson(Map<String, dynamic> json) {
    return FarmActivityItemModel(
      id: json['id']?.toString() ?? '',
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      cropName: json['crop_name']?.toString() ?? '',
      cropVariety: json['crop_variety']?.toString(),
      stageId: json['stage_id']?.toString(),
      stageName: json['stage_name']?.toString(),
      activityType: json['activity_type']?.toString() ?? 'OTHER',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString(),
      notes: json['notes']?.toString(),
      priority: TaskPriority.fromWire(json['priority']),
      status: TaskActivityStatus.fromWire(json['status']),
      scheduledDate: parseFarmDate(json['scheduled_date']) ?? DateTime(1970),
      originalScheduledDate: parseFarmDate(json['original_scheduled_date']),
      completedDate: parseFarmDate(json['completed_date']),
      actualStartDate: parseFarmDate(json['actual_start_date']),
      skipReason: TaskSkipReason.fromWire(json['skip_reason']),
      skipReasonNote: json['skip_reason_note']?.toString(),
      isToday: json['is_today'] == true,
      isOverdue: json['is_overdue'] == true,
      isUpcoming: json['is_upcoming'] == true,
      overdueDays: (json['overdue_days'] as num?)?.toInt() ?? 0,
      cropStatus: json['crop_status']?.toString() ?? '',
      cropScheduleRevision:
          (json['crop_schedule_revision'] as num?)?.toInt() ?? 0,
      estimatedDurationMinutes: (json['estimated_duration_minutes'] as num?)
          ?.toInt(),
      reminderHour: (json['reminder_hour'] as num?)?.toInt(),
      reminderMinute: (json['reminder_minute'] as num?)?.toInt(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
    );
  }
}

class ScheduleTimelineModel {
  const ScheduleTimelineModel({
    required this.farmId,
    this.farmToday,
    this.timezoneResolved = true,
    this.activities = const [],
  });

  final String farmId;
  final DateTime? farmToday;
  final bool timezoneResolved;
  final List<FarmActivityItemModel> activities;

  Map<String, dynamic> toJson() => {
    'farm_id': farmId,
    'farm_today': farmToday == null ? null : formatIsoDate(farmToday!),
    'timezone_resolved': timezoneResolved,
    'activities': activities.map((item) => item.toJson()).toList(),
  };

  factory ScheduleTimelineModel.fromJson(Map<String, dynamic> json) {
    return ScheduleTimelineModel(
      farmId: json['farm_id']?.toString() ?? '',
      farmToday: parseFarmDate(json['farm_today']),
      timezoneResolved: json['timezone_resolved'] != false,
      activities: ((json['activities'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                FarmActivityItemModel.fromJson(item.cast<String, dynamic>()),
          )
          .toList(),
    );
  }
}

// ============================================================
// CROP SCHEDULE
// ============================================================

class CropScheduleStageModel {
  const CropScheduleStageModel({
    required this.id,
    required this.name,
    required this.stageOrder,
    required this.status,
    required this.startDay,
    required this.endDay,
    this.plannedStartDate,
    this.plannedEndDate,
    this.startedAt,
    this.completedAt,
  });

  final String id;
  final String name;
  final int stageOrder;
  final String status;
  final int startDay;
  final int endDay;
  final DateTime? plannedStartDate;
  final DateTime? plannedEndDate;
  final DateTime? startedAt;
  final DateTime? completedAt;

  bool get isActive => status == 'ACTIVE';
  bool get isPending => status == 'PENDING';
  bool get isResolved => status == 'COMPLETED' || status == 'SKIPPED';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'stage_order': stageOrder,
    'status': status,
    'start_day': startDay,
    'end_day': endDay,
    'planned_start_date': plannedStartDate == null
        ? null
        : formatIsoDate(plannedStartDate!),
    'planned_end_date': plannedEndDate == null
        ? null
        : formatIsoDate(plannedEndDate!),
    'started_at': startedAt == null ? null : formatIsoDate(startedAt!),
    'completed_at': completedAt == null ? null : formatIsoDate(completedAt!),
  };

  factory CropScheduleStageModel.fromJson(Map<String, dynamic> json) {
    return CropScheduleStageModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      stageOrder: (json['stage_order'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? '',
      startDay: (json['start_day'] as num?)?.toInt() ?? 0,
      endDay: (json['end_day'] as num?)?.toInt() ?? 0,
      plannedStartDate: parseFarmDate(json['planned_start_date']),
      plannedEndDate: parseFarmDate(json['planned_end_date']),
      startedAt: parseFarmDate(json['started_at']),
      completedAt: parseFarmDate(json['completed_at']),
    );
  }
}

class CropScheduleModel {
  const CropScheduleModel({
    required this.cropSeasonId,
    required this.cropName,
    this.cropVariety,
    required this.status,
    required this.sowingDate,
    this.expectedHarvestDate,
    required this.scheduleRevision,
    this.farmToday,
    this.timezoneResolved = true,
    this.stages = const [],
    this.activities = const [],
    required this.progress,
  });

  final String cropSeasonId;
  final String cropName;
  final String? cropVariety;
  final String status;
  final DateTime sowingDate;
  final DateTime? expectedHarvestDate;
  final int scheduleRevision;
  final DateTime? farmToday;
  final bool timezoneResolved;
  final List<CropScheduleStageModel> stages;
  final List<FarmActivityItemModel> activities;
  final ActivityProgressModel progress;

  CropScheduleStageModel? get activeStage {
    for (final stage in stages) {
      if (stage.isActive) return stage;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'crop_season_id': cropSeasonId,
    'crop_name': cropName,
    'crop_variety': cropVariety,
    'status': status,
    'sowing_date': formatIsoDate(sowingDate),
    'expected_harvest_date': expectedHarvestDate == null
        ? null
        : formatIsoDate(expectedHarvestDate!),
    'schedule_revision': scheduleRevision,
    'farm_today': farmToday == null ? null : formatIsoDate(farmToday!),
    'timezone_resolved': timezoneResolved,
    'stages': stages.map((item) => item.toJson()).toList(),
    'activities': activities.map((item) => item.toJson()).toList(),
    'progress': progress.toJson(),
  };

  factory CropScheduleModel.fromJson(Map<String, dynamic> json) {
    return CropScheduleModel(
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      cropName: json['crop_name']?.toString() ?? '',
      cropVariety: json['crop_variety']?.toString(),
      status: json['status']?.toString() ?? '',
      sowingDate: parseFarmDate(json['sowing_date']) ?? DateTime(1970),
      expectedHarvestDate: parseFarmDate(json['expected_harvest_date']),
      scheduleRevision: (json['schedule_revision'] as num?)?.toInt() ?? 0,
      farmToday: parseFarmDate(json['farm_today']),
      timezoneResolved: json['timezone_resolved'] != false,
      stages: ((json['stages'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                CropScheduleStageModel.fromJson(item.cast<String, dynamic>()),
          )
          .toList(),
      activities: ((json['activities'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                FarmActivityItemModel.fromJson(item.cast<String, dynamic>()),
          )
          .toList(),
      progress: ActivityProgressModel.fromJson(
        (json['progress'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

// ============================================================
// SCHEDULE CHANGES / AI PROPOSAL
// ============================================================

class ScheduleChangeInput {
  const ScheduleChangeInput({
    required this.activityId,
    required this.scheduledDate,
  });

  final String activityId;
  final DateTime scheduledDate;

  Map<String, dynamic> toJson() => {
    'activity_id': activityId,
    'scheduled_date': formatIsoDate(scheduledDate),
  };
}

class ScheduleChangePreviewModel {
  const ScheduleChangePreviewModel({
    required this.activityId,
    required this.title,
    this.stageId,
    this.stageName,
    required this.importance,
    required this.status,
    required this.previousDate,
    required this.proposedDate,
    required this.changed,
    required this.applicable,
    this.warnings = const [],
  });

  final String activityId;
  final String title;
  final String? stageId;
  final String? stageName;
  final TaskPriority importance;
  final TaskActivityStatus status;
  final DateTime previousDate;
  final DateTime proposedDate;
  final bool changed;
  final bool applicable;
  final List<String> warnings;

  factory ScheduleChangePreviewModel.fromJson(Map<String, dynamic> json) {
    return ScheduleChangePreviewModel(
      activityId: json['activity_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      stageId: json['stage_id']?.toString(),
      stageName: json['stage_name']?.toString(),
      importance: TaskPriority.fromWire(json['importance']),
      status: TaskActivityStatus.fromWire(json['status']),
      previousDate: parseFarmDate(json['previous_date']) ?? DateTime(1970),
      proposedDate: parseFarmDate(json['proposed_date']) ?? DateTime(1970),
      changed: json['changed'] == true,
      applicable: json['applicable'] == true,
      warnings: ((json['warnings'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

class HarvestEstimatePreviewModel {
  const HarvestEstimatePreviewModel({
    this.affected = false,
    this.previousEstimate,
    this.proposedEstimate,
  });

  final bool affected;
  final DateTime? previousEstimate;
  final DateTime? proposedEstimate;

  factory HarvestEstimatePreviewModel.fromJson(Map<String, dynamic> json) {
    return HarvestEstimatePreviewModel(
      affected: json['affected'] == true,
      previousEstimate: parseFarmDate(json['previous_estimate']),
      proposedEstimate: parseFarmDate(json['proposed_estimate']),
    );
  }
}

class BulkPreviewModel {
  const BulkPreviewModel({
    required this.cropSeasonId,
    required this.scheduleRevision,
    this.changes = const [],
    required this.harvestEstimate,
    this.blockingErrors = const [],
    this.warnings = const [],
  });

  final String cropSeasonId;
  final int scheduleRevision;
  final List<ScheduleChangePreviewModel> changes;
  final HarvestEstimatePreviewModel harvestEstimate;
  final List<String> blockingErrors;
  final List<String> warnings;

  bool get isValid => blockingErrors.isEmpty;

  factory BulkPreviewModel.fromJson(Map<String, dynamic> json) {
    return BulkPreviewModel(
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      scheduleRevision: (json['schedule_revision'] as num?)?.toInt() ?? 0,
      changes: ((json['changes'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) => ScheduleChangePreviewModel.fromJson(
              item.cast<String, dynamic>(),
            ),
          )
          .toList(),
      harvestEstimate: HarvestEstimatePreviewModel.fromJson(
        (json['harvest_estimate'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      blockingErrors: ((json['blocking_errors'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
      warnings: ((json['warnings'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

class AIProposalModel {
  const AIProposalModel({
    required this.cropSeasonId,
    required this.baseRevision,
    this.changes = const [],
    required this.harvestEstimate,
    this.rationale,
    this.warnings = const [],
  });

  final String cropSeasonId;
  final int baseRevision;
  final List<ScheduleChangePreviewModel> changes;
  final HarvestEstimatePreviewModel harvestEstimate;
  final String? rationale;
  final List<String> warnings;

  factory AIProposalModel.fromJson(Map<String, dynamic> json) {
    return AIProposalModel(
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      baseRevision: (json['base_revision'] as num?)?.toInt() ?? 0,
      changes: ((json['changes'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (item) => ScheduleChangePreviewModel.fromJson(
              item.cast<String, dynamic>(),
            ),
          )
          .toList(),
      harvestEstimate: HarvestEstimatePreviewModel.fromJson(
        (json['harvest_estimate'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      rationale: json['rationale']?.toString(),
      warnings: ((json['warnings'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

class ScheduleMutationResultModel {
  const ScheduleMutationResultModel({
    required this.cropSeasonId,
    required this.scheduleRevision,
    this.affectedActivityIds = const [],
    this.replayed = false,
    this.message = 'Schedule updated.',
  });

  final String cropSeasonId;
  final int scheduleRevision;
  final List<String> affectedActivityIds;
  final bool replayed;
  final String message;

  factory ScheduleMutationResultModel.fromJson(Map<String, dynamic> json) {
    return ScheduleMutationResultModel(
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      scheduleRevision: (json['schedule_revision'] as num?)?.toInt() ?? 0,
      affectedActivityIds:
          ((json['affected_activity_ids'] as List?) ?? const [])
              .map((item) => item.toString())
              .toList(),
      replayed: json['replayed'] == true,
      message: json['message']?.toString() ?? 'Schedule updated.',
    );
  }
}

class ActivityHistoryEventModel {
  const ActivityHistoryEventModel({
    required this.id,
    required this.eventType,
    required this.changeMethod,
    this.previousStatus,
    this.newStatus,
    this.previousScheduledDate,
    this.newScheduledDate,
    this.previousCompletedDate,
    this.newCompletedDate,
    this.skipReason,
    this.scheduleRevision,
    this.note,
    this.createdAt,
  });

  final String id;
  final String eventType;
  final String changeMethod;
  final String? previousStatus;
  final String? newStatus;
  final DateTime? previousScheduledDate;
  final DateTime? newScheduledDate;
  final DateTime? previousCompletedDate;
  final DateTime? newCompletedDate;
  final TaskSkipReason? skipReason;
  final int? scheduleRevision;
  final String? note;
  final DateTime? createdAt;

  factory ActivityHistoryEventModel.fromJson(Map<String, dynamic> json) {
    return ActivityHistoryEventModel(
      id: json['id']?.toString() ?? '',
      eventType: json['event_type']?.toString() ?? '',
      changeMethod: json['change_method']?.toString() ?? '',
      previousStatus: json['previous_status']?.toString(),
      newStatus: json['new_status']?.toString(),
      previousScheduledDate: parseFarmDate(json['previous_scheduled_date']),
      newScheduledDate: parseFarmDate(json['new_scheduled_date']),
      previousCompletedDate: parseFarmDate(json['previous_completed_date']),
      newCompletedDate: parseFarmDate(json['new_completed_date']),
      skipReason: TaskSkipReason.fromWire(json['skip_reason']),
      scheduleRevision: (json['schedule_revision'] as num?)?.toInt(),
      note: json['note']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
    );
  }
}

// ============================================================
// OFFLINE QUEUE
// ============================================================

enum TaskSyncState {
  idle,
  offline,
  waitingToSync,
  syncing,
  synced,
  failed,
  conflict,
}

enum PendingOperationKind { complete, skip, reschedule }

enum PendingOperationStatus {
  pending,
  syncing,
  waitingRetry,
  waitingAuth,
  waitingDependency,
  conflict,
  permanentFailure,
  confirmed,
}

enum QueueFailureCategory {
  none,
  network,
  timeout,
  rateLimited,
  server,
  authentication,
  authorization,
  validation,
  notFound,
  conflict,
  unavailable,
  unknown,
}

/// Why a queued change needs farmer review.
///
/// This is deliberately separate from [QueueFailureCategory]: a connectivity
/// failure is retried automatically, while only a genuine data/lifecycle
/// mismatch opens the conflict sheet.
enum ConflictCategory {
  none,
  scheduleRevision,
  activityDeleted,
  cropLifecycle,
  permissionRevoked,
  validation,
  authentication,
  connectivity,
  unknown,
}

class PendingTaskOperation {
  const PendingTaskOperation({
    required this.id,
    required this.kind,
    required this.activityId,
    required this.cropSeasonId,
    required this.activityTitle,
    required this.createdAt,
    this.scheduledDate,
    this.completedDate,
    this.skipReason,
    this.skipReasonNote,
    this.previousScheduledDate,
    this.previousStatus,
    this.expectedRevision,
    this.attempts = 0,
    this.lastError,
    this.conflictMessage,
    this.accountId,
    this.farmId,
    this.dependencyIds = const [],
    this.lastAttemptAt,
    this.nextRetryAt,
    this.failureCategory = QueueFailureCategory.none,
    this.status = PendingOperationStatus.pending,
    this.conflictCategory = ConflictCategory.none,
    this.conflictDetectedAt,
    this.serverRevision,
    this.serverStatus,
    this.serverScheduledDate,
    this.serverCompletedDate,
    this.supersedesOperationId,
  });

  final String id;
  final PendingOperationKind kind;
  final String activityId;
  final String cropSeasonId;
  final String activityTitle;
  final DateTime createdAt;
  final DateTime? scheduledDate;
  final DateTime? completedDate;
  final TaskSkipReason? skipReason;
  final String? skipReasonNote;
  final DateTime? previousScheduledDate;
  final String? previousStatus;
  final int? expectedRevision;
  final int attempts;
  final String? lastError;
  final String? conflictMessage;

  // ---- P5.5.3 durable metadata (all optional for legacy records) ----
  final String? accountId;
  final String? farmId;
  final List<String> dependencyIds;
  final DateTime? lastAttemptAt;
  final DateTime? nextRetryAt;
  final QueueFailureCategory failureCategory;
  final PendingOperationStatus status;

  // ---- P5.5.4 conflict metadata (optional for legacy records) ----
  final ConflictCategory conflictCategory;
  final DateTime? conflictDetectedAt;

  /// Latest server values observed while reviewing, when available.
  final int? serverRevision;
  final String? serverStatus;
  final DateTime? serverScheduledDate;
  final DateTime? serverCompletedDate;

  /// Set on a newly created operation after "Reapply" or "Choose another
  /// date", pointing at the conflicted operation it replaces.
  final String? supersedesOperationId;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'activity_id': activityId,
    'crop_season_id': cropSeasonId,
    'activity_title': activityTitle,
    'created_at': createdAt.toIso8601String(),
    'scheduled_date': scheduledDate == null
        ? null
        : formatIsoDate(scheduledDate!),
    'completed_date': completedDate == null
        ? null
        : formatIsoDate(completedDate!),
    'skip_reason': skipReason?.wireValue,
    'skip_reason_note': skipReasonNote,
    'previous_scheduled_date': previousScheduledDate == null
        ? null
        : formatIsoDate(previousScheduledDate!),
    'previous_status': previousStatus,
    'expected_revision': expectedRevision,
    'attempts': attempts,
    'last_error': lastError,
    'conflict_message': conflictMessage,
    'account_id': accountId,
    'farm_id': farmId,
    'dependency_ids': dependencyIds,
    'last_attempt_at': lastAttemptAt?.toIso8601String(),
    'next_retry_at': nextRetryAt?.toIso8601String(),
    'failure_category': failureCategory.name,
    'status': status.name,
    'conflict_category': conflictCategory.name,
    'conflict_detected_at': conflictDetectedAt?.toIso8601String(),
    'server_revision': serverRevision,
    'server_status': serverStatus,
    'server_scheduled_date': serverScheduledDate == null
        ? null
        : formatIsoDate(serverScheduledDate!),
    'server_completed_date': serverCompletedDate == null
        ? null
        : formatIsoDate(serverCompletedDate!),
    'supersedes_operation_id': supersedesOperationId,
  };

  factory PendingTaskOperation.fromJson(Map<String, dynamic> json) {
    return PendingTaskOperation(
      id: json['id']?.toString() ?? '',
      kind: PendingOperationKind.values.firstWhere(
        (item) => item.name == json['kind'],
        orElse: () => PendingOperationKind.complete,
      ),
      activityId: json['activity_id']?.toString() ?? '',
      cropSeasonId: json['crop_season_id']?.toString() ?? '',
      activityTitle: json['activity_title']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      scheduledDate: parseFarmDate(json['scheduled_date']),
      completedDate: parseFarmDate(json['completed_date']),
      skipReason: TaskSkipReason.fromWire(json['skip_reason']),
      skipReasonNote: json['skip_reason_note']?.toString(),
      previousScheduledDate: parseFarmDate(json['previous_scheduled_date']),
      previousStatus: json['previous_status']?.toString(),
      expectedRevision: (json['expected_revision'] as num?)?.toInt(),
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      lastError: json['last_error']?.toString(),
      conflictMessage: json['conflict_message']?.toString(),
      accountId: json['account_id']?.toString(),
      farmId: json['farm_id']?.toString(),
      dependencyIds: [
        for (final id in (json['dependency_ids'] as List?) ?? const [])
          if (id != null) id.toString(),
      ],
      lastAttemptAt: DateTime.tryParse(
        json['last_attempt_at']?.toString() ?? '',
      ),
      nextRetryAt: DateTime.tryParse(json['next_retry_at']?.toString() ?? ''),
      failureCategory: QueueFailureCategory.values.firstWhere(
        (item) => item.name == json['failure_category'],
        orElse: () => QueueFailureCategory.unknown,
      ),
      status: PendingOperationStatus.values.firstWhere(
        (item) => item.name == json['status'],
        orElse: () => json['conflict_message'] != null
            ? PendingOperationStatus.conflict
            : (json['attempts'] as num?)?.toInt() != null &&
                  ((json['attempts'] as num?)?.toInt() ?? 0) > 0
            ? PendingOperationStatus.waitingRetry
            : PendingOperationStatus.pending,
      ),
      conflictCategory: ConflictCategory.values.firstWhere(
        (item) => item.name == json['conflict_category'],
        orElse: () => json['conflict_message'] != null
            ? ConflictCategory.scheduleRevision
            : ConflictCategory.none,
      ),
      conflictDetectedAt: DateTime.tryParse(
        json['conflict_detected_at']?.toString() ?? '',
      ),
      serverRevision: (json['server_revision'] as num?)?.toInt(),
      serverStatus: json['server_status']?.toString(),
      serverScheduledDate: parseFarmDate(json['server_scheduled_date']),
      serverCompletedDate: parseFarmDate(json['server_completed_date']),
      supersedesOperationId: json['supersedes_operation_id']?.toString(),
    );
  }

  PendingTaskOperation copyWith({
    String? id,
    int? attempts,
    String? lastError,
    String? conflictMessage,
    bool clearConflict = false,
    DateTime? scheduledDate,
    int? expectedRevision,
    String? accountId,
    String? farmId,
    List<String>? dependencyIds,
    DateTime? lastAttemptAt,
    DateTime? nextRetryAt,
    QueueFailureCategory? failureCategory,
    PendingOperationStatus? status,
    ConflictCategory? conflictCategory,
    DateTime? conflictDetectedAt,
    int? serverRevision,
    String? serverStatus,
    DateTime? serverScheduledDate,
    DateTime? serverCompletedDate,
    String? supersedesOperationId,
  }) {
    return PendingTaskOperation(
      id: id ?? this.id,
      kind: kind,
      activityId: activityId,
      cropSeasonId: cropSeasonId,
      activityTitle: activityTitle,
      createdAt: createdAt,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      completedDate: completedDate,
      skipReason: skipReason,
      skipReasonNote: skipReasonNote,
      previousScheduledDate: previousScheduledDate,
      previousStatus: previousStatus,
      expectedRevision: expectedRevision ?? this.expectedRevision,
      attempts: attempts ?? this.attempts,
      lastError: lastError ?? this.lastError,
      conflictMessage: clearConflict
          ? null
          : (conflictMessage ?? this.conflictMessage),
      accountId: accountId ?? this.accountId,
      farmId: farmId ?? this.farmId,
      dependencyIds: dependencyIds ?? this.dependencyIds,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      nextRetryAt: nextRetryAt ?? this.nextRetryAt,
      failureCategory: failureCategory ?? this.failureCategory,
      status: status ?? this.status,
      conflictCategory:
          conflictCategory ??
          (clearConflict ? ConflictCategory.none : this.conflictCategory),
      conflictDetectedAt:
          conflictDetectedAt ??
          (clearConflict ? null : this.conflictDetectedAt),
      serverRevision:
          serverRevision ?? (clearConflict ? null : this.serverRevision),
      serverStatus: serverStatus ?? (clearConflict ? null : this.serverStatus),
      serverScheduledDate:
          serverScheduledDate ??
          (clearConflict ? null : this.serverScheduledDate),
      serverCompletedDate:
          serverCompletedDate ??
          (clearConflict ? null : this.serverCompletedDate),
      supersedesOperationId:
          supersedesOperationId ?? this.supersedesOperationId,
    );
  }
}
