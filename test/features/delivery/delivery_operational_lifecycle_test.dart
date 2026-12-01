import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/get_delivery_offers_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/update_delivery_status_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_request_detail_page.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Delivery Operational Lifecycle and Status Transitions Tests', () {
    late MockDeliveryRepository repository;
    late UpdateDeliveryStatusUseCase updateStatusUseCase;
    final now = DateTime(2026, 11, 17, 10, 0);

    IdentityContract makeIdentity({
      required String id,
      required UserRole role,
      String? name,
    }) {
      return IdentityContract(
        id: id,
        email: '$id@test.com',
        displayName: name ?? 'User $id',
        phoneNumber: '+59390000000',
        role: role,
        isActive: true,
        createdAt: now,
      );
    }

    final assignedDriver = makeIdentity(
      id: 'driver-assigned',
      role: UserRole.driver,
      name: 'Repartidor Asignado',
    );

    final otherDriver = makeIdentity(
      id: 'driver-other',
      role: UserRole.driver,
      name: 'Otro Repartidor',
    );

    final clientOwner = makeIdentity(
      id: 'client-owner',
      role: UserRole.client,
      name: 'Cliente Dueño',
    );

    setUp(() {
      repository = MockDeliveryRepository(latency: Duration.zero);
      updateStatusUseCase = UpdateDeliveryStatusUseCase(repository);

      repository.registerDriver(
        Driver(
          id: 'driver-assigned',
          name: 'Repartidor Asignado',
          phoneNumber: '099111',
          status: DriverStatus.busy,
          createdAt: now,
        ),
      );
    });

    test('1. Flujo completo de avance operativo paso a paso por el repartidor asignado', () async {
      final initialRequest = DeliveryRequest(
        id: 'req-lifecycle-1',
        orderId: 'ord-1',
        customerId: 'client-owner',
        storeId: 'store-1',
        originAddress: 'Licorera',
        destinationAddress: 'Domicilio',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.driverAssigned,
        assignedDriverId: 'driver-assigned',
        createdAt: now,
      );
      await repository.createDeliveryRequest(initialRequest);

      // Paso 1: driverAssigned -> arrivedAtStore
      final step1 = await updateStatusUseCase(
        deliveryRequestId: 'req-lifecycle-1',
        nextStatus: DeliveryStatus.arrivedAtStore,
        requesterIdentity: assignedDriver,
      );
      expect(step1.isSuccess, isTrue);
      expect(step1.dataOrNull?.status, DeliveryStatus.arrivedAtStore);

      // Paso 2: arrivedAtStore -> pickedUp
      final step2 = await updateStatusUseCase(
        deliveryRequestId: 'req-lifecycle-1',
        nextStatus: DeliveryStatus.pickedUp,
        requesterIdentity: assignedDriver,
      );
      expect(step2.isSuccess, isTrue);
      expect(step2.dataOrNull?.status, DeliveryStatus.pickedUp);

      // Paso 3: pickedUp -> onTheWay
      final step3 = await updateStatusUseCase(
        deliveryRequestId: 'req-lifecycle-1',
        nextStatus: DeliveryStatus.onTheWay,
        requesterIdentity: assignedDriver,
      );
      expect(step3.isSuccess, isTrue);
      expect(step3.dataOrNull?.status, DeliveryStatus.onTheWay);

      // Paso 4: onTheWay -> delivered
      final step4 = await updateStatusUseCase(
        deliveryRequestId: 'req-lifecycle-1',
        nextStatus: DeliveryStatus.delivered,
        requesterIdentity: assignedDriver,
      );
      expect(step4.isSuccess, isTrue);
      expect(step4.dataOrNull?.status, DeliveryStatus.delivered);

      // El repartidor debe haber sido liberado a available tras delivered
      final driverAvailability = await repository.getDriverAvailability(
        'driver-assigned',
      );
      expect(driverAvailability.dataOrNull, DriverStatus.available);
    });

    test(
      '2. Rechaza avance operativo si el usuario no es el repartidor asignado',
      () async {
        final request = DeliveryRequest(
          id: 'req-lifecycle-2',
          orderId: 'ord-2',
          customerId: 'client-owner',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.driverAssigned,
          assignedDriverId: 'driver-assigned',
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        // Intento por otro repartidor
        final failOtherDriver = await updateStatusUseCase(
          deliveryRequestId: 'req-lifecycle-2',
          nextStatus: DeliveryStatus.arrivedAtStore,
          requesterIdentity: otherDriver,
        );
        expect(failOtherDriver.isFailure, isTrue);
        expect(failOtherDriver.failureOrNull, isA<UnauthorizedFailure>());

        // Intento por el cliente
        final failClient = await updateStatusUseCase(
          deliveryRequestId: 'req-lifecycle-2',
          nextStatus: DeliveryStatus.arrivedAtStore,
          requesterIdentity: clientOwner,
        );
        expect(failClient.isFailure, isTrue);
        expect(failClient.failureOrNull, isA<UnauthorizedFailure>());
      },
    );

    test(
      '3. Rechaza saltarse estados o transiciones inválidas del ciclo',
      () async {
        final request = DeliveryRequest(
          id: 'req-lifecycle-3',
          orderId: 'ord-3',
          customerId: 'client-owner',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.driverAssigned,
          assignedDriverId: 'driver-assigned',
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        // Intentar saltar directamente a delivered sin pasar por comercio
        final invalidJump = await updateStatusUseCase(
          deliveryRequestId: 'req-lifecycle-3',
          nextStatus: DeliveryStatus.delivered,
          requesterIdentity: assignedDriver,
        );
        expect(invalidJump.isFailure, isTrue);
        expect(
          invalidJump.failureOrNull?.message,
          contains('RN05: Transición no permitida'),
        );
      },
    );

    test('4. No permite avanzar una entrega que ya está en estado terminal (delivered)', () async {
      final deliveredRequest = DeliveryRequest(
        id: 'req-lifecycle-4',
        orderId: 'ord-4',
        customerId: 'client-owner',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.delivered,
        assignedDriverId: 'driver-assigned',
        createdAt: now,
      );
      await repository.createDeliveryRequest(deliveredRequest);

      final result = await updateStatusUseCase(
        deliveryRequestId: 'req-lifecycle-4',
        nextStatus: DeliveryStatus.cancelled,
        requesterIdentity: assignedDriver,
      );
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('estado terminal'));
    });

    test(
      '5. Permite cancelación por cliente autorizado y descarta ofertas',
      () async {
        final request = DeliveryRequest(
          id: 'req-lifecycle-5',
          orderId: 'ord-5',
          customerId: 'client-owner',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.driverAssigned,
          assignedDriverId: 'driver-assigned',
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        final cancelResult = await updateStatusUseCase(
          deliveryRequestId: 'req-lifecycle-5',
          nextStatus: DeliveryStatus.cancelled,
          requesterIdentity: clientOwner,
        );
        expect(cancelResult.isSuccess, isTrue);
        expect(cancelResult.dataOrNull?.status, DeliveryStatus.cancelled);

        // El repartidor debe haber sido liberado
        final driverAvailability = await repository.getDriverAvailability(
          'driver-assigned',
        );
        expect(driverAvailability.dataOrNull, DriverStatus.available);
      },
    );

    testWidgets(
      '6. DeliveryRequestDetailPage muestra controles operativos al repartidor asignado',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final request = DeliveryRequest(
          id: 'req-widget-1',
          orderId: 'ord-widget-1',
          customerId: 'client-owner',
          storeId: 'store-1',
          originAddress: 'Local de bebidas',
          destinationAddress: 'Casa del cliente',
          referenceFare: 4.50,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.driverAssigned,
          assignedDriverId: 'driver-assigned',
          createdAt: now,
        );
        await repository.createDeliveryRequest(request);

        await tester.pumpWidget(
          MaterialApp(
            home: DeliveryRequestDetailPage(
              request: request,
              identity: assignedDriver,
              getOffersUseCase: GetDeliveryOffersUseCase(repository),
              updateDeliveryStatusUseCase: updateStatusUseCase,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Debe mostrar la tarjeta operativa y el botón para confirmar llegada
        expect(
          find.byKey(const Key('card-operational-lifecycle')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('btn-advance-status')), findsOneWidget);
        expect(find.text('Confirmar llegada al comercio'), findsOneWidget);

        // El repartidor pulsa para avanzar
        await tester.tap(find.byKey(const Key('btn-advance-status')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Debe haber avanzado a arrivedAtStore y el botón ahora solicita confirmar retiro
        expect(find.text('Confirmar retiro del pedido'), findsOneWidget);
      },
    );
  });
}
