import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../entities/store.dart';

abstract class StoreRepository {
  Future<Result<List<Store>, Failure>> getStores();
  Future<Result<List<Store>, Failure>> getOpenStores();
  Future<Result<Store, Failure>> getStoreById(String id);
  Future<Result<Store, Failure>> createStore(Store store);
  Future<Result<Store, Failure>> updateStore(Store store);
  Future<Result<List<Store>, Failure>> getNearbyStores({
    required double latitude,
    required double longitude,
    double radiusInKm = 10.0,
  });
  Future<Result<void, Failure>> updateStoreStatus(String storeId, bool isOpen);
  Future<Result<Store, Failure>> updateStoreLocation({
    required String storeId,
    required String ownerId,
    required double latitude,
    required double longitude,
  });
}
