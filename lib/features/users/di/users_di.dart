import '../../../core/config/supabase_config.dart';
import '../../../core/config/supabase_initializer.dart';
import '../../../core/di/service_locator.dart';
import '../../auth/infrastructure/mock_auth_repository.dart';
import '../application/use_cases/get_profile_use_case.dart';
import '../application/use_cases/list_contacts_use_case.dart';
import '../application/use_cases/update_profile_use_case.dart';
import '../domain/repositories/user_repository.dart';
import '../infrastructure/in_memory_user_repository.dart';
import '../infrastructure/supabase_user_repository.dart';

class UsersDi implements FeatureDiModule {
  @override
  void registerDependencies(ServiceLocator locator) {
    // InMemoryUserRepository se conserva siempre: lo usa MockAuthRepository
    // en pruebas y en entornos sin Supabase.
    if (!locator.isRegistered<InMemoryUserRepository>()) {
      locator.registerLazySingleton<InMemoryUserRepository>(
        () => InMemoryUserRepository(MockAccounts.all.map((a) => a.user)),
      );
    }

    if (!locator.isRegistered<UserRepository>()) {
      locator.registerLazySingleton<UserRepository>(() {
        if (SupabaseConfig.isConfigured) {
          return SupabaseUserRepository(SupabaseInitializer.client);
        }
        return locator.get<InMemoryUserRepository>();
      });
    }

    if (!locator.isRegistered<GetProfileUseCase>()) {
      locator.registerFactory<GetProfileUseCase>(
        () => GetProfileUseCase(locator.get<UserRepository>()),
      );
    }
    if (!locator.isRegistered<UpdateProfileUseCase>()) {
      locator.registerFactory<UpdateProfileUseCase>(
        () => UpdateProfileUseCase(locator.get<UserRepository>()),
      );
    }
    if (!locator.isRegistered<ListContactsUseCase>()) {
      locator.registerFactory<ListContactsUseCase>(
        () => ListContactsUseCase(locator.get<UserRepository>()),
      );
    }
  }
}
