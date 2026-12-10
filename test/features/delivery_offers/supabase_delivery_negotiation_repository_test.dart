import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver_status.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/mappers/delivery_mapper.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/supabase_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/di/delivery_offers_di.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/domain/entities/delivery_offer.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/domain/entities/delivery_rating.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/domain/repositories/delivery_negotiation_repository.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/infrastructure/repositories/in_memory_delivery_negotiation_repository.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/infrastructure/repositories/supabase_delivery_negotiation_repository.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/role.dart';

void main() {
  const reqUuid = '11111111-1111-4111-8111-111111111111';
  const orderUuid = '22222222-2222-4222-8222-222222222222';
  const customerUuid = '33333333-3333-4333-8333-333333333333';
  const storeUuid = '44444444-4444-4444-8444-444444444444';
  const driverUuid = '55555555-5555-4555-8555-555555555555';
  const offerUuid = '66666666-6666-4666-8666-666666666666';

  Map<String, dynamic> sampleReqRow({
    String status = 'pending_offer',
    String? assignedDriverId,
    int? agreedFareCents,
  }) => {
    'id': reqUuid,
    'order_id': orderUuid,
    'customer_id': customerUuid,
    'store_id': storeUuid,
    'origin_address': 'Licorera Central',
    'destination_address': 'Av. Principal 50',
    'distance_km': 2.0,
    'reference_fare': '2.50',
    'status': status,
    'assigned_driver_id': assignedDriverId,
    'agreed_fare_cents': agreedFareCents,
    'created_at': '2026-12-10T10:00:00.000Z',
  };

  Map<String, dynamic> sampleOfferRow({
    String id = offerUuid,
    String status = 'pending',
    int offeredCents = 300,
  }) => {
    'id': id,
    'delivery_request_id': reqUuid,
    'driver_id': driverUuid,
    'driver_name': 'Carlos Repartidor',
    'reference_fare_cents': 250,
    'offered_fare_cents': offeredCents,
    'status': status,
    'created_at': '2026-12-10T10:02:00.000Z',
  };

  group('DeliveryOffersDi', () {
    setUp(() => sl.reset());
    tearDown(() => sl.reset());

    test(
      'registra InMemoryDeliveryNegotiationRepository en modo offline',
      () async {
        await InjectionContainer.init([DeliveryOffersDi()]);
        expect(sl.isRegistered<DeliveryNegotiationRepository>(), isTrue);
        expect(
          sl.get<DeliveryNegotiationRepository>(),
          isA<InMemoryDeliveryNegotiationRepository>(),
        );
      },
    );
  });

  group('SupabaseDeliveryNegotiationRepository (HTTP mock local)', () {
    late HttpServer server;
    late SupabaseClient client;
    late SupabaseDeliveryNegotiationRepository repo;
    late SupabaseDeliveryRepository deliveryRepo;

    final requestsLog =
        <({String method, String path, Map<String, dynamic>? body})>[];
    late Map<String, dynamic> reqRow;
    late List<Map<String, dynamic>> offerRows;
    late Map<String, dynamic>? ratingRow;
    late int rpcStatus;
    late dynamic rpcBody;

    setUp(() async {
      requestsLog.clear();
      reqRow = sampleReqRow();
      offerRows = [sampleOfferRow()];
      ratingRow = null;
      rpcStatus = 200;
      rpcBody = sampleReqRow(
        status: 'driver_assigned',
        assignedDriverId: driverUuid,
        agreedFareCents: 300,
      );

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final rawBody = await utf8.decoder.bind(req).join();
        final decoded = rawBody.isEmpty ? null : jsonDecode(rawBody);
        final parsed = decoded is Map<String, dynamic> ? decoded : null;
        requestsLog.add((method: req.method, path: req.uri.path, body: parsed));

        req.response.headers.contentType = ContentType.json;
        if (req.uri.path.startsWith('/rest/v1/rpc/')) {
          if (req.uri.path == '/rest/v1/rpc/cancel_delivery_request' &&
              rpcStatus == 200) {
            reqRow = sampleReqRow(status: 'cancelled');
          }
          req.response.statusCode = rpcStatus;
          req.response.write(jsonEncode(rpcBody));
        } else if (req.uri.path == '/rest/v1/delivery_requests') {
          if (req.method == 'GET') {
            final isSingle =
                req.headers.value('accept')?.contains('vnd.pgrst.object') ??
                false;
            req.response.statusCode = 200;
            req.response.write(jsonEncode(isSingle ? reqRow : [reqRow]));
          } else {
            req.response.statusCode = 200;
            req.response.write(jsonEncode(reqRow));
          }
        } else if (req.uri.path == '/rest/v1/delivery_offers') {
          req.response.statusCode = req.method == 'POST' ? 201 : 200;
          req.response.write(jsonEncode(offerRows));
        } else if (req.uri.path == '/rest/v1/ratings') {
          req.response.statusCode = req.method == 'POST' ? 201 : 200;
          if (req.method == 'GET') {
            final isSingle =
                req.headers.value('accept')?.contains('vnd.pgrst.object') ??
                false;
            req.response.write(
              jsonEncode(
                isSingle ? ratingRow : (ratingRow == null ? [] : [ratingRow]),
              ),
            );
          } else {
            req.response.write(jsonEncode(ratingRow ?? {}));
          }
        } else {
          req.response.statusCode = 404;
          req.response.write(jsonEncode({'message': 'not found'}));
        }
        await req.response.close();
      });

      client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-anon-key',
      );
      repo = SupabaseDeliveryNegotiationRepository(client);
      deliveryRepo = SupabaseDeliveryRepository(client);
    });

    tearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });

    test('getNegotiation ensambla solicitud, ofertas y calificación', () async {
      offerRows = [
        sampleOfferRow(status: 'accepted', offeredCents: 300),
        sampleOfferRow(
          id: '77777777-7777-4777-8777-777777777777',
          status: 'discarded',
          offeredCents: 350,
        ),
        sampleOfferRow(
          id: '88888888-8888-4888-8888-888888888888',
          status: 'expired',
          offeredCents: 400,
        ),
      ];
      ratingRow = {
        'id': '99999999-9999-4999-8999-999999999999',
        'delivery_request_id': reqUuid,
        'customer_id': customerUuid,
        'driver_id': driverUuid,
        'score': 5,
        'comment': 'Excelente',
        'created_at': '2026-12-10T10:30:00.000Z',
      };
      reqRow = sampleReqRow(
        status: 'delivered',
        assignedDriverId: driverUuid,
        agreedFareCents: 300,
      );

      final res = await repo.getNegotiation(reqUuid);
      expect(res.isSuccess, isTrue);
      final neg = res.dataOrNull!;
      expect(neg.assignedOfferId, offerUuid);
      expect(neg.agreedFare, 3.0);
      expect(neg.offers, hasLength(3));
      expect(neg.offers[0].status, DeliveryOfferStatus.accepted);
      expect(
        neg.offers[1].status,
        DeliveryOfferStatus.closedByAnotherAcceptance,
      );
      expect(neg.offers[2].status, DeliveryOfferStatus.cancelledByDriver);
      expect(neg.rating?.stars, 5);
    });

    test('getHistory consulta en lote sin N+1', () async {
      final res = await repo.getHistory(customerUuid);
      expect(res.isSuccess, isTrue);
      expect(res.dataOrNull, hasLength(1));
      expect(requestsLog.where((r) => r.method == 'GET').map((r) => r.path), [
        '/rest/v1/delivery_requests',
        '/rest/v1/delivery_offers',
        '/rest/v1/ratings',
      ]);
    });

    test('selectOffer invoca RPC accept_delivery_offer y mapea concurrencia/autorización', () async {
      reqRow = sampleReqRow(
        status: 'driver_assigned',
        assignedDriverId: driverUuid,
        agreedFareCents: 300,
      );
      offerRows = [sampleOfferRow(status: 'accepted')];

      final ok = await repo.selectOffer(
        negotiationId: reqUuid,
        offerId: offerUuid,
      );
      expect(ok.isSuccess, isTrue);
      expect(requestsLog.first.path, '/rest/v1/rpc/accept_delivery_offer');
      expect(requestsLog.first.body, {'p_offer_id': offerUuid});

      rpcStatus = 400;
      rpcBody = {
        'message':
            'already_assigned: La solicitud ya tiene un repartidor asignado.',
      };
      final conflict = await repo.selectOffer(
        negotiationId: reqUuid,
        offerId: offerUuid,
      );
      expect(conflict.isFailure, isTrue);
      expect(conflict.failureOrNull, isA<BusinessRuleFailure>());

      rpcStatus = 403;
      rpcBody = {
        'message': 'unauthorized: El usuario autenticado no está autorizado.',
      };
      final unauth = await repo.selectOffer(
        negotiationId: reqUuid,
        offerId: offerUuid,
      );
      expect(unauth.isFailure, isTrue);
      expect(unauth.failureOrNull, isA<UnauthorizedFailure>());
    });

    test(
      'saveNegotiation persiste nueva oferta, estado operativo y calificación',
      () async {
        final initial = (await repo.getNegotiation(reqUuid)).dataOrNull!;
        final newOffer = DeliveryOffer(
          id: 'local-new-offer',
          deliveryRequestId: reqUuid,
          driverId: driverUuid,
          driverName: 'Carlos Repartidor',
          offeredAmount: 3.25,
          createdAt: DateTime.utc(2026, 12, 10, 10, 5),
        );

        final savedOffer = await repo.saveNegotiation(
          initial.copyWith(offers: [...initial.offers, newOffer]),
        );
        expect(savedOffer.isSuccess, isTrue);
        expect(
          requestsLog.any(
            (r) =>
                r.method == 'POST' &&
                r.path == '/rest/v1/delivery_offers' &&
                r.body?['offered_fare_cents'] == 325,
          ),
          isTrue,
        );

        final assignedReq = initial.request
            .copyWithAssignedDriver(
              driverId: driverUuid,
              agreedFareInCents: 300,
            )
            .copyWithStatus(DeliveryStatus.delivered);
        final savedRating = await repo.saveNegotiation(
          initial.copyWith(
            request: assignedReq,
            rating: DeliveryRating(
              stars: 5,
              comment: 'Puntual',
              driverId: driverUuid,
              createdAt: DateTime.utc(2026, 12, 10, 10, 30),
            ),
          ),
        );
        expect(savedRating.isSuccess, isTrue);
        expect(
          requestsLog.any(
            (r) =>
                r.path == '/rest/v1/rpc/update_order_status' &&
                r.body?['p_order_id'] == orderUuid &&
                r.body?['p_status'] == 'delivered',
          ),
          isTrue,
        );
        expect(
          requestsLog.any(
            (r) =>
                r.method == 'PATCH' &&
                r.path == '/rest/v1/delivery_requests' &&
                r.body?['status'] == 'delivered',
          ),
          isFalse,
        );
        expect(
          requestsLog.any(
            (r) =>
                r.method == 'POST' &&
                r.path == '/rest/v1/ratings' &&
                r.body?['score'] == 5,
          ),
          isTrue,
        );
      },
    );

    test(
      'saveNegotiation cancela solicitud vía RPC cancel_delivery_request',
      () async {
        final initial = (await repo.getNegotiation(reqUuid)).dataOrNull!;
        requestsLog.clear();
        rpcBody = sampleReqRow(status: 'cancelled');

        final res = await repo.saveNegotiation(
          initial.copyWith(
            request: initial.request.copyWithStatus(DeliveryStatus.cancelled),
          ),
        );

        expect(res.isSuccess, isTrue);
        expect(res.dataOrNull?.status, DeliveryStatus.cancelled);
        expect(
          requestsLog.any(
            (r) =>
                r.method == 'POST' &&
                r.path == '/rest/v1/rpc/cancel_delivery_request' &&
                r.body?['p_delivery_request_id'] == reqUuid,
          ),
          isTrue,
        );
      },
    );

    test(
      'saveNegotiation actualiza contraoferta y rechaza ofertas vía RPC 00011',
      () async {
        final initial = (await repo.getNegotiation(reqUuid)).dataOrNull!;
        requestsLog.clear();
        rpcBody = sampleReqRow();

        final updated = initial.copyWith(
          request: initial.request.copyWith(initialCustomerOffer: 4.50),
          offers: [
            initial.offers.first.copyWithStatus(DeliveryOfferStatus.rejected),
          ],
        );

        final res = await repo.saveNegotiation(updated);
        expect(res.isSuccess, isTrue);
        expect(
          requestsLog.any(
            (r) =>
                r.path == '/rest/v1/rpc/update_customer_offer' &&
                r.body?['p_delivery_request_id'] == reqUuid &&
                r.body?['p_offer'] == 4.50,
          ),
          isTrue,
        );
        expect(
          requestsLog.any(
            (r) =>
                r.path == '/rest/v1/rpc/reject_delivery_offer' &&
                r.body?['p_offer_id'] == offerUuid,
          ),
          isTrue,
        );
      },
    );

    test('SupabaseDeliveryRepository integra los 6 RPCs de 00011 con parámetros exactos', () async {
      // 1. reject_delivery_offer
      rpcBody = sampleOfferRow(status: 'rejected');
      final rejectRes = await deliveryRepo.rejectDeliveryOffer(
        offerId: offerUuid,
        requesterUserId: customerUuid,
        requesterRole: Role.client,
      );
      expect(rejectRes.isSuccess, isTrue);
      expect(rejectRes.dataOrNull?.isRejected, isTrue);
      expect(requestsLog.last.path, '/rest/v1/rpc/reject_delivery_offer');
      expect(requestsLog.last.body, {'p_offer_id': offerUuid});

      // 2. set_driver_availability
      rpcBody = 'available';
      final availRes = await deliveryRepo.setDriverAvailability(
        driverUuid,
        DriverStatus.available,
      );
      expect(availRes.isSuccess, isTrue);
      expect(requestsLog.last.path, '/rest/v1/rpc/set_driver_availability');
      expect(requestsLog.last.body, {'p_status': 'available'});

      // 3. get_registered_drivers
      rpcBody = [
        {
          'id': driverUuid,
          'name': 'Carlos Repartidor',
          'avatar_url': null,
          'driver_status': 'available',
        },
      ];
      final driversRes = await deliveryRepo.getRegisteredDrivers();
      expect(driversRes.isSuccess, isTrue);
      expect(driversRes.dataOrNull, hasLength(1));
      expect(driversRes.dataOrNull!.first.status, DriverStatus.available);
      expect(requestsLog.last.path, '/rest/v1/rpc/get_registered_drivers');

      // 4. update_customer_offer + initial_customer_offer en DeliveryMapper
      rpcBody = {...sampleReqRow(), 'initial_customer_offer': '5.25'};
      final offerUpdateRes = await deliveryRepo.updateCustomerOffer(
        deliveryRequestId: reqUuid,
        newOffer: 5.25,
      );
      expect(offerUpdateRes.isSuccess, isTrue);
      expect(offerUpdateRes.dataOrNull?.initialCustomerOffer, 5.25);
      expect(requestsLog.last.path, '/rest/v1/rpc/update_customer_offer');
      expect(requestsLog.last.body, {
        'p_delivery_request_id': reqUuid,
        'p_offer': 5.25,
      });

      // 5. cancel_delivery_request
      rpcBody = sampleReqRow(status: 'cancelled');
      final cancelRes = await deliveryRepo.cancelDeliveryRequest(reqUuid);
      expect(cancelRes.isSuccess, isTrue);
      expect(cancelRes.dataOrNull?.status, DeliveryStatus.cancelled);
      expect(requestsLog.last.path, '/rest/v1/rpc/cancel_delivery_request');
      expect(requestsLog.last.body, {'p_delivery_request_id': reqUuid});

      // 6. expire_overdue_delivery_offers
      rpcBody = 2;
      final expireRes = await deliveryRepo.expireOverdueDeliveryOffers(
        deliveryRequestId: reqUuid,
      );
      expect(expireRes.isSuccess, isTrue);
      expect(expireRes.dataOrNull, 2);
      expect(
        requestsLog.last.path,
        '/rest/v1/rpc/expire_overdue_delivery_offers',
      );
      expect(requestsLog.last.body, {'p_delivery_request_id': reqUuid});
    });

    test(
      'DeliveryMapper.mapRpcError mapea códigos SQL de 00011 sin ocultarlos',
      () {
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'driver_busy: Repartidor ocupado',
            ),
          ),
          isA<BusinessRuleFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'driver_unavailable: No disponible',
            ),
          ),
          isA<BusinessRuleFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'invalid_order_status: Estado inválido',
            ),
          ),
          isA<BusinessRuleFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'order_not_found: Pedido inexistente',
            ),
          ),
          isA<NotFoundFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'offer_expired: La oferta ha expirado.',
            ),
          ),
          isA<BusinessRuleFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(message: 'already_assigned: Ya asignada.'),
          ),
          isA<BusinessRuleFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'invalid_offer: Máximo 2 decimales.',
            ),
          ),
          isA<ValidationFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'unauthenticated: Autenticación requerida',
            ),
          ),
          isA<UnauthorizedFailure>(),
        );
        expect(
          DeliveryMapper.mapRpcError(
            const PostgrestException(
              message: 'unexpected_error: Fallo interno',
            ),
          ),
          isA<ServerFailure>(),
        );
      },
    );

    test('SupabaseDeliveryRepository valida transiciones operativas, delega cancelación y mapea offer_expired', () async {
      final invalidStatus = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.pendingOffer,
      );
      expect(invalidStatus.isFailure, isTrue);
      expect(invalidStatus.failureOrNull, isA<BusinessRuleFailure>());
      expect(requestsLog, isEmpty);

      rpcStatus = 200;
      rpcBody = sampleReqRow(status: 'cancelled');
      final cancelViaStatus = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.cancelled,
      );
      expect(cancelViaStatus.isSuccess, isTrue);
      expect(requestsLog.last.path, '/rest/v1/rpc/cancel_delivery_request');
      expect(requestsLog.last.body, {'p_delivery_request_id': reqUuid});

      rpcStatus = 400;
      rpcBody = {'message': 'offer_expired: La oferta ha expirado.'};
      final expired = await deliveryRepo.acceptDeliveryOffer(
        offerId: offerUuid,
        requesterUserId: customerUuid,
        requesterRole: Role.client,
      );
      expect(expired.isFailure, isTrue);
      expect(expired.failureOrNull, isA<BusinessRuleFailure>());
    });

    test('updateDeliveryStatus sincroniza orders vía update_order_status en onTheWay y delivered', () async {
      requestsLog.clear();
      rpcStatus = 200;
      rpcBody = {'id': orderUuid, 'status': 'in_delivery'};

      final onTheWayRes = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.onTheWay,
      );
      expect(onTheWayRes.isSuccess, isTrue);
      expect(
        requestsLog.any(
          (r) =>
              r.path == '/rest/v1/rpc/update_order_status' &&
              r.body?['p_order_id'] == orderUuid &&
              r.body?['p_status'] == 'in_delivery',
        ),
        isTrue,
      );

      requestsLog.clear();
      rpcBody = {'id': orderUuid, 'status': 'delivered'};
      final deliveredRes = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.delivered,
      );
      expect(deliveredRes.isSuccess, isTrue);
      final rpcCalls = requestsLog
          .where(
            (r) =>
                r.path == '/rest/v1/rpc/update_order_status' &&
                r.body?['p_order_id'] == orderUuid &&
                r.body?['p_status'] == 'delivered',
          )
          .toList();
      final patchCalls = requestsLog
          .where(
            (r) =>
                r.method == 'PATCH' && r.path == '/rest/v1/delivery_requests',
          )
          .toList();
      expect(rpcCalls, hasLength(1));
      expect(patchCalls, isEmpty);

      // Error de transición / estado inconsistente en BD se propaga sin PATCH
      requestsLog.clear();
      rpcStatus = 400;
      rpcBody = {
        'message': 'invalid_request_status: La entrega está en estado picked_up y debe estar en on_the_way para completarse.',
      };
      final failedDeliver = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.delivered,
      );
      expect(failedDeliver.isFailure, isTrue);
      expect(failedDeliver.failureOrNull, isA<BusinessRuleFailure>());
      expect(
        requestsLog.where(
          (r) => r.method == 'PATCH' && r.path == '/rest/v1/delivery_requests',
        ),
        isEmpty,
      );

      // Error de autorización (usuario distinto al repartidor asignado)
      requestsLog.clear();
      rpcStatus = 403;
      rpcBody = {
        'message': 'unauthorized: Solo el repartidor asignado puede ejecutar la transición a delivered.',
      };
      final unauthDeliver = await deliveryRepo.updateDeliveryStatus(
        reqUuid,
        DeliveryStatus.delivered,
      );
      expect(unauthDeliver.isFailure, isTrue);
      expect(unauthDeliver.failureOrNull, isA<UnauthorizedFailure>());
    });
  });
}
