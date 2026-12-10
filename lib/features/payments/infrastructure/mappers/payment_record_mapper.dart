// ignore_for_file: use_null_aware_elements
// (la sintaxis ?key: value no está disponible en Dart 3.13 / Flutter 3.47)

import '../../../orders/domain/entities/payment_method.dart';
import '../../../orders/domain/entities/payment_status.dart';
import '../../domain/entities/payment_record.dart';

/// Convierte entre el JSON de Supabase (tabla `payment_records`) y la
/// entidad [PaymentRecord] del dominio.
///
/// Columnas de la tabla:
///   id, order_id, delivery_request_id (nullable), submitted_by,
///   method (payment_method ENUM), amount_cents (integer),
///   change_due_cents (nullable, solo efectivo),
///   bank_name, reference_code, voucher_url (solo transferencia),
///   status (payment_status ENUM),
///   verified_by, verified_at, notes,
///   created_at, updated_at
///
/// Enums SQL (snake_case) → Dart (camelCase):
///   payment_method:  cash | transfer
///   payment_status:  pending | submitted | under_review | paid | rejected | refunded
class PaymentRecordMapper {
  PaymentRecordMapper._();

  static PaymentRecord fromJson(Map<String, dynamic> json) => PaymentRecord(
    id: json['id'] as String,
    orderId: json['order_id'] as String,
    deliveryRequestId: json['delivery_request_id'] as String?,
    submittedBy: json['submitted_by'] as String,
    method: _parsePaymentMethod(json['method'] as String? ?? 'cash'),
    amountCents: json['amount_cents'] as int,
    changeDueCents: json['change_due_cents'] as int?,
    bankName: json['bank_name'] as String?,
    referenceCode: json['reference_code'] as String?,
    voucherUrl: json['voucher_url'] as String?,
    status: _parsePaymentStatus(json['status'] as String? ?? 'submitted'),
    verifiedBy: json['verified_by'] as String?,
    verifiedAt: json['verified_at'] != null
        ? _parseTimestamp(json['verified_at'])
        : null,
    notes: json['notes'] as String?,
    createdAt: _parseTimestamp(json['created_at']),
    updatedAt: json['updated_at'] != null
        ? _parseTimestamp(json['updated_at'])
        : null,
  );

  /// Payload para el INSERT de un pago en efectivo.
  /// No incluye id (lo genera PostgreSQL) ni status (DEFAULT 'submitted').
  /// Tampoco verified_by/verified_at (los fija el comercio al verificar).
  static Map<String, dynamic> cashToInsertJson(CashPaymentInput input) => {
    'order_id': input.orderId,
    if (input.deliveryRequestId != null)
      'delivery_request_id': input.deliveryRequestId,
    'submitted_by': input.submittedBy,
    'method': 'cash',
    'amount_cents': input.amountDueCents,
    'change_due_cents': _safeChangeCents(input.changeDueCents),
    // bank_name, reference_code y voucher_url deben ser NULL para cash
    // (CHECK bank_data_only_for_transfer)
  };

  /// Payload para el INSERT de una transferencia.
  static Map<String, dynamic> transferToInsertJson(
    TransferPaymentInput input,
  ) => {
    'order_id': input.orderId,
    if (input.deliveryRequestId != null)
      'delivery_request_id': input.deliveryRequestId,
    'submitted_by': input.submittedBy,
    'method': 'transfer',
    'amount_cents': input.amountCents,
    // change_due_cents debe ser NULL para transfer (CHECK change_only_for_cash)
    'bank_name': input.bankName.trim(),
    'reference_code': input.referenceCode.trim(),
    if (input.voucherUrl != null) 'voucher_url': input.voucherUrl,
  };

  /// Payload para el UPDATE del comercio: confirmar, rechazar o revisar.
  static Map<String, dynamic> verifyToUpdateJson({
    required String verifiedBy,
    required String statusSql,
    String? notes,
  }) => {
    'status': statusSql,
    'verified_by': verifiedBy,
    'verified_at': DateTime.now().toUtc().toIso8601String(),
    if (notes != null) 'notes': notes,
  };

  static String serializeStatus(PaymentStatus status) => switch (status) {
    PaymentStatus.pending => 'pending',
    PaymentStatus.submitted => 'submitted',
    PaymentStatus.underReview => 'under_review',
    PaymentStatus.paid => 'paid',
    PaymentStatus.rejected => 'rejected',
    PaymentStatus.refunded => 'refunded',
  };

  // ── Parsers ──────────────────────────────────────────────────────────────

  static PaymentMethod _parsePaymentMethod(String raw) => switch (raw) {
    'transfer' => PaymentMethod.transfer,
    _ => PaymentMethod.cash,
  };

  static PaymentStatus _parsePaymentStatus(String raw) => switch (raw) {
    'submitted' => PaymentStatus.submitted,
    'under_review' => PaymentStatus.underReview,
    'paid' => PaymentStatus.paid,
    'rejected' => PaymentStatus.rejected,
    'refunded' => PaymentStatus.refunded,
    _ => PaymentStatus.pending,
  };

  static int _safeChangeCents(int change) => change < 0 ? 0 : change;

  static DateTime _parseTimestamp(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is String) {
      try {
        return DateTime.parse(raw);
      } catch (_) {
        return DateTime.now();
      }
    }
    return DateTime.now();
  }
}
