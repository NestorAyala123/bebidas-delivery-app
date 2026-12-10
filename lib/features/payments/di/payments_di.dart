import '../../../core/config/supabase_config.dart';
import '../../../core/config/supabase_initializer.dart';
import '../../../core/di/service_locator.dart';
import '../application/use_cases/submit_payment_use_case.dart';
import '../application/use_cases/verify_payment_use_case.dart';
import '../domain/repositories/payment_repository.dart';
import '../infrastructure/repositories/supabase_payment_repository.dart';

/// Módulo de inyección de dependencias del feature Payments.
///
/// Solo registra la implementación Supabase: el módulo de pagos no tiene
/// sentido en memoria (el flujo requiere los tres roles en backend real).
/// Si Supabase no está configurado, los casos de uso no se registran.
class PaymentsDi implements FeatureDiModule {
  @override
  void registerDependencies(ServiceLocator locator) {
    if (!SupabaseConfig.isConfigured) return;

    if (!locator.isRegistered<PaymentRepository>()) {
      locator.registerLazySingleton<PaymentRepository>(
        () => SupabasePaymentRepository(SupabaseInitializer.client),
      );
    }

    if (!locator.isRegistered<SubmitCashPaymentUseCase>()) {
      locator.registerFactory<SubmitCashPaymentUseCase>(
        () => SubmitCashPaymentUseCase(locator.get<PaymentRepository>()),
      );
    }

    if (!locator.isRegistered<SubmitTransferPaymentUseCase>()) {
      locator.registerFactory<SubmitTransferPaymentUseCase>(
        () => SubmitTransferPaymentUseCase(locator.get<PaymentRepository>()),
      );
    }

    if (!locator.isRegistered<GetPaymentByOrderUseCase>()) {
      locator.registerFactory<GetPaymentByOrderUseCase>(
        () => GetPaymentByOrderUseCase(locator.get<PaymentRepository>()),
      );
    }

    if (!locator.isRegistered<ConfirmPaymentUseCase>()) {
      locator.registerFactory<ConfirmPaymentUseCase>(
        () => ConfirmPaymentUseCase(locator.get<PaymentRepository>()),
      );
    }

    if (!locator.isRegistered<RejectPaymentUseCase>()) {
      locator.registerFactory<RejectPaymentUseCase>(
        () => RejectPaymentUseCase(locator.get<PaymentRepository>()),
      );
    }

    if (!locator.isRegistered<MarkUnderReviewUseCase>()) {
      locator.registerFactory<MarkUnderReviewUseCase>(
        () => MarkUnderReviewUseCase(locator.get<PaymentRepository>()),
      );
    }
  }
}
