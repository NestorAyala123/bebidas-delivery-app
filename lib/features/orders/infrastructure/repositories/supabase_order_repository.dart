import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_status.dart';
import '../../domain/repositories/order_repository.dart';
import '../mappers/order_mapper.dart';

/// Implementación de [OrderRepository] sobre Supabase.
///
/// ── Creación de pedidos ───────────────────────────────────────────────────
///   EXCLUSIVAMENTE via la RPC `public.create_order_with_items` (00008 v7).
///   No existe fallback a inserciones secuenciales: la RPC inserta el
///   pedido, su historial inicial y todos sus ítems en una transacción,
///   y calcula TODOS los importes en el servidor leyendo `products`
///   (precios RN04, depósitos RN05, tarifa de envío). El cliente solo
///   envía `product_id` + `quantity` por ítem.
///
/// ── Restricciones RLS activas ────────────────────────────────────────────
///   SELECT: cliente ve los suyos; comercio ve los de su tienda; repartidor
///           ve los que tiene asignados.
///   UPDATE (orders): BLOQUEADO por `USING(false)` — solo via RPC
///           `update_order_status`.
///
/// ── Actualizaciones de estado ─────────────────────────────────────────────
///   Se llaman via el RPC `update_order_status(p_order_id, p_status)`.
///   La función valida la autorización por rol (comercio / cliente /
///   repartidor) y registra el historial automáticamente.
///
/// ── customer_id ───────────────────────────────────────────────────────────
///   El repositorio nunca confía en el `customerId` recibido desde la capa
///   de aplicación: la RPC deriva la identidad de `auth.uid()`.
class SupabaseOrderRepository implements OrderRepository {
  final SupabaseClient _client;

  const SupabaseOrderRepository(this._client);

  static const _tableOrders = 'orders';
  static const _selectFull = '*, order_items(*), order_status_history(*)';

  // ── Lectura ───────────────────────────────────────────────────────────────

  @override
  Future<Result<Order, Failure>> getOrderById(String orderId) async {
    try {
      final data = await _client
          .from(_tableOrders)
          .select(_selectFull)
          .eq('id', orderId)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
      }
      return Success(OrderMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Order>, Failure>> getOrdersByCustomer(
    String customerId,
  ) async {
    try {
      final data = await _client
          .from(_tableOrders)
          .select(_selectFull)
          .order('created_at', ascending: false);
      // RLS filtra ya por customer_id = auth.uid(); el parámetro es redundante
      // pero se conserva para mantener la firma del contrato.
      return Success(_mapList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Order>, Failure>> getOrdersByStore(String storeId) async {
    try {
      final data = await _client
          .from(_tableOrders)
          .select(_selectFull)
          .eq('store_id', storeId)
          .order('created_at', ascending: false);
      return Success(_mapList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Creación: EXCLUSIVAMENTE via RPC atómica ═════════════════════════════

  @override
  Future<Result<Order, Failure>> createOrder(
    Order order, {
    int returnedContainers = 0,
    double? deliveryDistanceKm,
  }) async {
    // Pre-validaciones locales (mensajes claros sin gastar una llamada):
    // la RPC v7 rechaza ambos casos con P0018/P0014.
    if (order.paymentMethod == null) {
      return const FailureResult(
        ValidationFailure(
          'El método de pago es obligatorio (efectivo o transferencia).',
        ),
      );
    }
    if (!order.isPickup && deliveryDistanceKm == null) {
      return const FailureResult(
        ValidationFailure(
          'La distancia de entrega es obligatoria para modalidades con envío.',
        ),
      );
    }

    try {
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: returnedContainers,
        deliveryDistanceKm: deliveryDistanceKm,
      );
      final data = await _client.rpc(
        'create_order_with_items',
        params: payload,
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('La RPC create_order_with_items no devolvió datos.'),
        );
      }
      return Success(OrderMapper.fromJson(data as Map<String, dynamic>));
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Actualizaciones de estado via RPC ────────────────────────────────────

  @override
  Future<Result<Order, Failure>> confirmOrder({
    required String orderId,
    required String storeId,
  }) async {
    try {
      final data = await _client.rpc(
        'confirm_order_and_dispatch_if_needed',
        params: OrderMapper.toConfirmDispatchRpcPayload(orderId),
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure(
            'confirm_order_and_dispatch_if_needed no devolvió datos.',
          ),
        );
      }
      final confirmedId = (data as Map<String, dynamic>)['id'] as String;
      return await getOrderById(confirmedId);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<Order, Failure>> rejectOrder({
    required String orderId,
    required String storeId,
    required String reason,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      return const FailureResult(
        ValidationFailure('El motivo de rechazo es obligatorio.'),
      );
    }
    return _callUpdateStatus(
      orderId,
      OrderStatus.rejected,
      rejectionReason: trimmedReason,
    );
  }

  @override
  Future<Result<Order, Failure>> updateOrderStatus({
    required String orderId,
    required String storeId,
    required OrderStatus status,
  }) {
    if (status == OrderStatus.confirmed) {
      return confirmOrder(orderId: orderId, storeId: storeId);
    }
    return _callUpdateStatus(orderId, status);
  }

  @override
  Future<Result<Order, Failure>> cancelOrder({
    required String orderId,
    required String customerId,
  }) => _callUpdateStatus(orderId, OrderStatus.cancelled);

  @override
  Future<Result<Order, Failure>> changeDeliveryMethodAfterNoDrivers({
    required String orderId,
    required String customerId,
    required OrderDeliveryMethod deliveryMethod,
  }) async {
    // La política RLS bloquea el UPDATE directo de orders: cambiar la
    // modalidad tras no-drivers requiere la RPC change_delivery_method
    // (pendiente, migración futura).
    return const FailureResult(
      BusinessRuleFailure(
        'Cambiar la modalidad de entrega requiere la función RPC '
        'change_delivery_method (pendiente de migración).',
      ),
    );
  }

  // ── Privados ──────────────────────────────────────────────────────────────

  Future<Result<Order, Failure>> _callUpdateStatus(
    String orderId,
    OrderStatus status, {
    String? rejectionReason,
  }) async {
    try {
      final data = await _client.rpc(
        'update_order_status',
        params: OrderMapper.toStatusRpcPayload(
          orderId,
          status,
          rejectionReason: rejectionReason,
        ),
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('update_order_status no devolvió datos.'),
        );
      }
      final orderId2 = (data as Map<String, dynamic>)['id'] as String;
      return await getOrderById(orderId2);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  List<Order> _mapList(List<dynamic> data) => data
      .map((row) => OrderMapper.fromJson(row as Map<String, dynamic>))
      .toList(growable: false);

  Failure _mapError(PostgrestException e) => switch (e.code) {
    'PGRST116' => const NotFoundFailure('Pedido no encontrado.'),
    '42501' => const UnauthorizedFailure(
      'No tienes permiso para esta operación.',
    ),
    '23505' => const BusinessRuleFailure('Pedido duplicado.'),
    '23514' => ValidationFailure(
      'Los datos del pedido no son válidos: ${e.message}',
    ),
    _ => ServerFailure(e.message),
  };

  Failure _mapRpcError(PostgrestException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('unauthenticated')) {
      return const UnauthorizedFailure('Se requiere autenticación.');
    }
    if (msg.contains('unauthorized')) {
      return UnauthorizedFailure(e.message);
    }
    if (msg.contains('order_not_found')) {
      return const NotFoundFailure('Pedido no encontrado.');
    }
    if (msg.contains('invalid_total') ||
        msg.contains('invalid_order') ||
        msg.contains('invalid_payment') ||
        msg.contains('invalid_distance') ||
        msg.contains('invalid_address') ||
        msg.contains('invalid_delivery') ||
        msg.contains('missing_rejection_reason')) {
      return ValidationFailure(e.message);
    }
    if (msg.contains('invalid_transition') ||
        msg.contains('duplicate_delivery_request') ||
        msg.contains('use_confirm_dispatch') ||
        msg.contains('delivery_request_required')) {
      return BusinessRuleFailure(e.message);
    }
    if (msg.contains('forbidden') ||
        msg.contains('store_not_found') ||
        msg.contains('underage') ||
        msg.contains('age_required') ||
        msg.contains('inactive_account') ||
        msg.contains('profile_not_found')) {
      return UnauthorizedFailure(e.message);
    }
    if (msg.contains('product_not_found') ||
        msg.contains('product_store') ||
        msg.contains('product_unavailable') ||
        msg.contains('corrupt_price')) {
      return BusinessRuleFailure(e.message);
    }
    if (msg.contains('total_overflow')) {
      return BusinessRuleFailure(e.message);
    }
    return ServerFailure(e.message);
  }
}
