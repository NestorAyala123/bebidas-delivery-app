import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../entities/payment_record.dart';

/// Contrato de persistencia del módulo de pagos contra entrega.
///
/// Flujo soportado por el esquema actual:
///   - El repartidor registra el pago (efectivo o transferencia).
///   - El comercio verifica: confirma (paid), rechaza (rejected) o
///     deja en revisión (underReview).
///
/// Flujo NO soportado por el esquema (bloqueos):
///   - El cliente no puede registrar pagos (RLS lo impide).
///   - El repartidor no puede confirmar pagos (RLS: solo comercio).
///   - Refunded requiere una operación real de devolución que no existe
///     en esta versión.
abstract class PaymentRepository {
  /// El repartidor registra un pago en efectivo.
  /// El servidor valida que sea el repartidor asignado a la entrega.
  Future<Result<PaymentRecord, Failure>> submitCashPayment(
    CashPaymentInput input,
  );

  /// El repartidor registra un pago por transferencia bancaria.
  /// El servidor valida que sea el repartidor asignado.
  /// La referencia de transferencia NO confirma el pago: el estado nace
  /// en 'submitted' y solo el comercio puede moverlo a 'paid'.
  Future<Result<PaymentRecord, Failure>> submitTransferPayment(
    TransferPaymentInput input,
  );

  /// Consulta el registro de pago de un pedido.
  /// RLS: cliente (su pedido), comercio (su tienda) o repartidor (su registro).
  Future<Result<PaymentRecord?, Failure>> getPaymentByOrderId(String orderId);

  /// El comercio marca el pago como confirmado.
  /// RLS: solo el dueño de la tienda del pedido puede hacerlo.
  Future<Result<PaymentRecord, Failure>> confirmPayment({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  });

  /// El comercio rechaza el pago (comprobante inválido o no verificable).
  /// RLS: solo el dueño de la tienda del pedido.
  Future<Result<PaymentRecord, Failure>> rejectPayment({
    required String paymentId,
    required String verifiedBy,
    required String reason,
  });

  /// El comercio marca el pago como en revisión.
  /// RLS: solo el dueño de la tienda del pedido.
  Future<Result<PaymentRecord, Failure>> markUnderReview({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  });
}
