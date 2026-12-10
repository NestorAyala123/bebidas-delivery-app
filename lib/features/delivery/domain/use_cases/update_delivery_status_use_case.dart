import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../entities/delivery_request.dart';
import '../entities/delivery_status.dart';
import '../repositories/delivery_repository.dart';

/// Caso de uso para avanzar el estado del ciclo operativo de una entrega.
///
/// Aplica las reglas de negocio de transición:
/// - RN05: Transiciones conceptuales válidas de [DeliveryStatus].
/// - No se puede avanzar desde estados terminales (delivered, cancelled).
/// - Para estados operativos (arrivedAtStore, pickedUp, onTheWay, delivered):
///   solo el repartidor asignado a la entrega puede realizarlos.
/// - Para cancelación (cancelled): el cliente propietario, la tienda o el repartidor
///   asignado pueden cancelarla antes de que sea entregada.
///
/// 100% pure Dart, independiente de Flutter y Firebase.
class UpdateDeliveryStatusUseCase {
  final DeliveryRepository repository;

  const UpdateDeliveryStatusUseCase(this.repository);

  Future<Result<DeliveryRequest, Failure>> call({
    required String deliveryRequestId,
    required DeliveryStatus nextStatus,
    IdentityContract? requesterIdentity,
  }) async {
    // 1. Autorización de identidad
    if (requesterIdentity == null) {
      return const FailureResult(
        UnauthorizedFailure(
          'Se requiere la identidad autenticada para actualizar el estado de la entrega.',
        ),
      );
    }

    if (!requesterIdentity.isActive) {
      return const FailureResult(
        UnauthorizedFailure('El usuario autenticado se encuentra inactivo.'),
      );
    }

    // 2. Obtener la solicitud
    final requestResult = await repository.getDeliveryRequestById(
      deliveryRequestId,
    );
    if (requestResult.isFailure) {
      return FailureResult(requestResult.failureOrNull!);
    }
    final request = requestResult.dataOrNull!;

    // 3. Validar no terminal
    if (request.status.isTerminal) {
      return FailureResult(
        BusinessRuleFailure(
          'No se puede modificar una entrega en estado terminal (${request.status.label}).',
        ),
      );
    }

    // 4. Validar transición de estado
    if (!request.status.canTransitionTo(nextStatus)) {
      return FailureResult(
        BusinessRuleFailure(
          'RN05: Transición no permitida de "${request.status.label}" a "${nextStatus.label}".',
        ),
      );
    }

    // 5. Validar permisos según tipo de transición
    if (nextStatus == DeliveryStatus.cancelled) {
      final isAuthorizedToCancel =
          requesterIdentity.id == request.customerId ||
          requesterIdentity.id == request.storeId ||
          requesterIdentity.rbacRole == Role.store ||
          (request.assignedDriverId != null &&
              requesterIdentity.id == request.assignedDriverId);

      if (!isAuthorizedToCancel) {
        return const FailureResult(
          UnauthorizedFailure(
            'No estás autorizado para cancelar esta solicitud de entrega.',
          ),
        );
      }
    } else {
      // Transición operativa de ejecución: solo el repartidor asignado
      if (requesterIdentity.rbacRole != Role.driver) {
        return const FailureResult(
          UnauthorizedFailure(
            'Solo un repartidor puede avanzar las etapas operativas de la entrega.',
          ),
        );
      }

      if (request.assignedDriverId == null ||
          requesterIdentity.id != request.assignedDriverId) {
        return const FailureResult(
          UnauthorizedFailure(
            'Solo el repartidor asignado a esta entrega puede actualizar su avance.',
          ),
        );
      }
    }

    // 6. Actualizar en el repositorio
    final updateResult = await repository.updateDeliveryStatus(
      deliveryRequestId,
      nextStatus,
    );
    if (updateResult.isFailure) {
      return FailureResult(updateResult.failureOrNull!);
    }

    final updatedRequest = request.transitionTo(nextStatus);
    return Success(updatedRequest);
  }
}
