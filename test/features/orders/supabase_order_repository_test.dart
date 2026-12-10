import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/mappers/delivery_mapper.dart';
import 'package:bebidas_delivery_app/features/location/domain/entities/geo_coordinates.dart';
import 'package:bebidas_delivery_app/features/location/infrastructure/repositories/geolocator_location_repository.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/confirm_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/create_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/order_delivery_alternatives_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/reject_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/mappers/order_mapper.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/repositories/in_memory_order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/repositories/supabase_order_repository.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/repositories/in_memory_store_repository.dart';

void main() {
  const orderUuid = '11111111-1111-4111-8111-111111111111';
  const customerUuid = '22222222-2222-4222-8222-222222222222';
  const storeUuid = '33333333-3333-4333-8333-333333333333';

  Map<String, dynamic> sampleOrderRow({
    String status = 'looking_for_driver',
    String deliveryMethod = 'external_delivery',
    String? rejectionReason,
  }) => {
    'id': orderUuid,
    'customer_id': customerUuid,
    'store_id': storeUuid,
    'status': status,
    'delivery_mode': deliveryMethod == 'pickup'
        ? 'pickup_at_store'
        : deliveryMethod == 'store_delivery'
        ? 'own_delivery'
        : 'external_driver',
    'delivery_method': deliveryMethod,
    'payment_method': 'cash',
    'payment_status': 'pending',
    'delivery_address': 'Av. Principal 123',
    'containers_fee': 0.0,
    'delivery_fee': 3.5,
    'rejection_reason': rejectionReason,
    'confirmed_at': '2026-12-10T10:05:00.000Z',
    'created_at': '2026-12-10T10:00:00.000Z',
    'order_items': [
      {
        'product_id': '44444444-4444-4444-8444-444444444444',
        'product_name': 'Cerveza Club 330ml',
        'frozen_unit_price': 2.5,
        'quantity': 2,
        'is_returnable': false,
        'container_deposit_price': 0.0,
      },
    ],
    'order_status_history': [
      {'status': status, 'changed_at': '2026-12-10T10:05:00.000Z'},
    ],
  };

  group('Orders DI', () {
    setUp(() => sl.reset());
    tearDown(() => sl.reset());

    test(
      'StoresProductsDi no registra OrderRepository y OrdersDi provee una única instancia compartida',
      () async {
        final storesDi = StoresProductsDi();
        storesDi.registerDependencies(sl);
        expect(sl.isRegistered<OrderRepository>(), isFalse);

        await InjectionContainer.init([StoresProductsDi(), OrdersDi()]);

        expect(sl.isRegistered<OrderRepository>(), isTrue);
        final repo = sl.get<OrderRepository>();
        expect(repo, isA<InMemoryOrderRepository>());

        final createUc = sl.get<CreateOrderUseCase>();
        final confirmUc = sl.get<ConfirmOrderUseCase>();
        final rejectUc = sl.get<RejectOrderUseCase>();
        final altUc = sl.get<OrderDeliveryAlternativesUseCase>();

        expect(identical(createUc.repository, repo), isTrue);
        expect(identical(altUc.orders, repo), isTrue);
        expect(confirmUc, isNotNull);
        expect(rejectUc, isNotNull);
      },
    );
  });

  group('OrderMapper RPC payloads', () {
    test('serializa payloads para confirm_order_and_dispatch_if_needed y rejectOrder', () {
      expect(
        OrderMapper.toConfirmDispatchRpcPayload(orderUuid),
        {'p_order_id': orderUuid},
      );
      expect(
        OrderMapper.toConfirmDispatchRpcPayload(orderUuid, distanceKm: 3.2),
        {'p_order_id': orderUuid, 'p_distance_km': 3.2},
      );
      expect(
        OrderMapper.toStatusRpcPayload(
          orderUuid,
          OrderStatus.rejected,
          rejectionReason: 'Sin stock',
        ),
        {
          'p_order_id': orderUuid,
          'p_status': 'rejected',
          'p_rejection_reason': 'Sin stock',
        },
      );
    });
  });

  group('SupabaseOrderRepository (HTTP mock local)', () {
    late HttpServer server;
    late SupabaseClient client;
    late SupabaseOrderRepository repo;
    final recordedRequests = <({String method, String path, Map<String, dynamic>? body})>[];

    late Map<String, dynamic> rpcResponse;
    late Map<String, dynamic> getOrderResponse;
    late int rpcStatusCode;

    setUp(() async {
      recordedRequests.clear();
      rpcStatusCode = 200;
      rpcResponse = {'id': orderUuid};
      getOrderResponse = sampleOrderRow();

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final rawBody = await utf8.decoder.bind(req).join();
        final parsedBody = rawBody.isEmpty
            ? null
            : jsonDecode(rawBody) as Map<String, dynamic>;
        recordedRequests.add((
          method: req.method,
          path: req.uri.path,
          body: parsedBody,
        ));

        req.response.headers.contentType = ContentType.json;
        if (req.uri.path.startsWith('/rest/v1/rpc/')) {
          req.response.statusCode = rpcStatusCode;
          req.response.write(jsonEncode(rpcResponse));
        } else {
          req.response.statusCode = 200;
          req.response.write(jsonEncode(getOrderResponse));
        }
        await req.response.close();
      });

      client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-anon-key',
      );
      repo = SupabaseOrderRepository(client);
    });

    tearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });

    test('confirmOrder invoca confirm_order_and_dispatch_if_needed sin UPDATE directo', () async {
      final res = await repo.confirmOrder(
        orderId: orderUuid,
        storeId: storeUuid,
      );

      expect(res.isSuccess, isTrue);
      expect(res.dataOrNull?.status, OrderStatus.lookingForDriver);
      expect(recordedRequests.length, 2);
      expect(recordedRequests[0].method, 'POST');
      expect(
        recordedRequests[0].path,
        '/rest/v1/rpc/confirm_order_and_dispatch_if_needed',
      );
      expect(recordedRequests[0].body, {'p_order_id': orderUuid});
      expect(recordedRequests[1].method, 'GET');
      expect(recordedRequests[1].path, '/rest/v1/orders');
    });

    test('updateOrderStatus con confirmed delega en confirm_order_and_dispatch_if_needed', () async {
      final res = await repo.updateOrderStatus(
        orderId: orderUuid,
        storeId: storeUuid,
        status: OrderStatus.confirmed,
      );

      expect(res.isSuccess, isTrue);
      expect(
        recordedRequests[0].path,
        '/rest/v1/rpc/confirm_order_and_dispatch_if_needed',
      );
    });

    test('rejectOrder envía p_rejection_reason a update_order_status sin PATCH a orders', () async {
      getOrderResponse = sampleOrderRow(
        status: 'rejected',
        rejectionReason: 'Local cerrado',
      );

      final res = await repo.rejectOrder(
        orderId: orderUuid,
        storeId: storeUuid,
        reason: '  Local cerrado  ',
      );

      expect(res.isSuccess, isTrue);
      expect(res.dataOrNull?.status, OrderStatus.rejected);
      expect(res.dataOrNull?.rejectionReason, 'Local cerrado');
      expect(recordedRequests.length, 2);
      expect(recordedRequests[0].method, 'POST');
      expect(recordedRequests[0].path, '/rest/v1/rpc/update_order_status');
      expect(recordedRequests[0].body, {
        'p_order_id': orderUuid,
        'p_status': 'rejected',
        'p_rejection_reason': 'Local cerrado',
      });
      expect(
        recordedRequests.any((r) => r.method == 'PATCH' || r.method == 'PUT'),
        isFalse,
      );
    });

    test('rejectOrder rechaza motivo vacío localmente sin llamar al servidor', () async {
      final res = await repo.rejectOrder(
        orderId: orderUuid,
        storeId: storeUuid,
        reason: '   ',
      );

      expect(res.isFailure, isTrue);
      expect(res.failureOrNull, isA<ValidationFailure>());
      expect(recordedRequests, isEmpty);
    });

    test('mapea invalid_transition de 00009 a BusinessRuleFailure', () async {
      rpcStatusCode = 400;
      rpcResponse = {
        'code': 'P0021',
        'message': 'invalid_transition: El pedido ya fue confirmado.',
      };

      final res = await repo.confirmOrder(
        orderId: orderUuid,
        storeId: storeUuid,
      );

      expect(res.isFailure, isTrue);
      expect(res.failureOrNull, isA<BusinessRuleFailure>());
    });

    test('changeDeliveryMethodAfterNoDrivers informa bloqueo sin mutar orders directamente', () async {
      final res = await repo.changeDeliveryMethodAfterNoDrivers(
        orderId: orderUuid,
        customerId: customerUuid,
        deliveryMethod: OrderDeliveryMethod.pickup,
      );

      expect(res.isFailure, isTrue);
      expect(res.failureOrNull, isA<BusinessRuleFailure>());
      expect(recordedRequests, isEmpty);
    });
  });

  group('Location + DeliveryMapper ajustes B.3.1', () {
    test('GeolocatorLocationRepository usa StoreRepository cuando se inyecta', () async {
      final storeRepo = InMemoryStoreRepository();
      await storeRepo.createStore(
        const Store(
          id: storeUuid,
          ownerId: customerUuid,
          name: 'Licorera Real',
          description: 'Bebidas frías',
          address: 'Av. Real 100',
          latitude: -0.9690,
          longitude: -80.7100,
          phone: '+593990000000',
          isOpen: true,
        ),
      );

      final locationRepo = GeolocatorLocationRepository(
        storeRepository: storeRepo,
      );
      final res = await locationRepo.getNearbyStores(
        origin: const GeoCoordinates(latitude: -0.9690, longitude: -80.7100),
        radiusKm: 5.0,
      );

      expect(res.isSuccess, isTrue);
      final list = res.dataOrNull!;
      expect(list, hasLength(1));
      expect(list.first.id, storeUuid);
      expect(list.first.name, 'Licorera Real');
    });

    test('DeliveryMapper.requestFromJson no depende de initial_customer_offer', () {
      final req = DeliveryMapper.requestFromJson({
        'id': orderUuid,
        'order_id': orderUuid,
        'customer_id': customerUuid,
        'store_id': storeUuid,
        'origin_address': 'Origen',
        'destination_address': 'Destino',
        'distance_km': 2.5,
        'reference_fare': '2.75',
        'status': 'pending_offer',
        'created_at': '2026-12-10T10:00:00.000Z',
      });

      expect(req.initialCustomerOffer, isNull);
      expect(req.referenceFare, 2.75);
      expect(req.distanceInKm, 2.5);
    });
  });
}
