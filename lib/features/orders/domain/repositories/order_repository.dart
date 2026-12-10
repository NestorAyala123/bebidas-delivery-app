import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../entities/order.dart';
import '../entities/order_delivery_method.dart';
import '../entities/order_status.dart';

abstract class OrderRepository {
  /// Crea un pedido.
  ///
  /// [returnedContainers]: envases retornables que el cliente devuelve al
  /// recibir (RN05). En la implementación Supabase la RPC
  /// `create_order_with_items` lo usa para calcular el depósito faltante
  /// en el servidor; las implementaciones locales lo ignoran porque el
  /// importe ya viene congelado en [order.missingContainersFee].
  ///
  /// [deliveryDistanceKm]: distancia de entrega en km. Obligatoria para
  /// modalidades con envío en la RPC (el servidor calcula la tarifa con
  /// $1.50 + $0.50/km); irrelevante para retiro en local.
  Future<Result<Order, Failure>> createOrder(
    Order order, {
    int returnedContainers = 0,
    double? deliveryDistanceKm,
  });

  Future<Result<Order, Failure>> getOrderById(String orderId);
  Future<Result<Order, Failure>> confirmOrder({
    required String orderId,
    required String storeId,
  });
  Future<Result<Order, Failure>> rejectOrder({
    required String orderId,
    required String storeId,
    required String reason,
  });
  Future<Result<Order, Failure>> updateOrderStatus({
    required String orderId,
    required String storeId,
    required OrderStatus status,
  });
  Future<Result<Order, Failure>> cancelOrder({
    required String orderId,
    required String customerId,
  });
  Future<Result<Order, Failure>> changeDeliveryMethodAfterNoDrivers({
    required String orderId,
    required String customerId,
    required OrderDeliveryMethod deliveryMethod,
  });
  Future<Result<List<Order>, Failure>> getOrdersByCustomer(String customerId);
  Future<Result<List<Order>, Failure>> getOrdersByStore(String storeId);
}
