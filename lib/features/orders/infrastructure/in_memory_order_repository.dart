import '../../../../core/errors/exceptions.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../domain/entities/order.dart';
import '../domain/entities/order_delivery_method.dart';
import '../domain/entities/order_status.dart';
import '../domain/repositories/order_repository.dart';

/// In-memory implementation of [OrderRepository] for prototypes and state persistence.
class InMemoryOrderRepository implements OrderRepository {
  final Map<String, Order> _orders = {};
  final DateTime Function() _now;

  InMemoryOrderRepository([
    List<Order>? initialOrders,
    DateTime Function()? now,
  ]) : _now = now ?? DateTime.now {
    if (initialOrders != null) {
      for (final order in initialOrders) {
        _orders[order.id] = order;
      }
    }
  }

  @override
  Future<Result<Order, Failure>> getOrderById(String orderId) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    return Success(order);
  }

  @override
  Future<Result<Order, Failure>> createOrder(
    Order order, {
    int returnedContainers = 0,
    double? deliveryDistanceKm,
  }) async {
    if (_orders.containsKey(order.id)) {
      return const FailureResult(
        BusinessRuleFailure('Ya existe un pedido con este identificador.'),
      );
    }
    _orders[order.id] = order;
    return Success(order);
  }

  @override
  Future<Result<Order, Failure>> confirmOrder({
    required String orderId,
    required String storeId,
  }) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    if (order.storeId != storeId.trim()) {
      return const FailureResult(
        UnauthorizedFailure('No autorizado para gestionar este pedido.'),
      );
    }
    try {
      final confirmedAt = _now();
      final confirmed = order.copyWithStatus(
        OrderStatus.confirmed,
        confirmedAt: confirmedAt,
        changedAt: confirmedAt,
      );
      _orders[confirmed.id] = confirmed;
      return Success(confirmed);
    } on DomainException catch (error) {
      return FailureResult(BusinessRuleFailure(error.message));
    }
  }

  @override
  Future<Result<Order, Failure>> rejectOrder({
    required String orderId,
    required String storeId,
    required String reason,
  }) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    if (order.storeId != storeId.trim()) {
      return const FailureResult(
        UnauthorizedFailure('No autorizado para gestionar este pedido.'),
      );
    }
    if (reason.trim().isEmpty) {
      return const FailureResult(
        ValidationFailure('Debe indicar el motivo del rechazo.'),
      );
    }
    try {
      final rejected = order.copyWithStatus(
        OrderStatus.rejected,
        rejectionReason: reason,
        changedAt: _now(),
      );
      _orders[rejected.id] = rejected;
      return Success(rejected);
    } on DomainException catch (error) {
      return FailureResult(BusinessRuleFailure(error.message));
    }
  }

  @override
  Future<Result<Order, Failure>> updateOrderStatus({
    required String orderId,
    required String storeId,
    required OrderStatus status,
  }) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    if (order.storeId != storeId.trim()) {
      return const FailureResult(
        UnauthorizedFailure('No autorizado para gestionar este pedido.'),
      );
    }
    if (status == OrderStatus.created ||
        status == OrderStatus.confirmed ||
        status == OrderStatus.rejected ||
        status == OrderStatus.cancelled) {
      return const FailureResult(
        ValidationFailure('Este estado requiere una operación específica.'),
      );
    }

    try {
      final updated = order.copyWithStatus(status, changedAt: _now());
      _orders[updated.id] = updated;
      return Success(updated);
    } on DomainException catch (error) {
      return FailureResult(BusinessRuleFailure(error.message));
    }
  }

  @override
  Future<Result<Order, Failure>> cancelOrder({
    required String orderId,
    required String customerId,
  }) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    if (order.customerId != customerId.trim()) {
      return const FailureResult(
        UnauthorizedFailure('No autorizado para cancelar este pedido.'),
      );
    }
    try {
      final cancelled = order.copyWithStatus(
        OrderStatus.cancelled,
        changedAt: _now(),
      );
      _orders[cancelled.id] = cancelled;
      return Success(cancelled);
    } on DomainException catch (error) {
      return FailureResult(BusinessRuleFailure(error.message));
    }
  }

  @override
  Future<Result<Order, Failure>> changeDeliveryMethodAfterNoDrivers({
    required String orderId,
    required String customerId,
    required OrderDeliveryMethod deliveryMethod,
  }) async {
    final order = _orders[orderId.trim()];
    if (order == null) {
      return const FailureResult(NotFoundFailure('Pedido no encontrado.'));
    }
    if (order.customerId != customerId.trim()) {
      return const FailureResult(
        UnauthorizedFailure('No autorizado para modificar este pedido.'),
      );
    }
    try {
      final updated = order.useAlternativeDeliveryMethod(
        deliveryMethod,
        changedAt: _now(),
      );
      _orders[updated.id] = updated;
      return Success(updated);
    } on DomainException catch (error) {
      return FailureResult(BusinessRuleFailure(error.message));
    }
  }

  @override
  Future<Result<List<Order>, Failure>> getOrdersByCustomer(
    String customerId,
  ) async {
    final cleanId = customerId.trim();
    final customerOrders =
        _orders.values.where((o) => o.customerId == cleanId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Success(customerOrders);
  }

  @override
  Future<Result<List<Order>, Failure>> getOrdersByStore(String storeId) async {
    final cleanId = storeId.trim();
    final storeOrders =
        _orders.values.where((o) => o.storeId == cleanId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Success(storeOrders);
  }
}
