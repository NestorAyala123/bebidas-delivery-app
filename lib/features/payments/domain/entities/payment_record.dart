import '../../../orders/domain/entities/payment_method.dart';
import '../../../orders/domain/entities/payment_status.dart';

/// Registro de un pago contra entrega.
///
/// Flujo (misión ETAPA D):
///   1. El repartidor registra el pago al recibir el dinero del cliente:
///      efectivo (con vuelto) o transferencia (con banco, referencia y
///      comprobante opcional).
///   2. El comercio revisa el registro y lo confirma (paid), rechaza
///      (rejected) o lo deja en revisión (underReview).
///
/// Seguridad:
///   - El repartidor solo puede crear el registro; no puede confirmar.
///   - Solo el comercio puede mover el estado a paid/rejected.
///   - El estado born 'submitted'; el servidor valida que no se registre
///     dos veces (UNIQUE order_id en payment_records).
///
/// 100% Dart puro, sin dependencias de Flutter ni Supabase.
class PaymentRecord {
  final String id;
  final String orderId;
  final String? deliveryRequestId;

  /// UUID del repartidor que registró el pago.
  final String submittedBy;

  /// Método de pago: efectivo o transferencia.
  final PaymentMethod method;

  /// Importe registrado en centavos enteros (ej. 1999 = $19.99).
  final int amountCents;

  /// Vuelto en centavos. Solo para efectivo.
  final int? changeDueCents;

  /// Banco del que provino la transferencia. Solo para transferencia.
  final String? bankName;

  /// Código o número de referencia de la transferencia.
  final String? referenceCode;

  /// URL del comprobante (Supabase Storage). Solo para transferencia.
  final String? voucherUrl;

  /// Estado actual del pago.
  final PaymentStatus status;

  /// UUID del comercio que verificó. Solo cuando status es paid/rejected.
  final String? verifiedBy;

  /// Momento de la verificación.
  final DateTime? verifiedAt;

  /// Notas del comercio sobre la verificación.
  final String? notes;

  final DateTime createdAt;
  final DateTime? updatedAt;

  const PaymentRecord({
    required this.id,
    required this.orderId,
    this.deliveryRequestId,
    required this.submittedBy,
    required this.method,
    required this.amountCents,
    this.changeDueCents,
    this.bankName,
    this.referenceCode,
    this.voucherUrl,
    required this.status,
    this.verifiedBy,
    this.verifiedAt,
    this.notes,
    required this.createdAt,
    this.updatedAt,
  });

  bool get isCash => method.isCash;
  bool get isTransfer => method.isTransfer;
  bool get isPending => status.isPending;
  bool get isSubmitted => status.isSubmitted;
  bool get isPaid => status.isPaid;
  bool get isRejected => status.isRejected;
  bool get isResolved => status.isResolved;

  /// Indica si el repartidor puede modificar este registro.
  /// Solo mientras está en 'submitted' (el comercio aún no lo tocó).
  bool get isEditableByDriver => status == PaymentStatus.submitted;

  /// Importe en unidades monetarias (para presentación).
  double get amount => amountCents / 100.0;

  /// Vuelto en unidades monetarias.
  double? get changeDue =>
      changeDueCents == null ? null : changeDueCents! / 100.0;
}

/// Input que el repartidor envía al registrar un pago en efectivo.
class CashPaymentInput {
  final String orderId;
  final String? deliveryRequestId;
  final String submittedBy;

  /// Importe total que el repartidor debía cobrar (centavos).
  final int amountDueCents;

  /// Importe que el cliente entregó en efectivo (centavos).
  final int amountReceivedCents;

  const CashPaymentInput({
    required this.orderId,
    this.deliveryRequestId,
    required this.submittedBy,
    required this.amountDueCents,
    required this.amountReceivedCents,
  }) : assert(amountDueCents > 0, 'El importe a cobrar debe ser mayor que 0'),
       assert(
         amountReceivedCents > 0,
         'El importe recibido debe ser mayor que 0',
       );

  /// Vuelto calculado (puede ser 0 si recibió exacto).
  /// Lanza [ArgumentError] si el cliente entregó menos de lo debido.
  int get changeDueCents {
    final diff = amountReceivedCents - amountDueCents;
    if (diff < 0) {
      throw ArgumentError(
        'El cliente entregó ${(amountReceivedCents / 100).toStringAsFixed(2)} '
        'pero debía pagar ${(amountDueCents / 100).toStringAsFixed(2)}.',
      );
    }
    return diff;
  }
}

/// Input que el repartidor envía al registrar una transferencia.
class TransferPaymentInput {
  final String orderId;
  final String? deliveryRequestId;
  final String submittedBy;

  /// Importe total que el repartidor debía cobrar (centavos).
  final int amountCents;

  /// Nombre del banco desde el que se transfirió.
  final String bankName;

  /// Código o número de referencia de la transferencia.
  final String referenceCode;

  /// URL del comprobante (opcional; se sube a Supabase Storage).
  final String? voucherUrl;

  const TransferPaymentInput({
    required this.orderId,
    this.deliveryRequestId,
    required this.submittedBy,
    required this.amountCents,
    required this.bankName,
    required this.referenceCode,
    this.voucherUrl,
  });
}
