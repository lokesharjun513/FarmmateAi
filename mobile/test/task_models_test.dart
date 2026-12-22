import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';

import 'fake_task_services.dart';

void main() {
  test('farm summary parses null percentage as no plan', () {
    final summary = FarmTaskSummaryModel.fromJson({
      'farm_id': 'farm-1',
      'farm_name': 'North Field',
      'location_label': 'Nellore',
      'land_area': 2.5,
      'land_unit': 'Acres',
      'is_primary': true,
      'timezone': 'Asia/Kolkata',
      'farm_today': '2026-12-19',
      'timezone_resolved': true,
      'crops': [],
      'progress': {
        'total': 0,
        'completed': 0,
        'skipped': 0,
        'pending': 0,
        'overdue': 0,
        'today': 0,
        'resolved': 0,
        'percentage': null,
        'label': 'No activities planned',
      },
    });

    expect(summary.progress.percentage, isNull);
    expect(summary.progress.hasActivities, isFalse);
    expect(summary.farmToday, DateTime(2026, 12, 19));
    expect(summary.cropLabel, 'No active crops');
  });

  test('farm activity parses skip record and overdue flags', () {
    final item = FarmActivityItemModel.fromJson({
      'id': 'activity-1',
      'crop_season_id': 'crop-1',
      'crop_name': 'Rice',
      'stage_id': null,
      'stage_name': 'Vegetative',
      'activity_type': 'IRRIGATION',
      'title': 'Irrigate field',
      'priority': 'HIGH',
      'status': 'SKIPPED',
      'scheduled_date': '2026-12-17',
      'completed_date': '2026-12-18',
      'skip_reason': 'RAIN_OR_WEATHER',
      'skip_reason_note': 'Heavy rain',
      'is_today': false,
      'is_overdue': true,
      'overdue_days': 2,
      'crop_status': 'ACTIVE',
      'crop_schedule_revision': 4,
    });

    expect(item.status, TaskActivityStatus.skipped);
    expect(item.skipReason, TaskSkipReason.rainOrWeather);
    expect(item.skipReasonNote, 'Heavy rain');
    expect(item.isOverdue, isTrue);
    expect(item.overdueDays, 2);
    expect(item.cropScheduleRevision, 4);
    expect(item.priority, TaskPriority.high);
    expect(item.scheduledDate, DateTime(2026, 12, 17));
  });

  test('unknown enum wire values fall back safely', () {
    expect(
      TaskActivityStatus.fromWire('SOMETHING_NEW'),
      TaskActivityStatus.pending,
    );
    expect(TaskSkipReason.fromWire('NOPE'), isNull);
    expect(TaskPriority.fromWire(null), TaskPriority.medium);
  });

  test('farm date parsing never shifts across timezones', () {
    expect(parseFarmDate('2026-12-19'), DateTime(2026, 12, 19));
    expect(parseFarmDate('2026-12-19T00:00:00'), DateTime(2026, 12, 19));
    expect(parseFarmDate(null), isNull);
    expect(parseFarmDate('not-a-date'), isNull);

    expect(formatIsoDate(DateTime(2026, 1, 5)), '2026-01-05');
    expect(formatFarmDate(DateTime(2026, 1, 5)), '5 Jan 2026');
  });

  test('pending operation survives a JSON roundtrip', () {
    final operation = PendingTaskOperation(
      id: 'op-1',
      kind: PendingOperationKind.skip,
      activityId: 'activity-1',
      cropSeasonId: 'crop-1',
      activityTitle: 'Irrigate field',
      createdAt: DateTime(2026, 12, 19, 10),
      skipReason: TaskSkipReason.rainOrWeather,
      skipReasonNote: 'Rain',
      expectedRevision: 3,
      attempts: 2,
      lastError: 'offline',
    );

    final restored = PendingTaskOperation.fromJson(operation.toJson());

    expect(restored.id, operation.id);
    expect(restored.kind, PendingOperationKind.skip);
    expect(restored.skipReason, TaskSkipReason.rainOrWeather);
    expect(restored.expectedRevision, 3);
    expect(restored.attempts, 2);
  });

  test('conflict metadata survives a JSON roundtrip', () {
    final operation = PendingTaskOperation(
      id: 'op-conflict',
      kind: PendingOperationKind.reschedule,
      activityId: 'activity-1',
      cropSeasonId: 'crop-1',
      activityTitle: 'Irrigate field',
      createdAt: DateTime(2026, 12, 19, 10),
      scheduledDate: DateTime(2026, 12, 24),
      expectedRevision: 3,
      conflictMessage: 'Schedule changed.',
      conflictCategory: ConflictCategory.scheduleRevision,
      conflictDetectedAt: DateTime(2026, 12, 22, 9),
      serverRevision: 7,
      serverStatus: 'PENDING',
      serverScheduledDate: DateTime(2026, 12, 21),
      serverCompletedDate: DateTime(2026, 12, 20),
      supersedesOperationId: 'op-original',
      status: PendingOperationStatus.conflict,
    );

    final restored = PendingTaskOperation.fromJson(operation.toJson());

    expect(restored.conflictCategory, ConflictCategory.scheduleRevision);
    expect(restored.conflictDetectedAt, DateTime(2026, 12, 22, 9));
    expect(restored.expectedRevision, 3);
    expect(restored.serverRevision, 7);
    expect(restored.serverStatus, 'PENDING');
    expect(restored.serverScheduledDate, DateTime(2026, 12, 21));
    expect(restored.serverCompletedDate, DateTime(2026, 12, 20));
    expect(restored.supersedesOperationId, 'op-original');
  });

  test('legacy conflict JSON still migrates to a typed category', () {
    final operation = PendingTaskOperation.fromJson({
      'id': 'op-legacy-conflict',
      'kind': PendingOperationKind.complete.name,
      'activity_id': 'activity-1',
      'crop_season_id': 'crop-1',
      'activity_title': 'Irrigate',
      'created_at': '2026-12-19T06:00:00.000',
      'conflict_message': 'Schedule changed on another device.',
    });

    expect(operation.status, PendingOperationStatus.conflict);
    expect(operation.conflictCategory, ConflictCategory.scheduleRevision);
    expect(operation.conflictDetectedAt, isNull);
  });

  test('overview and timeline roundtrip through toJson', () {
    final overview = TasksOverviewModel(
      farms: [farmFixture()],
      totals: progressFixture(),
    );

    final restoredOverview = TasksOverviewModel.fromJson(overview.toJson());

    expect(restoredOverview.farms.single.farmName, 'North Field');
    expect(restoredOverview.totals.percentage, 50);

    final timeline = timelineFixture();

    final restoredTimeline = ScheduleTimelineModel.fromJson(timeline.toJson());

    expect(restoredTimeline.activities.single.title, 'Irrigate field');
    expect(restoredTimeline.activities.single.cropScheduleRevision, 3);
  });

  test('legacy pending operation migrates without losing identity', () {
    final legacy = {
      'id': 'op-legacy-1',
      'kind': PendingOperationKind.complete.name,
      'activity_id': 'activity-1',
      'crop_season_id': 'crop-1',
      'activity_title': 'Irrigate',
      'created_at': '2026-12-19T06:00:00.000',
      'completed_date': '2026-12-19',
      'attempts': 2,
      'last_error': 'No connection',
    };

    final operation = PendingTaskOperation.fromJson(legacy);

    expect(operation.id, 'op-legacy-1');
    expect(operation.activityId, 'activity-1');
    expect(operation.completedDate, DateTime(2026, 12, 19));
    expect(operation.status, PendingOperationStatus.waitingRetry);

    final restored = PendingTaskOperation.fromJson(operation.toJson());

    expect(restored.id, operation.id);
    expect(restored.activityId, operation.activityId);
    expect(restored.completedDate, operation.completedDate);
  });

  test('Retry-After parsing accepts seconds and dates, rejects invalid', () {
    final now = DateTime.utc(2026, 12, 21, 12);

    expect(TaskRepository.parseRetryAfter('120'), const Duration(seconds: 120));
    expect(
      TaskRepository.parseRetryAfter(
        HttpDate.format(now.add(const Duration(minutes: 2))),
        now: now,
      ),
      const Duration(minutes: 2),
    );
    expect(TaskRepository.parseRetryAfter(null), isNull);
    expect(TaskRepository.parseRetryAfter('not-a-date'), isNull);
    expect(TaskRepository.parseRetryAfter('0'), isNull);
    expect(
      TaskRepository.parseRetryAfter(
        HttpDate.format(now.subtract(const Duration(minutes: 1))),
        now: now,
      ),
      isNull,
    );
  });
}
