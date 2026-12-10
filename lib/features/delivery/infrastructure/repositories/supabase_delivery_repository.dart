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
      final data = await _client
          .from(_tableRequests)
          .select()
          .eq('store_id', storeId)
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
    // No existe RPC para rechazar una oferta individual desde el cliente/comercio.
    // accept_delivery_offer descarta automáticamente las demás ofertas al aceptar.
    // Rechazo explícito no tiene soporte SQL en las migraciones actuales.
    return const FailureResult(
      BusinessRuleFailure(
        'El rechazo explícito de una oferta no tiene soporte en el backend actual. '
        'Las ofertas no aceptadas se descartan automáticamente al aceptar otra.',
      ),
    );
  }

  // ── Actualizar estado de entrega ──────────────────────────────────────────

  @override
  Future<Result<void, Failure>> updateDeliveryStatus(
    String id,
    DeliveryStatus status,
  ) async {
    // RLS: repartidor asignado puede actualizar a arrived_at_store, picked_up,
    // on_the_way, delivered. El WITH CHECK de la política lo valida.
    try {
      await _client
          .from(_tableRequests)
          .update(DeliveryMapper.requestToStatusJson(status))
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
    // BLOQUEO: no hay columna driver_status en profiles.
    // Se infiere: si el driver tiene una delivery_request activa asignada,
    // está 'busy'; si no, se asume 'available' (no hay forma de saber si
    // está offline sin esa columna).
    try {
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
    // BLOQUEO: no existe columna driver_status en profiles ni RPC para cambiarlo.
    // El estado se infiere de las solicitudes activas; no es escriturable.
    return const FailureResult(
      BusinessRuleFailure(
        'La disponibilidad del repartidor se infiere de sus solicitudes activas '
        'y no puede establecerse directamente. Requiere migración SQL futura.',
      ),
    );
  }

  // ── Operaciones sin soporte SQL ───────────────────────────────────────────

  @override
  Future<Result<DeliveryRequest, Failure>> createDeliveryRequest(
    DeliveryRequest request,
  ) async {
    // BLOQUEO: solo el backend (confirm_order_and_dispatch_if_needed) puede
    // insertar delivery_requests. No existe RPC pública para esto.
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
    // BLOQUEO: no hay RPC ni política RLS UPDATE para que un cliente modifique
    // el campo initial_customer_offer de delivery_requests.
    return const FailureResult(
      BusinessRuleFailure(
        'La actualización de la oferta del cliente no tiene soporte en el '
        'backend actual. Requiere una función SQL dedicada.',
      ),
    );
  }

  @override
  Future<Result<List<Driver>, Failure>> getRegisteredDrivers() async {
    // BLOQUEO: profiles RLS solo permite SELECT del propio perfil.
    // No existe función SQL que exponga la lista de repartidores a otros roles.
    return const Success([]);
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

  Failure _mapRpcError(PostgrestException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('unauthenticated')) {
      return const UnauthorizedFailure('Se requiere autenticación.');
    }
    if (msg.contains('unauthorized')) {
      return UnauthorizedFailure(e.message);
    }
    if (msg.contains('offer_not_found') || msg.contains('request_not_found')) {
      return NotFoundFailure(e.message);
    }
    if (msg.contains('already_assigned')) {
      return BusinessRuleFailure(e.message);
    }
    if (msg.contains('offer_not_pending') || msg.contains('invalid_request')) {
      return BusinessRuleFailure(e.message);
    }
    return ServerFailure(e.message);
  }
}
