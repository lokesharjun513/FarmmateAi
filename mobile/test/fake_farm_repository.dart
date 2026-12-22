import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart' show
  FarmModel,
  FarmCreateInput,
  FarmDeletionPreview,
  FarmUpdateInput;

class FakeFarmRepository implements FarmRepository {
  final List<FarmModel> _farms;

  Object? error;
  int getFarmsCalls = 0;

  FakeFarmRepository({List<FarmModel>? farms})
      : _farms = farms ?? [
          const FarmModel(
            id: '1',
            farmerId: 'f1',
            farmName: 'Test Farm 1',
            state: 'State',
            district: 'District',
            mandal: 'Mandal',
            village: 'Village',
            latitude: 10.0,
            longitude: 20.0,
            landArea: 10.0,
            landUnit: 'Acres',
            soilType: 'Loam',
            waterSource: 'Well',
            waterAvailability: 'Good',
            irrigationMethod: 'Drip',
            isPrimary: true,
          ),
        ];

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    return _farms.firstWhere((f) => f.id == farmId);
  }

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async {
    getFarmsCalls++;

    if (error != null) {
      throw error!;
    }

    return _farms;
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async {
    throw UnimplementedError();
  }

  @override
  Future<FarmModel> setPrimary(String farmId) async {
    throw UnimplementedError();
  }

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteFarm(String farmId) async {
    throw UnimplementedError();
  }
}
