import '../../../../core/config/supabase_config.dart';
import '../../../../core/config/supabase_initializer.dart';
import '../../../../core/di/service_locator.dart';
import '../../stores/domain/repositories/store_repository.dart';
import '../application/use_cases/cancel_order_use_case.dart';
import '../application/use_cases/confirm_order_use_case.dart';
import '../application/use_cases/create_order_use_case.dart';
import '../application/use_cases/get_customer_orders_use_case.dart';
import '../application/use_cases/get_store_orders_use_case.dart';
import '../application/use_cases/order_delivery_alternatives_use_case.dart';
import '../application/use_cases/reject_order_use_case.dart';
import '../application/use_cases/update_order_status_use_case.dart';
import '../domain/repositories/order_repository.dart';
import '../infrastructure/repositories/in_memory_order_repository.dart';
import '../infrastructure/repositories/supabase_order_repository.dart';
import '../presentation/controllers/order_flow_controller.dart';
import '../presentation/order_flow_factory.dart';

/// Módulo de inyección de dependencias de Orders.
///
/// Registra [OrderRepository] como singleton único para toda la aplicación:
///   - [SupabaseOrderRepository] cuando [SupabaseConfig.isConfigured] es true.
///   - [InMemoryOrderRepository] como fallback en tests o sin credenciales.
class OrdersDi implements FeatureDiModule {
  @override
  void registerDependencies(ServiceLocator locator) {
    if (!locator.isRegistered<OrderRepository>()) {
      locator.registerLazySingleton<OrderRepository>(() {
        if (SupabaseConfig.isConfigured) {
          // Creación EXCLUSIVAMENTE via la RPC create_order_with_items
          // (00008 v7): no existe fallback a inserciones secuenciales.
          return SupabaseOrderRepository(SupabaseInitializer.client);
        }
        return InMemoryOrderRepository();
      });
    }

    if (!locator.isRegistered<CreateOrderUseCase>()) {
      locator.registerFactory<CreateOrderUseCase>(
        () => CreateOrderUseCase(
          repository: locator.get<OrderRepository>(),
          // Con Supabase, el UUID lo genera PostgreSQL; esta función se usa
          // solo con InMemory (en tests) donde el ID es necesario localmente.
          generateOrderId: () =>
              'ORD-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
        ),
      );
    }

    if (!locator.isRegistered<GetCustomerOrdersUseCase>()) {
      locator.registerFactory<GetCustomerOrdersUseCase>(
        () => GetCustomerOrdersUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<ConfirmOrderUseCase>()) {
      locator.registerFactory<ConfirmOrderUseCase>(
        () => ConfirmOrderUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<RejectOrderUseCase>()) {
      locator.registerFactory<RejectOrderUseCase>(
        () => RejectOrderUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<GetStoreOrdersUseCase>()) {
      locator.registerFactory<GetStoreOrdersUseCase>(
        () => GetStoreOrdersUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<UpdateOrderStatusUseCase>()) {
      locator.registerFactory<UpdateOrderStatusUseCase>(
        () => UpdateOrderStatusUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<CancelOrderUseCase>()) {
      locator.registerFactory<CancelOrderUseCase>(
        () => CancelOrderUseCase(locator.get<OrderRepository>()),
      );
    }

    if (!locator.isRegistered<OrderDeliveryAlternativesUseCase>()) {
      locator.registerFactory<OrderDeliveryAlternativesUseCase>(
        () => OrderDeliveryAlternativesUseCase(
          orders: locator.get<OrderRepository>(),
          stores: locator.get<StoreRepository>(),
        ),
      );
    }

    if (!locator.isRegistered<OrderFlowController>()) {
      locator.registerFactory<OrderFlowController>(
        () => buildOrderFlowController(
          repository: locator.get<OrderRepository>(),
        ),
      );
    }
  }
}
