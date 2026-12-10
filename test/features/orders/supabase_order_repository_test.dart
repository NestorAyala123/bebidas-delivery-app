import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/cart/domain/entities/cart.dart';
import 'package:bebidas_delivery_app/features/cart/domain/entities/cart_item.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/cancel_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/confirm_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/create_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/get_customer_orders_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/get_store_orders_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/reject_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_status.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/mappers/order_mapper.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/repositories/in_memory_order_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de Orders — B.3.6
// Usan InMemoryOrderRepository (sin red ni credenciales).
// Cubren:
//   - PaymentStatus enum
//   - OrderMapper: fromJson (todos los campos, enums, tipos), toCreateRpcPayload,
//     toStatusRpcPayload, serializers públicos
//   - Order.paymentStatus (nuevo campo)
//   - CreateOrderUseCase, ConfirmOrderUseCase, RejectOrderUseCase, CancelOrderUseCase
//   - GetCustomerOrdersUseCase, GetStoreOrdersUseCase
//   - Duplicado DI resuelto
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── PaymentStatus ──────────────────────────────────────────────────────────

  group('PaymentStatus', () {
    test('isPending identifica el estado inicial', () {
      expect(PaymentStatus.pending.isPending, isTrue);
      expect(PaymentStatus.paid.isPending, isFalse);
    });

    test('isResolved cubre paid, rejected y refunded', () {
      expect(PaymentStatus.paid.isResolved, isTrue);
      expect(PaymentStatus.rejected.isResolved, isTrue);
      expect(PaymentStatus.refunded.isResolved, isTrue);
      expect(PaymentStatus.pending.isResolved, isFalse);
      expect(PaymentStatus.submitted.isResolved, isFalse);
    });

    test('displayName devuelve texto legible', () {
      expect(PaymentStatus.pending.displayName, isNotEmpty);
      expect(PaymentStatus.paid.displayName, isNotEmpty);
    });
  });

  // ── Order.paymentStatus campo nuevo ──────────────────────────────────────

  group('Order.paymentStatus', () {
    test('valor por defecto es pending', () {
      final order = _baseOrder();
      expect(order.paymentStatus, PaymentStatus.pending);
    });

    test('copyWithStatus preserva paymentStatus', () {
      final order = _baseOrder().copyWithCheckout(
        paymentMethod: PaymentMethod.cash,
      );
      final confirmed = order.copyWithStatus(OrderStatus.confirmed);
      expect(confirmed.paymentStatus, PaymentStatus.pending);
    });

    test('copyWithCheckout preserva paymentStatus', () {
      final order = _baseOrder().copyWithCheckout(
        deliveryMode: DeliveryMode.externalDriver,
        paymentMethod: PaymentMethod.transfer,
      );
      expect(order.paymentStatus, PaymentStatus.pending);
    });
  });

  // ── OrderMapper.fromJson ──────────────────────────────────────────────────

  group('OrderMapper.fromJson — campos básicos', () {
    test('mapea todos los campos principales', () {
      final o = OrderMapper.fromJson(_fullOrderJson());

      expect(o.id, 'uuid-order-01');
      expect(o.customerId, 'uuid-customer-01');
      expect(o.storeId, 'uuid-store-01');
      expect(o.status, OrderStatus.created);
      expect(o.deliveryMode, DeliveryMode.externalDriver);
      expect(o.deliveryMethod, OrderDeliveryMethod.externalDelivery);
      expect(o.paymentMethod, PaymentMethod.cash);
      expect(o.paymentStatus, PaymentStatus.pending);
      expect(o.deliveryAddress, 'Av. Central 123');
    });

    test('paymentStatus under_review se mapea a underReview', () {
      final json = _fullOrderJson()..['payment_status'] = 'under_review';
      expect(
        OrderMapper.fromJson(json).paymentStatus,
        PaymentStatus.underReview,
      );
    });

    test('paymentStatus paid se mapea correctamente', () {
      final json = _fullOrderJson()..['payment_status'] = 'paid';
      expect(OrderMapper.fromJson(json).paymentStatus, PaymentStatus.paid);
    });

    test('paymentMethod null se mapea a null', () {
      final json = _fullOrderJson()..['payment_method'] = null;
      expect(OrderMapper.fromJson(json).paymentMethod, isNull);
    });

    test('status snake_case se mapea a camelCase', () {
      final cases = {
        'ready_for_pickup': OrderStatus.readyForPickup,
        'looking_for_driver': OrderStatus.lookingForDriver,
        'no_drivers_available': OrderStatus.noDriversAvailable,
        'driver_assigned': OrderStatus.driverAssigned,
        'in_delivery': OrderStatus.inDelivery,
      };
      for (final entry in cases.entries) {
        final json = _fullOrderJson()..['status'] = entry.key;
        expect(
          OrderMapper.fromJson(json).status,
          entry.value,
          reason: '${entry.key} debería mapear a ${entry.value}',
        );
      }
    });

    test('delivery_mode snake_case se mapea a camelCase', () {
      final cases = {
        'own_delivery': DeliveryMode.ownDelivery,
        'external_driver': DeliveryMode.externalDriver,
        'pickup_at_store': DeliveryMode.pickupAtStore,
      };
      for (final entry in cases.entries) {
        final json = _fullOrderJson()..['delivery_mode'] = entry.key;
        expect(OrderMapper.fromJson(json).deliveryMode, entry.value);
      }
    });

    test('delivery_method snake_case se mapea a camelCase', () {
      final cases = {
        'pickup': OrderDeliveryMethod.pickup,
        'store_delivery': OrderDeliveryMethod.storeDelivery,
        'external_delivery': OrderDeliveryMethod.externalDelivery,
      };
      for (final entry in cases.entries) {
        final json = _fullOrderJson()..['delivery_method'] = entry.key;
        expect(OrderMapper.fromJson(json).deliveryMethod, entry.value);
      }
    });
  });

  group('OrderMapper.fromJson — precios y order_items', () {
    test('parsea precios como String (PostgREST numeric)', () {
      final json = _fullOrderJson()
        ..['order_items'] = [
          {
            'product_id': 'uuid-prod-01',
            'product_name': 'Cerveza',
            'frozen_unit_price': '2.50',
            'quantity': 6,
            'is_returnable': false,
            'container_deposit_price': '0.00',
          },
        ];
      final order = OrderMapper.fromJson(json);
      expect(order.items.first.frozenUnitPrice, 2.50);
      expect(order.items.first.quantity, 6);
    });

    test('parsea precios como double', () {
      final json = _fullOrderJson()
        ..['order_items'] = [
          {
            'product_id': 'p1',
            'product_name': 'Vino',
            'frozen_unit_price': 18.00,
            'quantity': 1,
            'is_returnable': false,
            'container_deposit_price': 0.0,
          },
        ];
      expect(OrderMapper.fromJson(json).items.first.frozenUnitPrice, 18.0);
    });

    test('order sin ítems usa placeholder', () {
      final json = _fullOrderJson()..['order_items'] = <dynamic>[];
      final order = OrderMapper.fromJson(json);
      expect(order.items, hasLength(1));
      expect(order.items.first.productName, 'Sin datos');
    });

    test('parsea historial de estados', () {
      final json = _fullOrderJson()
        ..['order_status_history'] = [
          {'status': 'created', 'changed_at': '2026-01-01T10:00:00Z'},
          {'status': 'confirmed', 'changed_at': '2026-01-01T10:05:00Z'},
        ];
      expect(OrderMapper.fromJson(json).statusHistory, hasLength(2));
    });
  });

  // ── OrderMapper serializers ───────────────────────────────────────────────

  group('OrderMapper — serializers públicos', () {
    test('serializeDeliveryMode convierte camelCase a snake_case', () {
      expect(
        OrderMapper.serializeDeliveryMode(DeliveryMode.externalDriver),
        'external_driver',
      );
      expect(
        OrderMapper.serializeDeliveryMode(DeliveryMode.ownDelivery),
        'own_delivery',
      );
      expect(
        OrderMapper.serializeDeliveryMode(DeliveryMode.pickupAtStore),
        'pickup_at_store',
      );
    });

    test('serializeDeliveryMethod convierte camelCase a snake_case', () {
      expect(
        OrderMapper.serializeDeliveryMethod(OrderDeliveryMethod.pickup),
        'pickup',
      );
      expect(
        OrderMapper.serializeDeliveryMethod(OrderDeliveryMethod.storeDelivery),
        'store_delivery',
      );
      expect(
        OrderMapper.serializeDeliveryMethod(
          OrderDeliveryMethod.externalDelivery,
        ),
        'external_delivery',
      );
    });

    test('serializePaymentMethod devuelve valores SQL correctos', () {
      expect(OrderMapper.serializePaymentMethod(PaymentMethod.cash), 'cash');
      expect(
        OrderMapper.serializePaymentMethod(PaymentMethod.transfer),
        'transfer',
      );
    });

    test('serializeOrderStatus convierte todos los estados a snake_case', () {
      expect(
        OrderMapper.serializeOrderStatus(OrderStatus.readyForPickup),
        'ready_for_pickup',
      );
      expect(
        OrderMapper.serializeOrderStatus(OrderStatus.lookingForDriver),
        'looking_for_driver',
      );
      expect(
        OrderMapper.serializeOrderStatus(OrderStatus.noDriversAvailable),
        'no_drivers_available',
      );
      expect(
        OrderMapper.serializeOrderStatus(OrderStatus.driverAssigned),
        'driver_assigned',
      );
      expect(
        OrderMapper.serializeOrderStatus(OrderStatus.inDelivery),
        'in_delivery',
      );
    });
  });

  group('OrderMapper.toCreateRpcPayload', () {
    test('no incluye customer_id (lo toma auth.uid() en la función SQL)', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _baseOrder(),
        returnedContainers: 0,
      );
      expect(
        payload.containsKey('p_customer_id'),
        isFalse,
        reason: 'customer_id lo lee auth.uid() en la función SQL',
      );
    });

    test('incluye store_id, dirección, returned_containers y distance_km', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _baseOrder(),
        returnedContainers: 2,
        deliveryDistanceKm: 4.5,
      );
      expect(payload['p_store_id'], 'uuid-store-01');
      expect(payload['p_delivery_address'], 'Av. Central 123');
      expect(payload['p_returned_containers'], 2);
      expect(payload['p_delivery_distance_km'], 4.5);
      // No debe contener importes calculados por Flutter
      expect(
        payload.containsKey('p_items_subtotal'),
        isFalse,
        reason: 'el servidor calcula todos los importes',
      );
      expect(
        payload.containsKey('p_total'),
        isFalse,
        reason: 'el servidor calcula el total',
      );
    });

    test('p_items solo contiene product_id y quantity', () {
      final order = _baseOrderWithItem();
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: 0,
        deliveryDistanceKm: 3.0,
      );
      final items = payload['p_items'] as List;
      expect(items, hasLength(1));
      expect(items[0]['product_id'], 'uuid-prod-01');
      expect(items[0]['quantity'], 6);
      // No debe incluir precios calculados en Flutter
      expect(
        items[0].containsKey('frozen_unit_price'),
        isFalse,
        reason: 'el servidor congela el precio desde products',
      );
      expect(
        items[0].containsKey('product_name'),
        isFalse,
        reason: 'el servidor lee el nombre desde products',
      );
    });

    test('p_payment_method es null cuando no se seleccionó método', () {
      final order = _baseOrder(); // sin paymentMethod
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: 0,
      );
      expect(payload['p_payment_method'], isNull);
    });
  });

  group('OrderMapper.toStatusRpcPayload', () {
    test('contiene p_order_id y p_status en snake_case', () {
      final payload = OrderMapper.toStatusRpcPayload(
        'uuid-order-01',
        OrderStatus.confirmed,
      );
      expect(payload['p_order_id'], 'uuid-order-01');
      expect(payload['p_status'], 'confirmed');
    });

    test('snake_case correcto para estados compuestos', () {
      final payload = OrderMapper.toStatusRpcPayload(
        'uuid-order-01',
        OrderStatus.readyForPickup,
      );
      expect(payload['p_status'], 'ready_for_pickup');
    });
  });

  // ── Casos de uso con InMemory ─────────────────────────────────────────────

  group('CreateOrderUseCase (InMemory)', () {
    late InMemoryOrderRepository repo;
    late CreateOrderUseCase create;

    setUp(() {
      repo = InMemoryOrderRepository();
      create = CreateOrderUseCase(
        repository: repo,
        generateOrderId: () => 'ord-test-01',
      );
    });

    test('crea pedido y lo almacena', () async {
      final input = CreateOrderInput.fromCart(
        customerId: 'uuid-customer-01',
        deliveryAddress: 'Av. Central 123',
        cart: _sampleCart(),
        deliveryMethod: OrderDeliveryMethod.externalDelivery,
        paymentMethod: PaymentMethod.cash,
      );
      final r = await create(input);
      expect(r.isSuccess, isTrue);
      expect(r.dataOrNull?.customerId, 'uuid-customer-01');
      expect(r.dataOrNull?.paymentStatus, PaymentStatus.pending);
    });

    test('paymentStatus es pending al crear', () async {
      final input = CreateOrderInput.fromCart(
        customerId: 'uuid-customer-01',
        deliveryAddress: 'Calle 1',
        cart: _sampleCart(),
        deliveryMethod: OrderDeliveryMethod.pickup,
        paymentMethod: PaymentMethod.cash,
      );
      final r = await create(input);
      expect(r.dataOrNull?.paymentStatus, PaymentStatus.pending);
    });
  });

  group('ConfirmOrderUseCase y RejectOrderUseCase (InMemory)', () {
    late InMemoryOrderRepository repo;

    setUp(() {
      repo = InMemoryOrderRepository();
    });

    Future<Order> createSample() async {
      final r =
          await CreateOrderUseCase(
            repository: repo,
            generateOrderId: () => 'ord-cr-01',
          )(
            CreateOrderInput.fromCart(
              customerId: 'cust-01',
              deliveryAddress: 'Calle',
              cart: _sampleCart(),
              deliveryMethod: OrderDeliveryMethod.externalDelivery,
              paymentMethod: PaymentMethod.cash,
            ),
          );
      return r.dataOrNull!;
    }

    test('ConfirmOrderUseCase cambia estado a confirmed', () async {
      await createSample();
      final r = await ConfirmOrderUseCase(repo)(
        const ConfirmOrderInput(orderId: 'ord-cr-01', storeId: 'uuid-store-01'),
      );
      expect(r.dataOrNull?.status, OrderStatus.confirmed);
    });

    test('RejectOrderUseCase cambia estado a rejected con motivo', () async {
      await createSample();
      final r = await RejectOrderUseCase(repo)(
        const RejectOrderInput(
          orderId: 'ord-cr-01',
          storeId: 'uuid-store-01',
          reason: 'Producto no disponible',
        ),
      );
      expect(r.dataOrNull?.status, OrderStatus.rejected);
      expect(r.dataOrNull?.rejectionReason, 'Producto no disponible');
    });

    test('falla si la tienda no coincide', () async {
      await createSample();
      final r = await ConfirmOrderUseCase(repo)(
        const ConfirmOrderInput(orderId: 'ord-cr-01', storeId: 'otra-tienda'),
      );
      expect(r.isFailure, isTrue);
    });
  });

  group('CancelOrderUseCase (InMemory)', () {
    test('cliente puede cancelar su propio pedido', () async {
      final repo = InMemoryOrderRepository();
      await CreateOrderUseCase(
        repository: repo,
        generateOrderId: () => 'ord-can-01',
      )(
        CreateOrderInput.fromCart(
          customerId: 'cust-01',
          deliveryAddress: 'Calle',
          cart: _sampleCart(),
          deliveryMethod: OrderDeliveryMethod.externalDelivery,
          paymentMethod: PaymentMethod.cash,
        ),
      );
      final r = await CancelOrderUseCase(repo)(
        orderId: 'ord-can-01',
        customerId: 'cust-01',
      );
      expect(r.dataOrNull?.status, OrderStatus.cancelled);
    });

    test('falla si el cliente no es el propietario', () async {
      final repo = InMemoryOrderRepository();
      await CreateOrderUseCase(
        repository: repo,
        generateOrderId: () => 'ord-can-02',
      )(
        CreateOrderInput.fromCart(
          customerId: 'cust-01',
          deliveryAddress: 'Calle',
          cart: _sampleCart(),
          deliveryMethod: OrderDeliveryMethod.pickup,
          paymentMethod: PaymentMethod.cash,
        ),
      );
      final r = await CancelOrderUseCase(repo)(
        orderId: 'ord-can-02',
        customerId: 'otro-cliente',
      );
      expect(r.isFailure, isTrue);
    });
  });

  group('GetCustomerOrdersUseCase / GetStoreOrdersUseCase (InMemory)', () {
    test('devuelve pedidos del cliente', () async {
      final repo = InMemoryOrderRepository();
      await _insertOrder(repo, 'ord-1', 'cust-A', 'store-X');
      await _insertOrder(repo, 'ord-2', 'cust-B', 'store-X');
      final r = await GetCustomerOrdersUseCase(repo)('cust-A');
      expect(r.dataOrNull, hasLength(1));
      expect(r.dataOrNull!.first.customerId, 'cust-A');
    });

    test('devuelve pedidos de la tienda', () async {
      final repo = InMemoryOrderRepository();
      await _insertOrder(repo, 'ord-3', 'cust-A', 'store-Y');
      await _insertOrder(repo, 'ord-4', 'cust-A', 'store-Z');
      final r = await GetStoreOrdersUseCase(repo)('store-Y');
      expect(r.dataOrNull, hasLength(1));
      expect(r.dataOrNull!.first.storeId, 'store-Y');
    });
  });
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Map<String, dynamic> _fullOrderJson() => {
  'id': 'uuid-order-01',
  'customer_id': 'uuid-customer-01',
  'store_id': 'uuid-store-01',
  'status': 'created',
  'delivery_mode': 'external_driver',
  'delivery_method': 'external_delivery',
  'payment_method': 'cash',
  'payment_status': 'pending',
  'delivery_address': 'Av. Central 123',
  'items_subtotal': 15.00,
  'containers_fee': 0.50,
  'delivery_fee': 3.50,
  'total': 19.00,
  'rejection_reason': null,
  'confirmed_at': null,
  'created_at': '2026-01-01T10:00:00Z',
  'updated_at': '2026-01-01T10:00:00Z',
  'order_items': <dynamic>[],
  'order_status_history': <dynamic>[],
};

Order _baseOrder() => Order(
  id: 'ord-test',
  customerId: 'uuid-customer-01',
  storeId: 'uuid-store-01',
  items: const [
    OrderItem(
      productId: 'p1',
      productName: 'Agua',
      frozenUnitPrice: 1.0,
      quantity: 1,
    ),
  ],
  status: OrderStatus.created,
  deliveryMode: DeliveryMode.externalDriver,
  deliveryAddress: 'Av. Central 123',
  createdAt: DateTime(2026),
);

Order _baseOrderWithItem() => Order(
  id: 'ord-test',
  customerId: 'uuid-customer-01',
  storeId: 'uuid-store-01',
  items: const [
    OrderItem(
      productId: 'uuid-prod-01',
      productName: 'Cerveza',
      frozenUnitPrice: 2.50,
      quantity: 6,
    ),
  ],
  status: OrderStatus.created,
  deliveryMode: DeliveryMode.externalDriver,
  deliveryAddress: 'Av. Central 123',
  createdAt: DateTime(2026),
);

Cart _sampleCart() {
  final item = CartItem(
    productId: 'uuid-prod-01',
    productName: 'Cerveza',
    unitPrice: 2.50,
    quantity: 6,
  );
  return Cart(storeId: 'uuid-store-01', items: [item]);
}

Future<void> _insertOrder(
  InMemoryOrderRepository repo,
  String id,
  String customerId,
  String storeId,
) async {
  await repo.createOrder(
    Order(
      id: id,
      customerId: customerId,
      storeId: storeId,
      items: const [
        OrderItem(
          productId: 'p',
          productName: 'X',
          frozenUnitPrice: 1.0,
          quantity: 1,
        ),
      ],
      status: OrderStatus.created,
      deliveryMode: DeliveryMode.externalDriver,
      deliveryAddress: 'Calle 1',
      createdAt: DateTime(2026),
    ),
  );
}
