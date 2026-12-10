import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/dependency_injection/injection_container.dart';
import 'app/router/app_router.dart';
import 'core/config/supabase_initializer.dart';
import 'core/di/service_locator.dart';

import 'features/auth/di/auth_di.dart';
import 'features/auth/presentation/routes/auth_routes.dart';
import 'features/auth/presentation/state/auth_controller.dart';
import 'features/cart/di/cart_di.dart';
import 'features/chat/di/chat_di.dart';
import 'features/chat/presentation/routes/chat_routes.dart';
import 'features/delivery/di/delivery_di.dart';
import 'features/delivery/presentation/routes/delivery_routes.dart';
import 'features/delivery_offers/di/delivery_offers_di.dart';
import 'features/delivery_offers/presentation/routes/delivery_offers_routes.dart';
import 'features/event_services/di/event_services_di.dart';
import 'features/event_services/presentation/routes/event_services_routes.dart';
import 'features/location/di/location_di.dart';
import 'features/location/presentation/routes/location_routes.dart';
import 'features/notifications/presentation/routes/notifications_routes.dart';
import 'features/orders/di/orders_di.dart';
import 'features/orders/presentation/routes/orders_routes.dart';
import 'features/payments/di/payments_di.dart';
import 'features/payments/presentation/routes/payments_routes.dart';
import 'features/pricing/di/pricing_di.dart';
import 'features/stores/di/stores_products_di.dart';
import 'features/stores/presentation/routes/stores_routes.dart';
import 'features/users/di/users_di.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializa Supabase con las variables inyectadas en compilación.
  // La app no arranca si faltan SUPABASE_URL o SUPABASE_ANON_KEY.
  await SupabaseInitializer.initialize();

  // Register modular feature routes
  AppRouter.registerModules([
    AuthRoutes(),
    StoresRoutes(),
    LocationRoutes(),
    ChatRoutes(),
    EventServicesRoutes(),
    OrdersRoutes(),
    DeliveryOffersRoutes(),
    DeliveryRoutes(),
    NotificationsRoutes(),
    PaymentsRoutes(),
  ]);

  // Register modular dependency injection modules
  await InjectionContainer.init([
    UsersDi(),
    AuthDi(),
    StoresProductsDi(),
    LocationDi(),
    CartDi(),
    OrdersDi(),
    ChatDi(),
    EventServicesDi(),
    PricingDi(),
    DeliveryOffersDi(),
    DeliveryDi(),
    PaymentsDi(),
  ]);

  // Restaura la sesión persistida antes de renderizar la primera pantalla
  // para no exponer vistas privadas ni parpadear pantallas incorrectas.
  if (sl.isRegistered<AuthController>()) {
    await sl.get<AuthController>().restoreSession();
  }

  runApp(const BebidasDeliveryApp());
}
