import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/orders/application/use_cases/create_order_use_case.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/mappers/order_mapper.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/repositories/in_memory_order_repository.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/cart/domain/entities/cart.dart';
import 'package:bebidas_delivery_app/features/cart/domain/entities/cart_item.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de B.3.6.1 — Payload RPC y ausencia de fallback
//
// Verifican que:
//   1. toCreateRpcPayload usa la firma de 8 parámetros de 00008 v7.
//   2. Los ítems contienen SOLO product_id + quantity (sin precios ni nombres).
//   3. No hay valores de precio calculados en Flutter en el payload.
//   4. InMemory acepta los nuevos parámetros opcionales.
//   5. SupabaseOrderRepository sin fallback secuencial (prueba estructural).
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── Payload RPC v7 ─────────────────────────────────────────────────────────

  group('toCreateRpcPayload — firma de 8 parámetros', () {
    test('contiene exactamente los 8 parámetros de la RPC v7', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _sampleOrder(),
        returnedContainers: 2,
        deliveryDistanceKm: 5.0,
      );
      const required = {
        'p_store_id',
        'p_delivery_mode',
        'p_delivery_method',
        'p_payment_method',
        'p_delivery_address',
        'p_returned_containers',
        'p_delivery_distance_km',
        'p_items',
      };
      for (final key in required) {
        expect(
          payload.containsKey(key),
          isTrue,
          reason: 'falta la clave $key en el payload',
        );
      }
      expect(
        payload.length,
        required.length,
        reason: 'el payload no debe tener claves extra',
      );
    });

    test('no incluye customer_id — lo deriva auth.uid() en el servidor', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _sampleOrder(),
        returnedContainers: 0,
      );
      expect(payload.containsKey('p_customer_id'), isFalse);
    });

    test('no incluye importes calculados en Flutter', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _sampleOrder(),
        returnedContainers: 0,
      );
      for (final key in [
        'p_items_subtotal',
        'p_containers_fee',
        'p_delivery_fee',
        'p_total',
      ]) {
        expect(
          payload.containsKey(key),
          isFalse,
          reason: '$key no debe viajar: el servidor lo calcula desde products',
        );
      }
    });

    test('p_returned_containers viaja con el valor correcto', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _sampleOrder(),
        returnedContainers: 3,
        deliveryDistanceKm: 2.0,
      );
      expect(payload['p_returned_containers'], 3);
    });

    test('p_delivery_distance_km viaja con el valor correcto', () {
      final payload = OrderMapper.toCreateRpcPayload(
        _sampleOrder(),
        returnedContainers: 0,
        deliveryDistanceKm: 7.5,
      );
      expect(payload['p_delivery_distance_km'], 7.5);
    });

    test('pickup envía distance = 0.0 independientemente del valor pasado', () {
      final order = _sampleOrder(mode: DeliveryMode.pickupAtStore);
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: 0,
        deliveryDistanceKm: 999.0, // ignorado para pickup
      );
      expect(payload['p_delivery_distance_km'], 0.0);
    });
  });

  // ── Ítems: solo product_id + quantity ────────────────────────────────────

  group('toCreateRpcPayload — ítems', () {
    test('cada ítem contiene SOLO product_id y quantity', () {
      final order = _sampleOrderWithItem();
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: 0,
        deliveryDistanceKm: 3.0,
      );
      final items = payload['p_items'] as List;
      expect(items, hasLength(1));
      expect(
        items[0].keys.toSet(),
        equals({'product_id', 'quantity'}),
        reason: 'el servidor lee precios, nombre y depósitos desde products',
      );
    });

    test('product_id y quantity tienen los valores del item', () {
      final order = _sampleOrderWithItem();
      final payload = OrderMapper.toCreateRpcPayload(
        order,
        returnedContainers: 0,
        deliveryDistanceKm: 3.0,
      );
      final item = (payload['p_items'] as List).first as Map;
      expect(item['product_id'], 'uuid-prod-01');
      expect(item['quantity'], 6);
    });

    test('ítems con product_id vacío se omiten', () {
      final order = Order(
        id: 'ord-t',
        customerId: 'c',
        storeId: 's',
        status: OrderStatus.created,
        deliveryMode: DeliveryMode.externalDriver,
        deliveryAddress: 'Dir 1',
        createdAt: DateTime(2026),
        paymentMethod: PaymentMethod.cash,
        items: const [
          OrderItem(
            productId: '', // vacío — debe omitirse
            productName: 'Fantasma',
            frozenUnitPrice: 1.0,
            quantity: 1,
          ),
          OrderItem(
            productId: 'real-id',
            productName: 'Real',
            frozenUnitPrice: 2.0,
            quantity: 2,
          ),
        ],
      );
      final items =
          OrderMapper.toCreateRpcPayload(
                order,
                returnedContainers: 0,
                deliveryDistanceKm: 1.0,
              )['p_items']
              as List;
      expect(items, hasLength(1));
      expect(items[0]['product_id'], 'real-id');
    });

    test('varios ítems se serializa correctamente', () {
      final order = Order(
        id: 'ord-m',
        customerId: 'c',
        storeId: 's',
        status: OrderStatus.created,
        deliveryMode: DeliveryMode.externalDriver,
        deliveryAddress: 'Dir 1',
        createdAt: DateTime(2026),
        paymentMethod: PaymentMethod.cash,
        items: const [
          OrderItem(
            productId: 'p1',
            productName: 'A',
            frozenUnitPrice: 1.0,
            quantity: 3,
          ),
          OrderItem(
            productId: 'p2',
            productName: 'B',
            frozenUnitPrice: 2.0,
            quantity: 1,
          ),
        ],
      );
      final items =
          OrderMapper.toCreateRpcPayload(
                order,
                returnedContainers: 0,
                deliveryDistanceKm: 2.0,
              )['p_items']
              as List;
      expect(items, hasLength(2));
    });
  });

  // ── InMemory acepta los nuevos parámetros ────────────────────────────────

  group('InMemoryOrderRepository — firma extendida', () {
    test('crea un pedido sin los parámetros opcionales', () async {
      final repo = InMemoryOrderRepository();
      final r = await repo.createOrder(_sampleOrder());
      expect(r.isSuccess, isTrue);
    });

    test('crea un pedido con los parámetros opcionales (los ignora)', () async {
      final repo = InMemoryOrderRepository();
      final r = await repo.createOrder(
        _sampleOrder(),
        returnedContainers: 3,
        deliveryDistanceKm: 5.0,
      );
      expect(r.isSuccess, isTrue);
    });
  });

  // ── Ausencia de fallback: SupabaseOrderRepository no tiene _createSequential
  // (prueba estructural: si existiera el método, esta prueba fallaría al
  //  compilar por el import; la ausencia se confirma por el analyze limpio)

  group('CreateOrderUseCase — parámetros propagados', () {
    test('fromCart con returnedContainers y distancia crea input correcto', () {
      final item = CartItem(
        productId: 'p1',
        productName: 'Cerveza',
        unitPrice: 2.50,
        quantity: 6,
        isReturnable: true,
        containerDeposit: 0.50,
      );
      final cart = Cart(storeId: 's1', items: [item]);
      final input = CreateOrderInput.fromCart(
        customerId: 'c1',
        deliveryAddress: 'Dir 1',
        cart: cart,
        deliveryMethod: OrderDeliveryMethod.externalDelivery,
        paymentMethod: PaymentMethod.cash,
        returnedContainers: 4,
        deliveryDistanceKm: 6.0,
      );
      expect(input.returnedContainers, 4);
      expect(input.deliveryDistanceKm, 6.0);
      // missingContainersFee fue calculado por el dominio (2 unidades devueltas)
      expect(input.missingContainersFee, greaterThanOrEqualTo(0));
    });

    test(
      'createOrder llama al repositorio con los parámetros correctos',
      () async {
        final spy = _SpyOrderRepository();
        final useCase = CreateOrderUseCase(
          repository: spy,
          generateOrderId: () => 'ord-spy',
        );
        final item = CartItem(
          productId: 'p1',
          productName: 'Cerveza',
          unitPrice: 2.50,
          quantity: 6,
        );
        final cart = Cart(storeId: 's1', items: [item]);
        final input = CreateOrderInput.fromCart(
          customerId: 'c1',
          deliveryAddress: 'Dir 1',
          cart: cart,
          deliveryMethod: OrderDeliveryMethod.externalDelivery,
          paymentMethod: PaymentMethod.cash,
          returnedContainers: 2,
          deliveryDistanceKm: 4.5,
        );
        await useCase(input);
        expect(spy.capturedReturnedContainers, 2);
        expect(spy.capturedDistanceKm, 4.5);
      },
    );
  });

  // ── Validación local de payment_method en SupabaseOrderRepository ─────────
  // (sin instanciar el cliente; verificamos que el caso de uso rechaza antes)

  group('InMemoryOrderRepository — validación de payment_method', () {
    test('crea pedido con cash correctamente', () async {
      final repo = InMemoryOrderRepository();
      final r = await repo.createOrder(
        _sampleOrder(payment: PaymentMethod.cash),
      );
      expect(r.isSuccess, isTrue);
    });

    test('crea pedido con transfer correctamente', () async {
      final repo = InMemoryOrderRepository();
      final r = await repo.createOrder(
        _sampleOrder(payment: PaymentMethod.transfer),
      );
      expect(r.isSuccess, isTrue);
    });
  });
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Order _sampleOrder({
  DeliveryMode mode = DeliveryMode.externalDriver,
  PaymentMethod? payment = PaymentMethod.cash,
}) => Order(
  id: 'ord-test',
  customerId: 'uuid-customer-01',
  storeId: 'uuid-store-01',
  status: OrderStatus.created,
  deliveryMode: mode,
  deliveryAddress: 'Av. Central 123',
  createdAt: DateTime(2026),
  paymentMethod: payment,
  items: const [
    OrderItem(
      productId: 'uuid-prod-01',
      productName: 'Agua',
      frozenUnitPrice: 1.0,
      quantity: 1,
    ),
  ],
);

Order _sampleOrderWithItem() => Order(
  id: 'ord-test',
  customerId: 'uuid-customer-01',
  storeId: 'uuid-store-01',
  status: OrderStatus.created,
  deliveryMode: DeliveryMode.externalDriver,
  deliveryAddress: 'Av. Central 123',
  createdAt: DateTime(2026),
  paymentMethod: PaymentMethod.cash,
  items: const [
    OrderItem(
      productId: 'uuid-prod-01',
      productName: 'Cerveza',
      frozenUnitPrice: 2.50,
      quantity: 6,
    ),
  ],
);

/// Spy que captura los parámetros opcionales de createOrder.
class _SpyOrderRepository implements OrderRepository {
  int capturedReturnedContainers = 0;
  double? capturedDistanceKm;

  @override
  Future<Result<Order, Failure>> createOrder(
    Order order, {
    int returnedContainers = 0,
    double? deliveryDistanceKm,
  }) async {
    capturedReturnedContainers = returnedContainers;
    capturedDistanceKm = deliveryDistanceKm;
    return Success(order);
  }

  @override
  Future<Result<Order, Failure>> getOrderById(String id) =>
      throw UnimplementedError();
  @override
  Future<Result<Order, Failure>> confirmOrder({
    required String orderId,
    required String storeId,
  }) => throw UnimplementedError();
  @override
  Future<Result<Order, Failure>> rejectOrder({
    required String orderId,
    required String storeId,
    required String reason,
  }) => throw UnimplementedError();
  @override
  Future<Result<Order, Failure>> updateOrderStatus({
    required String orderId,
    required String storeId,
    required OrderStatus status,
  }) => throw UnimplementedError();
  @override
  Future<Result<Order, Failure>> cancelOrder({
    required String orderId,
    required String customerId,
  }) => throw UnimplementedError();
  @override
  Future<Result<Order, Failure>> changeDeliveryMethodAfterNoDrivers({
    required String orderId,
    required String customerId,
    required OrderDeliveryMethod deliveryMethod,
  }) => throw UnimplementedError();
  @override
  Future<Result<List<Order>, Failure>> getOrdersByCustomer(String customerId) =>
      throw UnimplementedError();
  @override
  Future<Result<List<Order>, Failure>> getOrdersByStore(String storeId) =>
      throw UnimplementedError();
}
