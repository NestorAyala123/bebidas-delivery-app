import '../../../../core/config/supabase_config.dart';
import '../../../../core/config/supabase_initializer.dart';
import '../../../../core/di/service_locator.dart';
import '../../pricing/application/use_cases/save_price_rule_use_case.dart';
import '../../returnable_containers/application/use_cases/save_returnable_container_use_case.dart';
import '../../returnable_containers/domain/repositories/returnable_container_repository.dart';
import '../../returnable_containers/infrastructure/repositories/in_memory_returnable_container_repository.dart';
import '../../products/application/use_cases/save_product_use_case.dart';
import '../../products/application/use_cases/get_store_catalog_use_case.dart';
import '../../products/application/use_cases/update_product_availability_use_case.dart';
import '../../products/domain/repositories/product_repository.dart';
import '../../products/infrastructure/repositories/in_memory_product_repository.dart';
import '../../products/infrastructure/repositories/supabase_product_repository.dart';
import '../../orders/domain/repositories/order_repository.dart';
import '../../orders/infrastructure/repositories/in_memory_order_repository.dart';
import '../application/use_cases/save_store_use_case.dart';
import '../application/use_cases/update_store_status_use_case.dart';
import '../domain/repositories/store_repository.dart';
import '../infrastructure/repositories/in_memory_store_repository.dart';
import '../infrastructure/repositories/supabase_store_repository.dart';

class StoresProductsDi implements FeatureDiModule {
  @override
  void registerDependencies(ServiceLocator locator) {
    // Orders — InMemory para StoresProducts; OrdersDi lo sobreescribe con
    // la implementación real. La guarda isRegistered evita duplicados.
    if (!locator.isRegistered<OrderRepository>()) {
      locator.registerLazySingleton<OrderRepository>(
        InMemoryOrderRepository.new,
      );
    }

    // StoreRepository: Supabase en entorno real, InMemory en tests.
    if (!locator.isRegistered<StoreRepository>()) {
      locator.registerLazySingleton<StoreRepository>(() {
        if (SupabaseConfig.isConfigured) {
          return SupabaseStoreRepository(SupabaseInitializer.client);
        }
        return InMemoryStoreRepository();
      });
    }

    // Products: Supabase en entorno real, InMemory en tests.
    if (!locator.isRegistered<ProductRepository>()) {
      locator.registerLazySingleton<ProductRepository>(() {
        if (SupabaseConfig.isConfigured) {
          return SupabaseProductRepository(SupabaseInitializer.client);
        }
        return InMemoryProductRepository();
      });
    }

    if (!locator.isRegistered<SaveStoreUseCase>()) {
      locator.registerLazySingleton(
        () => SaveStoreUseCase(locator.get<StoreRepository>()),
      );
    }
    if (!locator.isRegistered<UpdateStoreStatusUseCase>()) {
      locator.registerLazySingleton(
        () => UpdateStoreStatusUseCase(locator.get<StoreRepository>()),
      );
    }
    if (!locator.isRegistered<SaveProductUseCase>()) {
      locator.registerLazySingleton(
        () => SaveProductUseCase(locator.get<ProductRepository>()),
      );
    }
    if (!locator.isRegistered<GetStoreCatalogUseCase>()) {
      locator.registerLazySingleton(
        () => GetStoreCatalogUseCase(locator.get<ProductRepository>()),
      );
    }
    if (!locator.isRegistered<UpdateProductAvailabilityUseCase>()) {
      locator.registerLazySingleton(
        () =>
            UpdateProductAvailabilityUseCase(locator.get<ProductRepository>()),
      );
    }
    if (!locator.isRegistered<SavePriceRuleUseCase>()) {
      locator.registerLazySingleton(
        () => SavePriceRuleUseCase(locator.get<ProductRepository>()),
      );
    }
    if (!locator.isRegistered<ReturnableContainerRepository>()) {
      locator.registerLazySingleton<ReturnableContainerRepository>(
        InMemoryReturnableContainerRepository.new,
      );
    }
    if (!locator.isRegistered<SaveReturnableContainerUseCase>()) {
      locator.registerLazySingleton(
        () => SaveReturnableContainerUseCase(
          locator.get<ReturnableContainerRepository>(),
        ),
      );
    }
  }
}
