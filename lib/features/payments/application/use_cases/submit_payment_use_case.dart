import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/payment_record.dart';
import '../../domain/repositories/payment_repository.dart';

/// El repartidor registra el pago en efectivo que recibió del cliente.
///
/// Calcula el vuelto y delega al repositorio. Si el cliente entregó
/// menos de lo debido, falla antes de intentar la inserción.
class SubmitCashPaymentUseCase {
  final PaymentRepository repository;

  const SubmitCashPaymentUseCase(this.repository);

  Future<Result<PaymentRecord, Failure>> call(CashPaymentInput input) {
    if (input.orderId.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El pedido del pago es obligatorio.'),
        ),
      );
    }
    if (input.submittedBy.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La identidad del repartidor es obligatoria.'),
        ),
      );
    }
    return repository.submitCashPayment(input);
  }
}

/// El repartidor registra una transferencia bancaria.
///
/// La referencia NO confirma el pago: el estado nace 'submitted' y solo
/// el comercio puede moverlo a 'paid'.
class SubmitTransferPaymentUseCase {
  final PaymentRepository repository;

  const SubmitTransferPaymentUseCase(this.repository);

  Future<Result<PaymentRecord, Failure>> call(TransferPaymentInput input) {
    if (input.orderId.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El pedido del pago es obligatorio.'),
        ),
      );
    }
    if (input.submittedBy.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La identidad del repartidor es obligatoria.'),
        ),
      );
    }
    if (input.bankName.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure('El banco es obligatorio para transferencias.'),
        ),
      );
    }
    if (input.referenceCode.trim().isEmpty) {
      return Future.value(
        const FailureResult(
          ValidationFailure(
            'El código de referencia es obligatorio para transferencias.',
          ),
        ),
      );
    }
    return repository.submitTransferPayment(input);
  }
}
