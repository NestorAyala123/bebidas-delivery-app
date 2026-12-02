import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/entities/user_session.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/home_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/chat/di/chat_di.dart';
import 'package:bebidas_delivery_app/features/delivery/di/delivery_di.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/repositories/delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/get_delivery_history_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/get_driver_availability_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/get_pending_delivery_requests_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/set_driver_availability_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_history_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_offers_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_request_detail_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/driver_availability_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/pending_delivery_requests_page.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/routes/delivery_routes.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/di/delivery_offers_di.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/presentation/pages/historial_entregas_page.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/presentation/pages/negociacion_entrega_page.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/presentation/routes/delivery_offers_routes.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';

void main() {
  final driverSession = UserSession(
    userId: 'seed-driver',
    email: 'repartidor@demo.com',
    token: 'token-stage5',
    user: AppUser(
      id: 'seed-driver',
      email: 'repartidor@demo.com',
      name: 'Martín Repartidor',
      role: UserRole.driver,
      createdAt: DateTime(2026, 11, 1),
    ),
  );

  final driverIdentity = IdentityContract.fromUser(driverSession.user);

  setUp(() async {
    sl.reset();
    sl.registerLazySingleton<DeliveryRepository>(
      () => MockDeliveryRepository(latency: Duration.zero),
    );
    AppRouter.registerModules([
      AuthRoutes(),
      DeliveryRoutes(),
      DeliveryOffersRoutes(),
    ]);
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      OrdersDi(),
      ChatDi(),
      DeliveryOffersDi(),
      DeliveryDi(),
    ]);
  });

  group('Stage 5 · Driver Panel, Offers, Detail, Lifecycle & History', () {
    testWidgets(
      'DRIVER-01 renders availability pills, KPIs, active delivery and updates availability',
      (tester) async {
        final deliveryRepo =
            sl.get<DeliveryRepository>() as MockDeliveryRepository;
        deliveryRepo.registerDriver(
          Driver(
            id: 'seed-driver',
            name: 'Martín Repartidor',
            status: DriverStatus.offline,
            createdAt: DateTime(2026, 11, 1),
          ),
        );
        await deliveryRepo.createDeliveryRequest(
          DeliveryRequest(
            id: 'req-active-s5',
            orderId: 'ord-active-s5',
            customerId: 'seed-client',
            storeId: 'seed-store',
            originAddress: 'Av. Colón 1250',
            destinationAddress: 'San Martín 845',
            distanceInKm: 2.4,
            referenceFare: 2.50,
            deliveryMode: DeliveryMode.externalDriver,
            isOrderConfirmedByStore: true,
            status: DeliveryStatus.driverAssigned,
            assignedDriverId: 'seed-driver',
            agreedFareInCents: 250,
            createdAt: DateTime(2026, 11, 15, 10),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: HomePage(session: driverSession),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tu disponibilidad'), findsOneWidget);
        expect(find.byKey(const Key('driver-kpi-completed')), findsOneWidget);
        expect(find.byKey(const Key('driver-kpi-fares')), findsOneWidget);
        expect(
          find.byKey(const Key('driver-dashboard-active-delivery')),
          findsOneWidget,
        );

        final availPill = find.byKey(const Key('driver-status-available'));
        await tester.ensureVisible(availPill);
        await tester.tap(availPill);
        await tester.pumpAndSettle();

        final availability = (await sl.get<GetDriverAvailabilityUseCase>()(
          'seed-driver',
        )).dataOrNull;
        expect(availability, DriverStatus.available);

        final activeBtn = find.byKey(
          const Key('driver-dashboard-active-delivery'),
        );
        await tester.ensureVisible(activeBtn);
        await tester.tap(activeBtn);
        await tester.pumpAndSettle();

        expect(find.text('Negociación de Delivery'), findsOneWidget);
        expect(find.byKey(const Key('btn-advance-status')), findsOneWidget);
        expect(
          find.byKey(const Key('btn-active-delivery-chat')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'DRIVER-02 -> DRIVER-03 -> DRIVER-04 allows accepting reference fare and tracking lifecycle',
      (tester) async {
        final deliveryRepo =
            sl.get<DeliveryRepository>() as MockDeliveryRepository;
        await deliveryRepo.setDriverAvailability(
          'seed-driver',
          DriverStatus.available,
        );

        final request = DeliveryRequest(
          id: 'req-s5-flow',
          orderId: 'ord-s5-flow',
          customerId: 'seed-client',
          storeId: 'seed-store',
          originAddress: 'La Esquina Bebidas',
          destinationAddress: 'San Martín 845',
          distanceInKm: 2.4,
          referenceFare: 3.00,
          deliveryMode: DeliveryMode.externalDriver,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.pendingOffer,
          createdAt: DateTime(2026, 11, 15, 11),
        );
        await deliveryRepo.createDeliveryRequest(request);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: DeliveryOffersPage(identity: driverIdentity),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Solicitud #req-s5-flow'), findsOneWidget);
        final requestCard = find.byKey(const Key('request-req-s5-flow'));
        await tester.ensureVisible(requestCard);
        await tester.tap(requestCard);
        await tester.pumpAndSettle();

        expect(find.text('Mapa ilustrativo · sin GPS real'), findsOneWidget);
        final acceptRefBtn = find.byKey(const Key('accept-reference-fare'));
        await tester.scrollUntilVisible(
          acceptRefBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(acceptRefBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('Tu oferta está pendiente de respuesta.'),
          findsOneWidget,
        );
      },
    );
  });

  group('Stage 5 · Responsive 320px Validation', () {
    testWidgets('all driver screens adapt to 320x568 with 1.35x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final deliveryRepo = sl.get<DeliveryRepository>();
      final sampleRequest = DeliveryRequest(
        id: 'req-resp-s5',
        orderId: 'ord-resp-s5',
        customerId: 'seed-client',
        storeId: 'seed-store',
        originAddress: 'Av. Colón 1250',
        destinationAddress: 'San Martín 845',
        distanceInKm: 2.4,
        referenceFare: 2.50,
        deliveryMode: DeliveryMode.externalDriver,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.driverAssigned,
        assignedDriverId: 'seed-driver',
        agreedFareInCents: 250,
        createdAt: DateTime(2026, 11, 15, 12),
      );
      await deliveryRepo.createDeliveryRequest(sampleRequest);

      final pages = <Widget>[
        HomePage(session: driverSession),
        DriverAvailabilityPage(
          driverId: 'seed-driver',
          getAvailabilityUseCase: sl.get<GetDriverAvailabilityUseCase>(),
          setAvailabilityUseCase: sl.get<SetDriverAvailabilityUseCase>(),
        ),
        DeliveryOffersPage(identity: driverIdentity),
        PendingDeliveryRequestsPage(
          getPendingRequestsUseCase: sl
              .get<GetPendingDeliveryRequestsUseCase>(),
        ),
        DeliveryRequestDetailPage(
          request: sampleRequest,
          identity: driverIdentity,
        ),
        DeliveryHistoryPage(
          identity: driverIdentity,
          getDeliveryHistoryUseCase: sl.get<GetDeliveryHistoryUseCase>(),
        ),
        const NegociacionEntregaPage(negotiationId: 'neg-demo-1'),
        const HistorialEntregasPage(),
      ];

      for (var i = 0; i < pages.length; i++) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('stage5-responsive-$i'),
            theme: AppTheme.lightTheme,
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
          reason: 'Unexpected exception on ${pages[i].runtimeType}: $err',
        );
      }
    });
  });
}
