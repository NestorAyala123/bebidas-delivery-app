import '../../../delivery/domain/entities/delivery_mode.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_item.dart';
import '../../domain/entities/order_status.dart';
import '../../domain/entities/payment_method.dart';
import '../../domain/entities/payment_status.dart';

/// Convierte entre el JSON de Supabase y las entidades [Order] / [OrderItem].
///
/// Columnas de `orders`:
///   id, customer_id, store_id, status, delivery_mode, delivery_method,
///   payment_method (nullable), payment_status, delivery_address,
///   items_subtotal, containers_fee, delivery_fee, total,
///   rejection_reason (nullable), confirmed_at (nullable),
///   created_at, updated_at
///
/// Columnas de `order_items`:
///   id, order_id, product_id (nullable), product_name, frozen_unit_price,
///   quantity, is_returnable, container_deposit_price, created_at
///
/// Columnas de `order_status_history`:
///   id, order_id, status, changed_at
///
/// Enums SQL → Dart: todos los valores SQL son snake_case; los Dart son camelCase.
/// La conversión se hace aquí; las entidades de dominio no conocen SQL.
class OrderMapper {
  OrderMapper._();

  // ── Supabase → Dart (Order con items incluidos) ──────────────────────────

  /// Construye un [Order] desde la fila JSON de Supabase.
  /// Espera que [json] tenga la clave `order_items` como lista (JOIN o select anidado).
  /// Si `order_status_history` está presente, también se parsea.
  static Order fromJson(Map<String, dynamic> json) {
    final rawItems = json['order_items'] as List<dynamic>? ?? const [];
    final rawHistory =
        json['order_status_history'] as List<dynamic>? ?? const [];
    final items = rawItems
        .map((e) => itemFromJson(e as Map<String, dynamic>))
        .toList();
    final history = rawHistory
        .map((e) => _statusChangeFromJson(e as Map<String, dynamic>))
        .toList();

    return Order(
      id: json['id'] as String,
      customerId: json['customer_id'] as String,
      storeId: json['store_id'] as String,
      status: _parseOrderStatus(json['status'] as String? ?? 'created'),
      deliveryMode: _parseDeliveryMode(
        json['delivery_mode'] as String? ?? 'external_driver',
      ),
      deliveryMethod: _parseDeliveryMethod(
        json['delivery_method'] as String? ?? 'external_delivery',
      ),
      paymentMethod: _parsePaymentMethod(json['payment_method'] as String?),
      paymentStatus: _parsePaymentStatus(
        json['payment_status'] as String? ?? 'pending',
      ),
      deliveryAddress: json['delivery_address'] as String? ?? '',
      missingContainersFee: _parseDouble(json['containers_fee']),
      deliveryFee: _parseDouble(json['delivery_fee']),
      items: items.isEmpty ? [_placeholderItem()] : items,
      createdAt: _parseTimestamp(json['created_at']),
      confirmedAt: json['confirmed_at'] != null
          ? _parseTimestamp(json['confirmed_at'])
          : null,
      rejectionReason: json['rejection_reason'] as String?,
      statusHistory: history,
    );
  }

  /// Parsea un ítem desde la fila JSON de `order_items`.
  static OrderItem itemFromJson(Map<String, dynamic> json) => OrderItem(
    productId: json['product_id'] as String? ?? '',
    productName: json['product_name'] as String? ?? '',
    frozenUnitPrice: _parseDouble(json['frozen_unit_price']),
    quantity: json['quantity'] as int? ?? 1,
    isReturnable: json['is_returnable'] as bool? ?? false,
    containerDepositPrice: _parseDouble(json['container_deposit_price']),
  );

  // ── Dart → Supabase (payload para la RPC create_order_with_items v7) ─────
  //
  /// Construye el payload para `public.create_order_with_items` (00008 v7).
  ///
  /// Firma de la RPC (8 parámetros, ninguno calculable en Flutter):
  ///   p_store_id, p_delivery_mode, p_delivery_method, p_payment_method,
  ///   p_delivery_address, p_returned_containers, p_delivery_distance_km,
  ///   p_items.
  ///
  /// Los ítems envían ÚNICAMENTE `product_id` y `quantity`: precios, nombres,
  /// depósitos y totales los calcula el servidor desde `products`. Nunca se
  /// envían importes calculados por el cliente.
  ///
  /// `customer_id` no viaja: la función SQL lo lee de `auth.uid()`.
  static Map<String, dynamic> toCreateRpcPayload(
    Order order, {
    required int returnedContainers,
    double? deliveryDistanceKm,
  }) => {
    'p_store_id': order.storeId,
    'p_delivery_mode': _serializeDeliveryMode(order.deliveryMode),
    'p_delivery_method': _serializeDeliveryMethod(order.deliveryMethod),
    'p_payment_method': order.paymentMethod == null
        ? null
        : _serializePaymentMethod(order.paymentMethod!),
    'p_delivery_address': order.deliveryAddress,
    'p_returned_containers': returnedContainers,
    'p_delivery_distance_km': order.isPickup ? 0.0 : deliveryDistanceKm,
    'p_items': order.items
        .where((item) => item.productId.trim().isNotEmpty)
        .map(
          (item) => {'product_id': item.productId, 'quantity': item.quantity},
        )
        .toList(),
  };

  // ── Payload para update_order_status RPC ─────────────────────────────────

  static Map<String, dynamic> toStatusRpcPayload(
    String orderId,
    OrderStatus status, {
    String? rejectionReason,
  }) => {
    'p_order_id': orderId,
    'p_status': _serializeOrderStatus(status),
    'p_rejection_reason': ?rejectionReason,
  };

  static Map<String, dynamic> toConfirmDispatchRpcPayload(
    String orderId, {
    double? distanceKm,
  }) => {
    'p_order_id': orderId,
    'p_distance_km': ?distanceKm,
  };

  // ── Parsers de ENUMs SQL → Dart ───────────────────────────────────────────

  static OrderStatus _parseOrderStatus(String raw) => switch (raw) {
    'confirmed' => OrderStatus.confirmed,
    'rejected' => OrderStatus.rejected,
    'preparing' => OrderStatus.preparing,
    'ready_for_pickup' => OrderStatus.readyForPickup,
    'picked_up' => OrderStatus.pickedUp,
    'ready_for_delivery' => OrderStatus.readyForDelivery,
    'looking_for_driver' => OrderStatus.lookingForDriver,
    'no_drivers_available' => OrderStatus.noDriversAvailable,
    'driver_assigned' => OrderStatus.driverAssigned,
    'in_delivery' => OrderStatus.inDelivery,
    'delivered' => OrderStatus.delivered,
    'cancelled' => OrderStatus.cancelled,
    _ => OrderStatus.created,
  };

  static DeliveryMode _parseDeliveryMode(String raw) => switch (raw) {
    'own_delivery' => DeliveryMode.ownDelivery,
    'pickup_at_store' => DeliveryMode.pickupAtStore,
    _ => DeliveryMode.externalDriver,
  };

  static OrderDeliveryMethod _parseDeliveryMethod(String raw) => switch (raw) {
    'pickup' => OrderDeliveryMethod.pickup,
    'store_delivery' => OrderDeliveryMethod.storeDelivery,
    _ => OrderDeliveryMethod.externalDelivery,
  };

  static PaymentMethod? _parsePaymentMethod(String? raw) => switch (raw) {
    'cash' => PaymentMethod.cash,
    'transfer' => PaymentMethod.transfer,
    _ => null,
  };

  static PaymentStatus _parsePaymentStatus(String raw) => switch (raw) {
    'submitted' => PaymentStatus.submitted,
    'under_review' => PaymentStatus.underReview,
    'paid' => PaymentStatus.paid,
    'rejected' => PaymentStatus.rejected,
    'refunded' => PaymentStatus.refunded,
    _ => PaymentStatus.pending,
  };

  // ── Serializers de ENUMs Dart → SQL (públicos para uso en repository) ────

  static String serializeDeliveryMode(DeliveryMode m) =>
      _serializeDeliveryMode(m);
  static String serializeDeliveryMethod(OrderDeliveryMethod m) =>
      _serializeDeliveryMethod(m);
  static String serializePaymentMethod(PaymentMethod m) =>
      _serializePaymentMethod(m);
  static String serializeOrderStatus(OrderStatus s) => _serializeOrderStatus(s);

  // ── Serializers privados ──────────────────────────────────────────────────

  static String _serializeOrderStatus(OrderStatus s) => switch (s) {
    OrderStatus.created => 'created',
    OrderStatus.confirmed => 'confirmed',
    OrderStatus.rejected => 'rejected',
    OrderStatus.preparing => 'preparing',
    OrderStatus.readyForPickup => 'ready_for_pickup',
    OrderStatus.pickedUp => 'picked_up',
    OrderStatus.readyForDelivery => 'ready_for_delivery',
    OrderStatus.lookingForDriver => 'looking_for_driver',
    OrderStatus.noDriversAvailable => 'no_drivers_available',
    OrderStatus.driverAssigned => 'driver_assigned',
    OrderStatus.inDelivery => 'in_delivery',
    OrderStatus.delivered => 'delivered',
    OrderStatus.cancelled => 'cancelled',
  };

  static String _serializeDeliveryMode(DeliveryMode m) => switch (m) {
    DeliveryMode.ownDelivery => 'own_delivery',
    DeliveryMode.externalDriver => 'external_driver',
    DeliveryMode.pickupAtStore => 'pickup_at_store',
  };

  static String _serializeDeliveryMethod(OrderDeliveryMethod m) => switch (m) {
    OrderDeliveryMethod.pickup => 'pickup',
    OrderDeliveryMethod.storeDelivery => 'store_delivery',
    OrderDeliveryMethod.externalDelivery => 'external_delivery',
  };

  static String _serializePaymentMethod(PaymentMethod m) => switch (m) {
    PaymentMethod.cash => 'cash',
    PaymentMethod.transfer => 'transfer',
  };

  // ── Conversores de tipos primitivos ──────────────────────────────────────

  static double _parseDouble(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0.0;
    return 0.0;
  }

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

  static OrderStatusChange _statusChangeFromJson(Map<String, dynamic> json) =>
      OrderStatusChange(
        status: _parseOrderStatus(json['status'] as String? ?? 'created'),
        changedAt: _parseTimestamp(json['changed_at']),
      );

  /// Item de relleno para cuando el backend no devuelve ítems (no debería ocurrir).
  /// Lanza si se usa en lógica de negocio real.
  static OrderItem _placeholderItem() => const OrderItem(
    productId: '',
    productName: 'Sin datos',
    frozenUnitPrice: 0.0,
    quantity: 1,
  );
}
