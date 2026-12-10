import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/payment_record.dart';
import '../../domain/repositories/payment_repository.dart';

/// El comercio consulta el registro de pago de un pedido.
class GetPaymentByOrderUseCase {
  final PaymentRepository repository;

  const GetPaymentByOrderUseCase(this.repository);

  Future<Result<PaymentRecord?, Failure>> call(String orderId) {
    if (orderId.trim().isEmpty) {
      return Future.value(
        const FailureResult(ValidationFailure('El pedido es obligatorio.')),
      );
    }
    return repository.getPaymentByOrderId(orderId.trim());
  }
}

/// El comercio confirma que recibió el dinero.
/// Solo el dueño de la tienda puede ejecutarlo (RLS lo verifica en backend).
class ConfirmPaymentUseCase {
  final PaymentRepository repository;

  const ConfirmPaymentUseCase(this.repository);

  Future<Result<PaymentRecord, Failure>> call({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) {
    if (paymentId.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El registro de pago es obligatorio.'),
        ),
      );
    }
    if (verifiedBy.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La identidad del comercio es obligatoria.'),
        ),
      );
    }
    return repository.confirmPayment(
      paymentId: paymentId,
      verifiedBy: verifiedBy,
      notes: notes,
    );
  }
}

/// El comercio rechaza el pago (comprobante inválido o no verificable).
class RejectPaymentUseCase {
  final PaymentRepository repository;

  const RejectPaymentUseCase(this.repository);

  Future<Result<PaymentRecord, Failure>> call({
    required String paymentId,
    required String verifiedBy,
    required String reason,
  }) {
    if (paymentId.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El registro de pago es obligatorio.'),
        ),
      );
    }
    if (verifiedBy.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La identidad del comercio es obligatoria.'),
        ),
      );
    }
    if (reason.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El motivo del rechazo es obligatorio.'),
        ),
      );
    }
    return repository.rejectPayment(
      paymentId: paymentId,
      verifiedBy: verifiedBy,
      reason: reason,
    );
  }
}

/// El comercio marca el pago como en revisión.
class MarkUnderReviewUseCase {
  final PaymentRepository repository;

  const MarkUnderReviewUseCase(this.repository);

  Future<Result<PaymentRecord, Failure>> call({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) {
    if (paymentId.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El registro de pago es obligatorio.'),
        ),
      );
    }
    if (verifiedBy.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La identidad del comercio es obligatoria.'),
        ),
      );
    }
    return repository.markUnderReview(
      paymentId: paymentId,
      verifiedBy: verifiedBy,
      notes: notes,
    );
  }
}
