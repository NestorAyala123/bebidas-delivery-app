import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/payment_record.dart';
import '../../domain/repositories/payment_repository.dart';
import '../mappers/payment_record_mapper.dart';

/// Implementación de [PaymentRepository] sobre la tabla `payment_records`.
///
/// ── Restricciones RLS activas ────────────────────────────────────────────
/// INSERT: solo repartidores (role='driver', submitted_by=auth.uid(),
///         y assigned_driver_id de la delivery_request = auth.uid()).
/// SELECT: cliente (sus pedidos), comercio (su tienda), repartidor (sus registros).
/// UPDATE: solo el dueño de la tienda del pedido. WITH CHECK exige
///         status IN ('under_review', 'paid', 'rejected'). USING excluye
///         filas ya 'paid'. El repartidor NUNCA puede actualizar.
///
/// ── Reglas de negocio respetadas ──────────────────────────────────────────
///   - El repartidor solo crea; el comercio solo verifica.
///   - La referencia de transferencia NO confirma el pago: nace 'submitted'.
///   - El vuelto solo aplica a efectivo (CHECK change_only_for_cash).
///   - Los datos bancarios solo a transferencia (CHECK bank_data_only_for_transfer).
///   - Un solo registro por pedido (UNIQUE order_id).
///
/// ── Operación bloqueada por el esquema ────────────────────────────────────
///   - refunded: no hay RPC ni flujo de devolución real en esta versión.
///     No se implementa; requiere una operación backend adicional.
class SupabasePaymentRepository implements PaymentRepository {
  final SupabaseClient _client;

  const SupabasePaymentRepository(this._client);

  static const _table = 'payment_records';

  // ── Registro por el repartidor ────────────────────────────────────────────

  @override
  Future<Result<PaymentRecord, Failure>> submitCashPayment(
    CashPaymentInput input,
  ) async {
    try {
      // Pre-validación local: el vuelto no puede ser negativo
      // (si recibió menos de lo debido, error antes de gastar la llamada).
      if (input.amountReceivedCents < input.amountDueCents) {
        return FailureResult(
          ValidationFailure(
            'El cliente entregó ${(input.amountReceivedCents / 100).toStringAsFixed(2)} '
            'pero debía pagar ${(input.amountDueCents / 100).toStringAsFixed(2)}.',
          ),
        );
      }

      final payload = PaymentRecordMapper.cashToInsertJson(input);
      final data = await _client.from(_table).insert(payload).select().single();
      return Success(PaymentRecordMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<PaymentRecord, Failure>> submitTransferPayment(
    TransferPaymentInput input,
  ) async {
    try {
      final payload = PaymentRecordMapper.transferToInsertJson(input);
      final data = await _client.from(_table).insert(payload).select().single();
      // El estado nace en 'submitted': la referencia de transferencia NO
      // confirma el pago. Solo el comercio puede mover a 'paid'.
      return Success(PaymentRecordMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Lectura ──────────────────────────────────────────────────────────────

  @override
  Future<Result<PaymentRecord?, Failure>> getPaymentByOrderId(
    String orderId,
  ) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('order_id', orderId)
          .maybeSingle();
      // NULL si no hay registro o si RLS lo filtra (usuario sin acceso).
      return Success(data == null ? null : PaymentRecordMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Verificación por el comercio ────────────────────────────────────────

  @override
  Future<Result<PaymentRecord, Failure>> confirmPayment({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) => _updateByStore(
    paymentId: paymentId,
    verifiedBy: verifiedBy,
    statusSql: 'paid',
    notes: notes,
  );

  @override
  Future<Result<PaymentRecord, Failure>> rejectPayment({
    required String paymentId,
    required String verifiedBy,
    required String reason,
  }) => _updateByStore(
    paymentId: paymentId,
    verifiedBy: verifiedBy,
    statusSql: 'rejected',
    notes: reason,
  );

  @override
  Future<Result<PaymentRecord, Failure>> markUnderReview({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) => _updateByStore(
    paymentId: paymentId,
    verifiedBy: verifiedBy,
    statusSql: 'under_review',
    notes: notes,
  );

  // ── Privados ──────────────────────────────────────────────────────────────

  /// Ejecuta el UPDATE de verificación. La RLS "comercio verifica" valida
  /// que el llamante es el dueño de la tienda del pedido; si no lo es,
  /// el UPDATE devuelve 0 filas y la relectura falla con NotFound.
  Future<Result<PaymentRecord, Failure>> _updateByStore({
    required String paymentId,
    required String verifiedBy,
    required String statusSql,
    String? notes,
  }) async {
    try {
      final payload = PaymentRecordMapper.verifyToUpdateJson(
        verifiedBy: verifiedBy,
        statusSql: statusSql,
        notes: notes,
      );
      final data = await _client
          .from(_table)
          .update(payload)
          .eq('id', paymentId)
          .select()
          .single();
      return Success(PaymentRecordMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  Failure _mapError(PostgrestException e) {
    final code = e.code;
    final msg = e.message.toLowerCase();
    // 0 filas afectadas: RLS filtró (usuario sin permiso sobre el registro)
    if (code == 'PGRST116') {
      return const UnauthorizedFailure(
        'No tienes permiso para verificar este pago o no existe.',
      );
    }
    if (code == '42501') {
      return const UnauthorizedFailure(
        'Solo el comercio puede verificar pagos.',
      );
    }
    if (code == '23505') {
      return const BusinessRuleFailure(
        'Ya existe un registro de pago para este pedido.',
      );
    }
    if (code == '23514') {
      // CHECK violado: vuelto en transferencia, banco en efectivo, etc.
      return ValidationFailure(
        'Los datos del pago no cumplen las restricciones: ${e.message}',
      );
    }
    if (msg.contains('duplicate')) {
      return const BusinessRuleFailure(
        'Ya existe un registro de pago para este pedido.',
      );
    }
    return ServerFailure(e.message);
  }
}
