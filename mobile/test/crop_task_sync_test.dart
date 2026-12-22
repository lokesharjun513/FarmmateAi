import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';

import 'crop_detail_screen_test.dart' as fixtures;
import 'fake_task_services.dart';

Future<void> _neverRetry(Duration _) => Completer<void>().future;

Future<void> _settle() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _GatedCropRepository extends fixtures.FakeCropRepository {
  _GatedCropRepository({super.stages, super.activities});

  Completer<void>? activityGate;

  @override
  Future<List<CropActivityModel>> getCropActivities(String cropSeasonId) async {
    final snapshot = List<CropActivityModel>.of(activities);
    final waiting = activityGate;
    if (waiting != null) await waiting.future;
    return snapshot;
  }
}

CropActivityModel _activity(String status) => CropActivityModel.fromJson({
  'id': 'activity-1',
  'crop_season_id': 'crop-1',
  'stage_id': 'stage-1',
  'title': 'Irrigate rows',
  'activity_type': 'IRRIGATION',
  'scheduled_date': '2026-06-12',
  'completed_date': status == 'COMPLETED' ? '2026-06-13' : null,
  'status': status,
  'priority': 'MEDIUM',
});

void main() {
  testWidgets('a confirmed task change refreshes the visible crop journey', (
    _,
  ) async {
    final repository = _GatedCropRepository(
      stages: [fixtures.testStage()],
      activities: [_activity('PENDING')],
    );
    final provider = fixtures.buildProvider(repository);

    await provider.loadCropPlan('crop-1', allowEmpty: true);
    expect(provider.planActivities.single.status, CropActivityStatus.pending);
    expect(repository.stageCalls, 1);

    repository.activities = [_activity('COMPLETED')];
    await provider.refreshAfterTaskChange();

    expect(repository.stageCalls, 2);
    expect(provider.planActivities.single.status, CropActivityStatus.completed);
  });

  testWidgets('an older in-flight response cannot overwrite newer state', (
    _,
  ) async {
    final repository = _GatedCropRepository(
      stages: [fixtures.testStage()],
      activities: [_activity('PENDING')],
    );
    final provider = fixtures.buildProvider(repository);

    final olderGate = Completer<void>();
    repository.activityGate = olderGate;
    final older = provider.loadCropPlan('crop-1', allowEmpty: true);

    repository.activityGate = null;
    repository.activities = [_activity('COMPLETED')];
    await provider.loadCropPlan('crop-1', allowEmpty: true);
    expect(provider.planActivities.single.status, CropActivityStatus.completed);

    // The older response resolves last and must be discarded.
    olderGate.complete();
    await older;
    expect(provider.planActivities.single.status, CropActivityStatus.completed);
  });

  test('a confirmed task mutation asks crops to resynchronize', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();
    var refreshes = 0;
    final provider = TaskProvider(
      repository: repository,
      offlineStore: store,
      retryDelay: _neverRetry,
      onScheduleChanged: () => refreshes++,
    );
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');
    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(repository.completeCalls, 1);
    expect(refreshes, greaterThan(0));
  });
}
