import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../delivery/domain/entities/delivery_request.dart';
import '../../../delivery/domain/entities/delivery_status.dart';
import '../../../delivery/infrastructure/mappers/delivery_mapper.dart';
import '../../domain/entities/delivery_negotiation.dart';
import '../../domain/entities/delivery_negotiation_event.dart';
import '../../domain/entities/delivery_offer.dart';
import '../../domain/entities/delivery_rating.dart';
import '../../domain/repositories/delivery_negotiation_repository.dart';

/// Implementación de [DeliveryNegotiationRepository] respaldada por Supabase.
///
/// Utiliza exclusivamente tablas y RPCs existentes en las migraciones 00001–00010:
/// - Lectura de `delivery_requests`, `delivery_offers` y `ratings`.
/// - `accept_delivery_offer` (00002) para selección atómica de ofertas.
/// - `INSERT` en `delivery_offers` (repartidor), `UPDATE` de estado operativo
///   en `delivery_requests` (repartidor asignado) e `INSERT` en `ratings`
///   (cliente tras entrega completada).
///
/// Operaciones que requieren la migración propuesta 00011 (rechazo individual
/// de oferta, actualización de oferta del cliente y cancelación de solicitud)
/// devuelven [BusinessRuleFailure] explícito sin mutar tablas prohibidas por RLS.
class SupabaseDeliveryNegotiationRepository
    implements DeliveryNegotiationRepository {
  final SupabaseClient _client;

  const SupabaseDeliveryNegotiationRepository(this._client);

  static const _tableRequests = 'delivery_requests';
  static const _tableOffers = 'delivery_offers';
  static const _tableRatings = 'ratings';

  @override
  Future<Result<DeliveryNegotiation, Failure>> getNegotiation(
    String negotiationId,
  ) async {
    try {
      final reqRow = await _client
          .from(_tableRequests)
          .select()
          .eq('id', negotiationId)
          .maybeSingle();
      if (reqRow == null) {
        return const FailureResult(
          NotFoundFailure('La negociación de entrega indicada no existe'),
        );
      }

      final offerRows = await _client
          .from(_tableOffers)
          .select()
          .eq('delivery_request_id', negotiationId)
          .order('created_at', ascending: true);

      final ratingRow = await _client
          .from(_tableRatings)
          .select()
          .eq('delivery_request_id', negotiationId)
          .maybeSingle();

      return Success(
        _assembleNegotiation(
          reqRow: reqRow,
          offerRows: (offerRows as List).cast<Map<String, dynamic>>(),
          ratingRow: ratingRow,
        ),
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
  Future<Result<List<DeliveryNegotiation>, Failure>> getHistory(
    String customerId,
  ) async {
    try {
      final reqRows = await _client
          .from(_tableRequests)
          .select()
          .eq('customer_id', customerId)
          .order('created_at', ascending: false);

      final requests = (reqRows as List).cast<Map<String, dynamic>>();
      if (requests.isEmpty) {
        return const Success([]);
      }

      final requestIds = requests.map((r) => r['id'] as String).toList();

      final offerRows = await _client
          .from(_tableOffers)
          .select()
          .inFilter('delivery_request_id', requestIds)
          .order('created_at', ascending: true);

      final ratingRows = await _client
          .from(_tableRatings)
          .select()
          .inFilter('delivery_request_id', requestIds);

      final offersByRequest = <String, List<Map<String, dynamic>>>{};
      for (final row in (offerRows as List).cast<Map<String, dynamic>>()) {
        final reqId = row['delivery_request_id'] as String;
        offersByRequest.putIfAbsent(reqId, () => []).add(row);
      }

      final ratingByRequest = <String, Map<String, dynamic>>{};
      for (final row in (ratingRows as List).cast<Map<String, dynamic>>()) {
        final reqId = row['delivery_request_id'] as String;
        ratingByRequest[reqId] = row;
      }

      final negotiations = requests
          .map(
            (reqRow) => _assembleNegotiation(
              reqRow: reqRow,
              offerRows: offersByRequest[reqRow['id'] as String] ?? const [],
              ratingRow: ratingByRequest[reqRow['id'] as String],
            ),
          )
          .toList(growable: false);

      return Success(List.unmodifiable(negotiations));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<DeliveryNegotiation, Failure>> selectOffer({
    required String negotiationId,
    required String offerId,
  }) async {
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
      return await getNegotiation(negotiationId);
    } on PostgrestException catch (e) {
      return FailureResult(_mapRpcError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<DeliveryNegotiation, Failure>> saveNegotiation(
    DeliveryNegotiation negotiation,
  ) async {
    final currentResult = await getNegotiation(negotiation.id);
    if (currentResult.isFailure) {
      return currentResult;
    }
    final current = currentResult.dataOrNull!;

    try {
      // 1. Actualizar propuesta inicial del cliente vía RPC (migración 00011).
      if (negotiation.request.initialCustomerOffer !=
              current.request.initialCustomerOffer &&
          negotiation.request.initialCustomerOffer != null) {
        await _client.rpc(
          'update_customer_offer',
          params: {
            'p_delivery_request_id': negotiation.id,
            'p_offer': negotiation.request.initialCustomerOffer,
          },
        );
      }

      // 2. Cancelar solicitud de entrega vía RPC (migración 00011).
      if (negotiation.status == DeliveryStatus.cancelled &&
          current.status != DeliveryStatus.cancelled) {
        await _client.rpc(
          'cancel_delivery_request',
          params: {'p_delivery_request_id': negotiation.id},
        );
        return await getNegotiation(negotiation.id);
      }

      // 3. Rechazar ofertas que pasaron de pending a rejected vía RPC (00011).
      final currentOffersById = {for (final o in current.offers) o.id: o};
      for (final offer in negotiation.offers) {
        final previous = currentOffersById[offer.id];
        if (previous != null &&
            previous.status == DeliveryOfferStatus.pending &&
            offer.status == DeliveryOfferStatus.rejected) {
          await _client.rpc(
            'reject_delivery_offer',
            params: {'p_offer_id': offer.id},
          );
        }
      }

      // 2. Insertar nuevas ofertas pendientes enviadas por repartidores.
      final existingOfferIds = current.offers.map((o) => o.id).toSet();
      final newOffers = negotiation.offers
          .where((o) => !existingOfferIds.contains(o.id))
          .toList();

      for (final offer in newOffers) {
        final refCents = (negotiation.request.referenceFare * 100).round();
        final offeredCents = (offer.offeredAmount * 100).round();
        if (refCents <= 0 ||
            refCents > 10000000 ||
            offeredCents <= 0 ||
            offeredCents > 10000000) {
          return const FailureResult(
            ValidationFailure(
              'El monto de la oferta está fuera del rango permitido.',
            ),
          );
        }

        final payload = DeliveryMapper.offerToInsertJson(
          deliveryRequestId: negotiation.id,
          driverId: offer.driverId,
          driverName: offer.driverName,
          referenceFareCents: refCents,
          offeredFareCents: offeredCents,
        );
        await _client.from(_tableOffers).insert(payload);
      }

      // 3. Actualizar estado operativo de la entrega (repartidor asignado)
      //    y sincronizar el estado del pedido vía update_order_status.
      if (negotiation.status != current.status) {
        if (!_isDriverOperationalStatus(negotiation.status)) {
          return const FailureResult(
            BusinessRuleFailure(
              'Esta transición de estado no está permitida directamente por RLS.',
            ),
          );
        }
        if (negotiation.status == DeliveryStatus.delivered) {
          // Finalización atómica (00012): una única RPC completa orders,
          // delivery_requests y libera al repartidor.
          await _client.rpc(
            'update_order_status',
            params: {
              'p_order_id': negotiation.request.orderId,
              'p_status': 'delivered',
            },
          );
        } else {
          await _client
              .from(_tableRequests)
              .update(DeliveryMapper.requestToStatusJson(negotiation.status))
              .eq('id', negotiation.id);
          if (negotiation.status == DeliveryStatus.onTheWay) {
            await _client.rpc(
              'update_order_status',
              params: {
                'p_order_id': negotiation.request.orderId,
                'p_status': 'in_delivery',
              },
            );
          }
        }
      }

      // 4. Registrar calificación si se agregó en esta operación.
      if (negotiation.rating != null && current.rating == null) {
        final rating = negotiation.rating!;
        await _client.from(_tableRatings).insert({
          'delivery_request_id': negotiation.id,
          'customer_id': negotiation.request.customerId,
          'driver_id': rating.driverId,
          'score': rating.stars,
          'comment': rating.comment.trim().isEmpty
              ? null
              : rating.comment.trim(),
        });
      }

      return await getNegotiation(negotiation.id);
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

  // ── Mapeo y ensamblado ────────────────────────────────────────────────────

  DeliveryNegotiation _assembleNegotiation({
    required Map<String, dynamic> reqRow,
    required List<Map<String, dynamic>> offerRows,
    Map<String, dynamic>? ratingRow,
  }) {
    final request = DeliveryMapper.requestFromJson(reqRow);
    final offers = offerRows
        .map((row) => _mapNegotiationOffer(row, request.referenceFare))
        .toList(growable: false);

    String? assignedOfferId;
    for (final offer in offers) {
      if (offer.isAccepted) {
        assignedOfferId = offer.id;
        break;
      }
    }

    final rating = ratingRow == null
        ? null
        : DeliveryRating(
            stars: ratingRow['score'] as int,
            comment: ratingRow['comment'] as String? ?? '',
            driverId: ratingRow['driver_id'] as String,
            createdAt: DateTime.parse(ratingRow['created_at'] as String),
          );

    final history = _buildHistory(
      request: request,
      offers: offers,
      rating: rating,
    );

    return DeliveryNegotiation(
      request: request,
      offers: offers,
      history: history,
      assignedOfferId: assignedOfferId,
      agreedFare: request.agreedFare,
      rating: rating,
    );
  }

  DeliveryOffer _mapNegotiationOffer(
    Map<String, dynamic> row,
    double referenceFare,
  ) {
    final offeredCents = row['offered_fare_cents'] as int;
    final offeredAmount = offeredCents / 100.0;
    final statusRaw = row['status'] as String? ?? 'pending';
    final status = switch (statusRaw) {
      'accepted' => DeliveryOfferStatus.accepted,
      'rejected' => DeliveryOfferStatus.rejected,
      'discarded' => DeliveryOfferStatus.closedByAnotherAcceptance,
      'expired' => DeliveryOfferStatus.cancelledByDriver,
      _ => DeliveryOfferStatus.pending,
    };

    return DeliveryOffer(
      id: row['id'] as String,
      deliveryRequestId: row['delivery_request_id'] as String,
      driverId: row['driver_id'] as String,
      driverName: row['driver_name'] as String? ?? '',
      offeredAmount: offeredAmount,
      isCounterOffer: (offeredAmount - referenceFare).abs() >= 0.01,
      status: status,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  List<DeliveryNegotiationEvent> _buildHistory({
    required DeliveryRequest request,
    required List<DeliveryOffer> offers,
    DeliveryRating? rating,
  }) {
    final events = <DeliveryNegotiationEvent>[
      DeliveryNegotiationEvent(
        id: 'evt-${request.id}-created',
        type: DeliveryNegotiationEventType.requestCreated,
        description: 'Solicitud de entrega creada para ${request.orderId}',
        createdAt: request.createdAt,
      ),
    ];

    for (final offer in offers) {
      events.add(
        DeliveryNegotiationEvent(
          id: 'evt-${offer.id}-received',
          type: DeliveryNegotiationEventType.driverOfferReceived,
          description: '${offer.driverName} ofertó ${offer.amountLabel}',
          amount: offer.offeredAmount,
          driverId: offer.driverId,
          createdAt: offer.createdAt,
        ),
      );
      if (offer.isAccepted) {
        events.add(
          DeliveryNegotiationEvent(
            id: 'evt-${offer.id}-selected',
            type: DeliveryNegotiationEventType.offerSelected,
            description:
                '${offer.driverName} seleccionado por ${offer.amountLabel}',
            amount: offer.offeredAmount,
            driverId: offer.driverId,
            createdAt: offer.createdAt,
          ),
        );
      }
    }

    if (rating != null) {
      events.add(
        DeliveryNegotiationEvent(
          id: 'evt-${request.id}-rated',
          type: DeliveryNegotiationEventType.deliveryRated,
          description: 'Calificación del cliente: ${rating.stars}/5',
          driverId: rating.driverId,
          createdAt: rating.createdAt,
        ),
      );
    }

    events.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return List.unmodifiable(events);
  }

  bool _isDriverOperationalStatus(DeliveryStatus status) => switch (status) {
    DeliveryStatus.arrivedAtStore ||
    DeliveryStatus.pickedUp ||
    DeliveryStatus.onTheWay ||
    DeliveryStatus.delivered => true,
    _ => false,
  };

  Failure _mapError(PostgrestException e) => switch (e.code) {
    'PGRST116' => const NotFoundFailure('Recurso de entrega no encontrado.'),
    '42501' => const UnauthorizedFailure(
      'No tienes permiso para realizar esta operación de entrega.',
    ),
    '23505' => const BusinessRuleFailure(
      'Ya existe un registro para esta solicitud de entrega.',
    ),
    '23514' => ValidationFailure(
      'Los datos no cumplen las restricciones: ${e.message}',
    ),
    _ => ServerFailure(e.message),
  };

  Failure _mapRpcError(PostgrestException e) => DeliveryMapper.mapRpcError(e);
}
