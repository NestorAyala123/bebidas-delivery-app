import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../entities/delivery_request.dart';
import '../entities/delivery_status.dart';
import '../repositories/delivery_repository.dart';

/// Caso de uso para ajustar la propuesta económica inicial del cliente ante
/// falta de ofertas o contingencia en la búsqueda de repartidores.
///
/// Aplica reglas de negocio:
/// - Solo el cliente propietario de la solicitud puede ajustar la oferta.
/// - La solicitud debe estar activa en estado [DeliveryStatus.pendingOffer] y sin repartidor asignado.
/// - El monto propuesto debe ser positivo y encontrarse dentro de límites razonables
///   (hasta 3 veces la tarifa referencial para evitar abusos o errores de digitación).
///
/// 100% pure Dart, independiente de Flutter y Firebase.
class AdjustCustomerDeliveryOfferUseCase {
  final DeliveryRepository repository;

  const AdjustCustomerDeliveryOfferUseCase(this.repository);

  Future<Result<DeliveryRequest, Failure>> call({
    required String deliveryRequestId,
    required double newOfferAmount,
    IdentityContract? requesterIdentity,
  }) async {
    // 1. Autorización: identidad autenticada
    if (requesterIdentity == null) {
      return const FailureResult(
        UnauthorizedFailure(
          'Se requiere la identidad autenticada para ajustar la oferta de la solicitud.',
        ),
      );
    }

    if (!requesterIdentity.isActive) {
      return const FailureResult(
        UnauthorizedFailure('El usuario autenticado se encuentra inactivo.'),
      );
    }

    if (requesterIdentity.rbacRole != Role.client) {
      return const FailureResult(
        UnauthorizedFailure(
          'Solo clientes pueden proponer o ajustar la oferta de entrega.',
        ),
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

    // 3. Validar propiedad
    if (requesterIdentity.id != request.customerId) {
      return const FailureResult(
        UnauthorizedFailure(
          'No estás autorizado para modificar la oferta de esta solicitud.',
        ),
      );
    }

    // 4. Validar estado y precondiciones
    if (request.status != DeliveryStatus.pendingOffer ||
        request.assignedDriverId != null) {
      return const FailureResult(
        BusinessRuleFailure(
          'Solo se puede ajustar la oferta en solicitudes pendientes de asignación.',
        ),
      );
    }

    // 5. Validar monto propuesto
    if (newOfferAmount.isNaN ||
        newOfferAmount.isInfinite ||
        newOfferAmount <= 0) {
      return const FailureResult(
        ValidationFailure('La nueva oferta debe ser un importe mayor a 0.'),
      );
    }

    // Límite razonable: máximo 3 veces la tarifa referencial
    final maxAllowed = request.referenceFare * 3;
    if (newOfferAmount > maxAllowed) {
      return FailureResult(
        ValidationFailure(
          'La oferta no puede exceder el triple de la tarifa referencial (\$${maxAllowed.toStringAsFixed(2)}).',
        ),
      );
    }

    return repository.updateCustomerOffer(
      deliveryRequestId: deliveryRequestId,
      newOffer: newOfferAmount,
    );
  }
}
