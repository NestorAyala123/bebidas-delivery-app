import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/home_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/profile_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/cart/di/cart_di.dart';
import 'package:bebidas_delivery_app/features/chat/application/dtos/chat_dtos.dart';
import 'package:bebidas_delivery_app/features/chat/application/use_cases/open_inquiry_chat_use_case.dart';
import 'package:bebidas_delivery_app/features/chat/application/use_cases/send_message_use_case.dart';
import 'package:bebidas_delivery_app/features/chat/di/chat_di.dart';
import 'package:bebidas_delivery_app/features/chat/domain/entities/chat_conversation.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/pages/chat_page.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/pages/conversaciones_page.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/pages/conversations_page.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/routes/chat_routes.dart';
import 'package:bebidas_delivery_app/features/delivery/di/delivery_di.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/repositories/delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_driver_ratings_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/routes/delivery_routes.dart';
import 'package:bebidas_delivery_app/features/event_services/di/event_services_di.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/routes/event_services_routes.dart';
import 'package:bebidas_delivery_app/features/location/di/location_di.dart';
import 'package:bebidas_delivery_app/features/location/presentation/routes/location_routes.dart';
import 'package:bebidas_delivery_app/features/notifications/presentation/controllers/notifications_controller.dart';
import 'package:bebidas_delivery_app/features/notifications/presentation/pages/notifications_page.dart';
import 'package:bebidas_delivery_app/features/notifications/presentation/routes/notifications_routes.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/routes/orders_routes.dart';
import 'package:bebidas_delivery_app/features/pricing/di/pricing_di.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/routes/stores_routes.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';

void main() {
  setUp(() async {
    sl.reset();
    AppRouter.registerModules([
      AuthRoutes(),
      StoresRoutes(),
      LocationRoutes(),
      ChatRoutes(),
      EventServicesRoutes(),
      OrdersRoutes(),
      DeliveryRoutes(),
      NotificationsRoutes(),
    ]);
    sl.registerLazySingleton<DeliveryRepository>(
      () => MockDeliveryRepository(latency: Duration.zero),
    );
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
      DeliveryDi(),
    ]);
  });

  Map<String, WidgetBuilder> testRoutes() =>
      Map<String, WidgetBuilder>.from(AppRouter.routes)..remove('/');

  Future<void> loginDemo(String email, String password) async {
    final ok = await sl.get<AuthController>().login(
      LoginRequest(email: email, password: password),
    );
    expect(ok, isTrue);
  }

  group('Stage 6 · Notificaciones, Calificaciones y Navegación por Rol', () {
    testWidgets(
      'NOTIF-01 agrega avisos reales de chat, pedidos y delivery y permite marcar leídos',
      (tester) async {
        await loginDemo('cliente@demo.com', 'cliente123');
        final clientIdentity = sl.get<AuthController>().identity!;

        final convo = (await sl.get<OpenInquiryChatUseCase>().forStore(
          storeId: 'store-001',
          storeName: 'Licorera El Barril',
          requester: clientIdentity,
        )).dataOrNull!;

        // Comercio envía mensaje al cliente.
        await sl.get<AuthController>().logout();
        await loginDemo('comercio@demo.com', 'comercio123');
        final storeIdentity = sl.get<AuthController>().identity!;
        await sl.get<SendMessageUseCase>()(
          SendMessageRequest(
            conversationId: convo.id,
            senderId: storeIdentity.id,
            text: 'Tu pedido ya salió hacia tu dirección.',
          ),
          requester: storeIdentity,
        );

        // Pedido pendiente para comercio en OrderRepository.
        await sl.get<OrderRepository>().createOrder(
          Order(
            id: 'ord-notif-1',
            customerId: clientIdentity.id,
            storeId: storeIdentity.id,
            deliveryAddress: 'Av. Principal 100',
            items: const [
              OrderItem(
                productId: 'p1',
                productName: 'Six Pack Club',
                frozenUnitPrice: 12.0,
                quantity: 1,
              ),
            ],
            deliveryFee: 2.0,
            status: OrderStatus.created,
            deliveryMethod: OrderDeliveryMethod.externalDelivery,
            createdAt: DateTime(2026, 12, 1, 10),
          ),
        );

        // Volver a sesión cliente para revisar notificaciones reales.
        await sl.get<AuthController>().logout();
        await loginDemo('cliente@demo.com', 'cliente123');

        await sl.get<DeliveryRepository>().createDeliveryRequest(
          DeliveryRequest(
            id: 'del-notif-1',
            orderId: 'ord-notif-1',
            customerId: clientIdentity.id,
            storeId: storeIdentity.id,
            originAddress: 'Licorera El Barril',
            destinationAddress: 'Av. Principal 100',
            referenceFare: 2.5,
            deliveryMode: DeliveryMode.externalDriver,
            isOrderConfirmedByStore: true,
            status: DeliveryStatus.delivered,
            assignedDriverId: 'seed-driver',
            createdAt: DateTime(2026, 12, 1, 11),
          ),
        );

        final controller = NotificationsController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            routes: testRoutes(),
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: NotificationsPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Notificaciones'), findsOneWidget);
        expect(find.textContaining('Mensajes sin leer de'), findsOneWidget);
        expect(
          find.textContaining('Califica tu entrega #del-notif-1'),
          findsOneWidget,
        );
        expect(controller.unreadCount, greaterThanOrEqualTo(2));

        // Filtrar por Sin leer y luego marcar todo leído.
        await tester.tap(find.textContaining('Sin leer'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Califica tu entrega #del-notif-1'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Marcar todo leído'));
        await tester.pumpAndSettle();

        expect(controller.unreadCount, 0);
        expect(find.text('Todo al día'), findsOneWidget);
      },
    );

    testWidgets(
      'Repartidor navega a Mis Calificaciones y Notificaciones desde HomePage y ProfilePage',
      (tester) async {
        await loginDemo('repartidor@demo.com', 'repartidor123');
        final session = sl.get<AuthController>().session!;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            routes: testRoutes(),
            onGenerateRoute: AppRouter.onGenerateRoute,
            home: HomePage(session: session),
          ),
        );
        await tester.pumpAndSettle();

        // Abrir notificaciones desde la campana de BdTopBar.
        await tester.tap(find.byTooltip('Notificaciones'));
        await tester.pumpAndSettle();
        expect(find.text('NOTIF-01 · CENTRO DE AVISOS'), findsOneWidget);

        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();

        // Abrir Mis Calificaciones desde DriverDashboardSection.
        final ratingsBtn = find.byKey(const Key('driver-dashboard-ratings'));
        await tester.ensureVisible(ratingsBtn);
        await tester.tap(ratingsBtn);
        await tester.pumpAndSettle();

        expect(find.text('FEEDBACK-01 · CALIFICACIONES'), findsOneWidget);
        expect(find.text('Mis Calificaciones'), findsOneWidget);

        await tester.tap(find.byTooltip('Volver'));
        await tester.pumpAndSettle();

        // Navegar a Perfil y validar acceso a calificaciones del repartidor.
        await tester.tap(find.text('Perfil'));
        await tester.pumpAndSettle();
        final profileRatingsBtn = find.text('Ver mis calificaciones');
        await tester.ensureVisible(profileRatingsBtn);
        await tester.tap(profileRatingsBtn);
        await tester.pumpAndSettle();

        expect(find.text('FEEDBACK-01 · CALIFICACIONES'), findsOneWidget);
      },
    );

    testWidgets(
      'Todas las pantallas de Stage 6 se adaptan a 320x568 con textScaler 1.35',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await loginDemo('repartidor@demo.com', 'repartidor123');
        final driverSession = sl.get<AuthController>().session!;
        final driverIdentity = IdentityContract.fromUser(driverSession.user);

        final controller = NotificationsController();
        addTearDown(controller.dispose);

        final pages = <Widget>[
          NotificationsPage(controller: controller),
          DeliveryDriverRatingsPage(identity: driverIdentity),
          const ConversationsPage(),
          const ConversacionesPage(),
          ChatPage(
            conversation: ChatConversation(
              id: 'conv-stage6-320',
              customerId: 'client-1',
              counterpartId: 'store-001',
              counterpartName: 'Licorera El Barril',
              role: ChatPeerRole.store,
              contextId: 'store-001',
              contextLabel: 'Consulta de stock',
              updatedAt: DateTime(2026, 12, 1, 14),
            ),
          ),
          HomePage(session: driverSession),
          const ProfilePage(),
        ];

        for (var i = 0; i < pages.length; i++) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('stage6-320-$i'),
              theme: AppTheme.lightTheme,
              routes: testRoutes(),
              onGenerateRoute: AppRouter.onGenerateRoute,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 568),
                  textScaler: TextScaler.linear(1.35),
                ),
                child: pages[i],
              ),
            ),
          );
          await tester.pumpAndSettle();
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason: 'Overflow o error en ${pages[i].runtimeType}: $err',
          );
        }
      },
    );
  });
}
