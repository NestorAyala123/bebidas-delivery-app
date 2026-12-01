import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/adjust_customer_delivery_offer_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/get_delivery_offers_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/update_delivery_status_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_request_detail_page.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Contingency and No Drivers Available Flow Tests', () {
    late MockDeliveryRepository repository;
    late AdjustCustomerDeliveryOfferUseCase adjustOfferUseCase;
    late UpdateDeliveryStatusUseCase updateStatusUseCase;
    late GetDeliveryOffersUseCase getOffersUseCase;
    final now = DateTime(2026, 11, 17, 10, 0);

    IdentityContract makeIdentity({
      required String id,
      required UserRole role,
      String? name,
    }) {
      return IdentityContract(
        id: id,
        email: '$id@demo.com',
        displayName: name ?? 'User $id',
        phoneNumber: '+59390000000',
        role: role,
        isActive: true,
        createdAt: now,
      );
    }

    final clientOwner = makeIdentity(
      id: 'client-cont-1',
      role: UserRole.client,
      name: 'Cliente Demo',
    );

    final otherUser = makeIdentity(
      id: 'other-user',
      role: UserRole.client,
      name: 'Otro Usuario',
    );

    setUp(() {
      repository = MockDeliveryRepository(latency: Duration.zero);
      adjustOfferUseCase = AdjustCustomerDeliveryOfferUseCase(repository);
      updateStatusUseCase = UpdateDeliveryStatusUseCase(repository);
      getOffersUseCase = GetDeliveryOffersUseCase(repository);
    });

    test('1. Cliente propietario ajusta exitosamente su oferta para incentivar repartidores', () async {
      final request = DeliveryRequest(
        id: 'req-cont-1',
        orderId: 'ord-cont-1',
        customerId: 'client-cont-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        initialCustomerOffer: 3.00,
        isOrderConfirmedByStore: true,
        createdAt: now,
      );
      await repository.createDeliveryRequest(request);

      final result = await adjustOfferUseCase(
        deliveryRequestId: 'req-cont-1',
        newOfferAmount: 4.50,
        requesterIdentity: clientOwner,
      );

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.initialCustomerOffer, 4.50);

      final fetched = await repository.getDeliveryRequestById('req-cont-1');
      expect(fetched.dataOrNull?.initialCustomerOffer, 4.50);
    });

    test(
      '2. Rechaza ajuste de oferta si el usuario no es el cliente propietario',
      () async {
        final request = DeliveryRequest(
          id: 'req-cont-2',
          orderId: 'ord-cont-2',
          customerId: 'client-cont-1',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        final result = await adjustOfferUseCase(
          deliveryRequestId: 'req-cont-2',
          newOfferAmount: 5.00,
          requesterIdentity: otherUser,
        );

        expect(result.isFailure, isTrue);
        expect(result.failureOrNull, isA<UnauthorizedFailure>());
      },
    );

    test('3. Rechaza ajuste de oferta si la solicitud ya tiene un repartidor asignado', () async {
      final request = DeliveryRequest(
        id: 'req-cont-3',
        orderId: 'ord-cont-3',
        customerId: 'client-cont-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.driverAssigned,
        assignedDriverId: 'driver-99',
        createdAt: now,
      );
      await repository.createDeliveryRequest(request);

      final result = await adjustOfferUseCase(
        deliveryRequestId: 'req-cont-3',
        newOfferAmount: 5.00,
        requesterIdentity: clientOwner,
      );

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('solicitudes pendientes'));
    });

    test('4. Rechaza montos inválidos o que exceden el triple de la tarifa referencial', () async {
      final request = DeliveryRequest(
        id: 'req-cont-4',
        orderId: 'ord-cont-4',
        customerId: 'client-cont-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.00,
        isOrderConfirmedByStore: true,
        createdAt: now,
      );
      await repository.createDeliveryRequest(request);

      // Negativo o cero
      final failZero = await adjustOfferUseCase(
        deliveryRequestId: 'req-cont-4',
        newOfferAmount: 0,
        requesterIdentity: clientOwner,
      );
      expect(failZero.isFailure, isTrue);

      // Excesivo (> 3x 3.00 = 9.00)
      final failExcessive = await adjustOfferUseCase(
        deliveryRequestId: 'req-cont-4',
        newOfferAmount: 10.00,
        requesterIdentity: clientOwner,
      );
      expect(failExcessive.isFailure, isTrue);
      expect(
        failExcessive.failureOrNull?.message,
        contains('triple de la tarifa referencial'),
      );
    });

    testWidgets(
      '5. DeliveryRequestDetailPage presenta tarjeta de contingencia ante ausencia de ofertas',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final request = DeliveryRequest(
          id: 'req-widget-cont',
          orderId: 'ord-widget-cont',
          customerId: 'client-cont-1',
          storeId: 'store-1',
          originAddress: 'Barrio Central',
          destinationAddress: 'Av. Costanera',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        await tester.pumpWidget(
          MaterialApp(
            home: DeliveryRequestDetailPage(
              request: request,
              identity: clientOwner,
              getOffersUseCase: getOffersUseCase,
              adjustCustomerOfferUseCase: adjustOfferUseCase,
              updateDeliveryStatusUseCase: updateStatusUseCase,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Debe mostrar la tarjeta de contingencia
        expect(
          find.byKey(const Key('card-contingency-no-drivers')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('btn-retry-search')), findsOneWidget);
        expect(find.byKey(const Key('btn-adjust-offer')), findsOneWidget);
        expect(find.byKey(const Key('btn-cancel-request')), findsOneWidget);

        // Abre el diálogo de ajuste de oferta
        await tester.tap(find.byKey(const Key('btn-adjust-offer')));
        await tester.pumpAndSettle();

        expect(find.text('Ajustar oferta de entrega'), findsOneWidget);
        expect(find.byKey(const Key('input-adjust-offer')), findsOneWidget);

        // Modifica la oferta y confirma
        await tester.enterText(
          find.byKey(const Key('input-adjust-offer')),
          '4.75',
        );
        await tester.tap(find.byKey(const Key('btn-confirm-adjust-offer')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // El diálogo se cerró y muestra notificación
        expect(find.text('Oferta ajustada a \$4.75.'), findsOneWidget);
      },
    );
  });
}
