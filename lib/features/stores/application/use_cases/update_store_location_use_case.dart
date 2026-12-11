import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';

/// Actualiza las coordenadas GPS (`latitude`, `longitude`) de un comercio,
/// validando rango geográfico y propiedad del usuario autenticado.
class UpdateStoreLocationUseCase {
  final StoreRepository repository;

  const UpdateStoreLocationUseCase(this.repository);

  Future<Result<Store, Failure>> call({
    required String storeId,
    required String authenticatedUserId,
    required double latitude,
    required double longitude,
  }) async {
    if (storeId.trim().isEmpty) {
      return const FailureResult(
        ValidationFailure('El identificador del comercio es obligatorio.'),
      );
    }
    if (authenticatedUserId.trim().isEmpty) {
      return const FailureResult(
        UnauthorizedFailure(
          'Debes iniciar sesión para actualizar la ubicación del comercio.',
        ),
      );
    }
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      return const FailureResult(
        ValidationFailure('La latitud debe estar entre -90 y 90.'),
      );
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      return const FailureResult(
        ValidationFailure('La longitud debe estar entre -180 y 180.'),
      );
    }

    final existingResult = await repository.getStoreById(storeId);
    if (existingResult.isFailure) {
      return FailureResult(existingResult.failureOrNull!);
    }
    final existing = existingResult.dataOrNull!;
    if (existing.ownerId != authenticatedUserId) {
      return const FailureResult(
        UnauthorizedFailure(
          'No tienes permiso para modificar la ubicación de otro comercio.',
        ),
      );
    }

    return repository.updateStoreLocation(
      storeId: storeId,
      ownerId: authenticatedUserId,
      latitude: latitude,
      longitude: longitude,
    );
  }
}
