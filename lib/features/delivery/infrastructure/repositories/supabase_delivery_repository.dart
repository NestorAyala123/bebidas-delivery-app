import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/delivery_offer.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/entities/driver.dart';
import '../../domain/entities/driver_status.dart';
import '../../domain/repositories/delivery_repository.dart';
import '../mappers/delivery_mapper.dart';

/// Implementación de [DeliveryRepository] sobre Supabase.
///
/// ── Restricciones RLS activas ────────────────────────────────────────────
/// delivery_requests:
///   SELECT: cliente ve las suyas; comercio las de su tienda; repartidor
///           ve las pendientes (status=pending_offer) y las que tiene asignadas.
///   INSERT: comercio (propietario de la tienda, via confirm_order_and_dispatch).
///   UPDATE: repartidor asignado → solo estados de ejecución (arrived_at_store,
///           picked_up, on_the_way, delivered).
///
/// delivery_offers:
///   SELECT: repartidor ve las suyas; cliente/comercio ven las de sus solicitudes.
///   INSERT: solo repartidores (driver_id = auth.uid(), role='driver').
///   UPDATE: bloqueado (via accept_delivery_offer RPC).
///
/// ── BLOQUEOS DOCUMENTADOS ────────────────────────────────────────────────
/// 1. getRegisteredDrivers: `profiles` RLS solo permite SELECT del propio perfil.
///    No existe función SQL que exponga la lista de drivers. Devuelve lista vacía.
///
/// 2. getDriverAvailability / setDriverAvailability: no existe columna
///    `driver_status` en `profiles`. El estado se infiere de delivery_requests
///    activas (si el driver tiene una asignada y no terminal, está 'busy').
///    `setDriverAvailability` no tiene soporte SQL; lanza UnsupportedError.
///
/// 3. updateCustomerOffer: no hay RLS UPDATE para clientes en delivery_requests
///    ni RPC dedicado. Lanza UnsupportedError.
///
/// 4. createDeliveryRequest: solo el backend (via confirm_order_and_dispatch_if_needed)
///    puede insertar delivery_requests. Desde Flutter se delega a esa función
///    indirectamente; este método lanza UnsupportedError para uso directo.
class SupabaseDeliveryRepository implements DeliveryRepository {
  final SupabaseClient _client;

  const SupabaseDeliveryRepository(this._client);

  static const _tableRequests = 'delivery_requests';
  static const _tableOffers = 'delivery_offers';

  // ── Lectura de solicitudes ────────────────────────────────────────────────

  @override
  Future<Result<DeliveryRequest, Failure>> getDeliveryRequestById(
    String id,
  ) async {
    try {
      final data = await _client
          .from(_tableRequests)
          .select()
          .eq('id', id)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(
          NotFoundFailure('Solicitud de entrega no encontrada.'),
        );
      }
      return Success(DeliveryMapper.requestFromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryRequest>, Failure>>
  getPendingDeliveryRequests() async {
    // RLS: repartidores ven solicitudes en status = 'pending_offer'.
    try {
      final data = await _client
          .from(_tableRequests)
          .select()
          .eq('status', 'pending_offer')
          .order('created_at', ascending: false);
      return Success(_mapRequestList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<DeliveryRequest?, Failure>> getActiveDeliveryRequestByOrderId(
    String orderId,
  ) async {
    try {
      final data = await _client
          .from(_tableRequests)
          .select()
          .eq('order_id', orderId)
          .not('status', 'in', '(delivered,cancelled)')
          .maybeSingle();
      return Success(
        data == null ? null : DeliveryMapper.requestFromJson(data),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryRequest>, Failure>> getDeliveryRequestsByCustomer(
    String customerId,
  ) async {
    // RLS filtra por customer_id = auth.uid(); el parámetro es redundante.
    try {
      final data = await _client
          .from(_tableRequests)
          .select()
          .order('created_at', ascending: false);
      return Success(_mapRequestList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryRequest>, Failure>> getDeliveryRequestsByStore(
    String storeId,
  ) async {
    try {
      final currentUserId = _client.auth.currentUser?.id;
      var query = _client.from(_tableRequests).select();
      if (currentUserId == null || storeId != currentUserId) {
        query = query.eq('store_id', storeId);
      }
      final data = await query.order('created_at', ascending: false);
      return Success(_mapRequestList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryRequest>, Failure>> getDeliveryRequestsByDriver(
    String driverId,
  ) async {
    // RLS: repartidor ve las que tiene asignadas (assigned_driver_id = auth.uid())
    // y las pendientes (pending_offer). Filtramos por assigned o por offers.
    try {
      final data = await _client
          .from(_tableRequests)
          .select()
          .or('assigned_driver_id.eq.$driverId,status.eq.pending_offer')
          .order('created_at', ascending: false);
      return Success(_mapRequestList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Lectura de ofertas ────────────────────────────────────────────────────

  @override
  Future<Result<DeliveryOffer, Failure>> getDeliveryOfferById(
    String offerId,
  ) async {
    try {
      final data = await _client
          .from(_tableOffers)
          .select()
          .eq('id', offerId)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(NotFoundFailure('Oferta no encontrada.'));
      }
      return Success(DeliveryMapper.offerFromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryOffer>, Failure>> getOffersByDeliveryRequestId(
    String deliveryRequestId,
  ) async {
    try {
      final data = await _client
          .from(_tableOffers)
          .select()
          .eq('delivery_request_id', deliveryRequestId)
          .order('created_at', ascending: false);
      return Success(_mapOfferList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<DeliveryOffer>, Failure>> getOffersByDriverAndRequest({
    required String deliveryRequestId,
    required String driverId,
  }) async {
    try {
      final data = await _client
          .from(_tableOffers)
          .select()
          .eq('delivery_request_id', deliveryRequestId)
          .eq('driver_id', driverId)
          .order('created_at', ascending: false);
      return Success(_mapOfferList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Creación de oferta ────────────────────────────────────────────────────

  @override
  Future<Result<DeliveryOffer, Failure>> createDeliveryOffer(
    DeliveryOffer offer,
  ) async {
    // RLS: solo repartidores (driver_id = auth.uid(), role='driver').
    try {
      final payload = DeliveryMapper.offerToInsertJson(
        deliveryRequestId: offer.deliveryRequestId,
        driverId: offer.driverId,
        driverName: offer.driverName,
        referenceFareCents: offer.referenceFareInCents,
        offeredFareCents: offer.offeredFareInCents,
        comment: offer.comment,
        expiresAt: offer.expiresAt,
      );
      final data = await _client
          .from(_tableOffers)
          .insert(payload)
          .select()
          .single();
      return Success(DeliveryMapper.offerFromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Aceptar oferta (RPC atómica) ──────────────────────────────────────────

  @override
  Future<Result<DeliveryRequest, Failure>> acceptDeliveryOffer({
    required String offerId,
    required String requesterUserId,
    required Role requesterRole,
    DateTime? respondedAt,
  }) async {
    // La RPC `accept_delivery_offer` recibe solo p_offer_id.
    // La autorización (cliente o comercio) la verifica el servidor via auth.uid().
    try {
      final data = await _client.rpc(
        'accept_delivery_offer',
        params: {'p_offer_id': offerId},
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('accept_delivery_offer no devolvió datos.'),
        );
      }
      return Success(
        DeliveryMapper.requestFromJson(data as Map<String, dynamic>),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Rechazar oferta ───────────────────────────────────────────────────────

  @override
  Future<Result<DeliveryOffer, Failure>> rejectDeliveryOffer({
    required String offerId,
    required String requesterUserId,
    required Role requesterRole,
    DateTime? respondedAt,
  }) async {
    try {
      final data = await _client.rpc(
        'reject_delivery_offer',
        params: {'p_offer_id': offerId},
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('reject_delivery_offer no devolvió datos.'),
        );
      }
      return Success(
        DeliveryMapper.offerFromJson(data as Map<String, dynamic>),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Actualizar estado de entrega ──────────────────────────────────────────

  @override
  Future<Result<void, Failure>> updateDeliveryStatus(
    String id,
    DeliveryStatus status,
  ) async {
    if (status == DeliveryStatus.cancelled) {
      final cancelResult = await cancelDeliveryRequest(id);
      return cancelResult.isSuccess
          ? const Success(null)
          : FailureResult(cancelResult.failureOrNull!);
    }

    // RLS: repartidor asignado puede actualizar a arrived_at_store, picked_up,
    // on_the_way, delivered. El WITH CHECK de la política lo valida.
    const allowedOperational = {
      DeliveryStatus.arrivedAtStore,
      DeliveryStatus.pickedUp,
      DeliveryStatus.onTheWay,
      DeliveryStatus.delivered,
    };
    if (!allowedOperational.contains(status)) {
      return FailureResult(
        BusinessRuleFailure(
          'La transición a ${status.name} no está permitida por RLS desde el repartidor.',
        ),
      );
    }

    try {
      if (status == DeliveryStatus.delivered) {
        final reqRow = await _client
            .from(_tableRequests)
            .select('order_id')
            .eq('id', id)
            .maybeSingle();
        final orderId = reqRow?['order_id'] as String?;
        if (orderId == null) {
          return const FailureResult(
            NotFoundFailure('Solicitud de entrega no encontrada.'),
          );
        }
        // Finalización atómica (00012): update_order_status completa el pedido,
        // marca delivery_requests como delivered y libera al repartidor en una
        // única transacción PostgreSQL.
        await _client.rpc(
          'update_order_status',
          params: {'p_order_id': orderId, 'p_status': 'delivered'},
        );
      } else {
        final updated = await _client
            .from(_tableRequests)
            .update(DeliveryMapper.requestToStatusJson(status))
            .eq('id', id)
            .select('order_id')
            .maybeSingle();
        if (status == DeliveryStatus.onTheWay) {
          final orderId = updated?['order_id'] as String?;
          if (orderId != null) {
            await _client.rpc(
              'update_order_status',
              params: {'p_order_id': orderId, 'p_status': 'in_delivery'},
            );
          }
        }
      }
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> updateStatus(String id, String status) async {
    // Variante genérica del contrato (string raw).
    try {
      await _client
          .from(_tableRequests)
          .update({'status': status})
          .eq('id', id);
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Driver status (inferido) ──────────────────────────────────────────────

  @override
  Future<Result<DriverStatus, Failure>> getDriverAvailability(
    String driverId,
  ) async {
    try {
      final currentUserId = _client.auth.currentUser?.id;
      if (currentUserId == driverId) {
        final profile = await _client
            .from('profiles')
            .select('driver_status')
            .eq('id', driverId)
            .maybeSingle();
        if (profile != null && profile['driver_status'] != null) {
          return Success(
            DeliveryMapper.parseDriverStatus(
              profile['driver_status'] as String,
            ),
          );
        }
      }

      final data = await _client
          .from(_tableRequests)
          .select('id')
          .eq('assigned_driver_id', driverId)
          .not('status', 'in', '(delivered,cancelled)')
          .maybeSingle();
      final status = data != null ? DriverStatus.busy : DriverStatus.available;
      return Success(status);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> setDriverAvailability(
    String driverId,
    DriverStatus status,
  ) async {
    try {
      await _client.rpc(
        'set_driver_availability',
        params: {'p_status': status.name},
      );
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Operaciones con soporte RPC (migración 00011) ─────────────────────────

  @override
  Future<Result<DeliveryRequest, Failure>> createDeliveryRequest(
    DeliveryRequest request,
  ) async {
    // Solo el backend (confirm_order_and_dispatch_if_needed) puede insertar
    // delivery_requests. No existe RPC pública para creación directa.
    return const FailureResult(
      BusinessRuleFailure(
        'Las solicitudes de entrega se crean automáticamente al confirmar el '
        'pedido. No se pueden crear directamente desde el cliente Flutter.',
      ),
    );
  }

  @override
  Future<Result<DeliveryRequest, Failure>> updateCustomerOffer({
    required String deliveryRequestId,
    required double newOffer,
  }) async {
    try {
      final data = await _client.rpc(
        'update_customer_offer',
        params: {
          'p_delivery_request_id': deliveryRequestId,
          'p_offer': newOffer,
        },
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('update_customer_offer no devolvió datos.'),
        );
      }
      return Success(
        DeliveryMapper.requestFromJson(data as Map<String, dynamic>),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Driver>, Failure>> getRegisteredDrivers() async {
    try {
      final data = await _client.rpc('get_registered_drivers');
      final rows = (data as List<dynamic>?) ?? const [];
      return Success(
        rows
            .map(
              (row) =>
                  DeliveryMapper.driverFromRpcJson(row as Map<String, dynamic>),
            )
            .toList(growable: false),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  /// Cancela una solicitud de entrega activa mediante `cancel_delivery_request`.
  Future<Result<DeliveryRequest, Failure>> cancelDeliveryRequest(
    String deliveryRequestId,
  ) async {
    try {
      final data = await _client.rpc(
        'cancel_delivery_request',
        params: {'p_delivery_request_id': deliveryRequestId},
      );
      if (data == null) {
        return const FailureResult(
          ServerFailure('cancel_delivery_request no devolvió datos.'),
        );
      }
      return Success(
        DeliveryMapper.requestFromJson(data as Map<String, dynamic>),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  /// Marca como expiradas las ofertas vencidas mediante `expire_overdue_delivery_offers`.
  Future<Result<int, Failure>> expireOverdueDeliveryOffers({
    String? deliveryRequestId,
  }) async {
    try {
      final data = await _client.rpc(
        'expire_overdue_delivery_offers',
        params: deliveryRequestId == null
            ? const <String, dynamic>{}
            : {'p_delivery_request_id': deliveryRequestId},
      );
      return Success((data as num?)?.toInt() ?? 0);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Privados ──────────────────────────────────────────────────────────────

  List<DeliveryRequest> _mapRequestList(List<dynamic> data) => data
      .map((row) => DeliveryMapper.requestFromJson(row as Map<String, dynamic>))
      .toList(growable: false);

  List<DeliveryOffer> _mapOfferList(List<dynamic> data) => data
      .map((row) => DeliveryMapper.offerFromJson(row as Map<String, dynamic>))
      .toList(growable: false);

  Failure _mapError(PostgrestException e) => switch (e.code) {
    'PGRST116' => const NotFoundFailure('Recurso no encontrado.'),
    '42501' => const UnauthorizedFailure(
      'No tienes permiso para esta operación.',
    ),
    '23505' => const BusinessRuleFailure('Registro duplicado.'),
    '23514' => ValidationFailure(
      'Los datos no cumplen las restricciones: ${e.message}',
    ),
    _ => ServerFailure(e.message),
  };

  Failure _mapRpcError(PostgrestException e) => DeliveryMapper.mapRpcError(e);
}
