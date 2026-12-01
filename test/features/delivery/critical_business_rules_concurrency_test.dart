import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_offer.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/offer_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/register_delivery_rating_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/use_cases/update_delivery_status_use_case.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/ratings/infrastructure/repositories/mock_rating_repository.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/role.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Critical Business Rules and Concurrency Guarantees Tests (Semana 6 - Néstor)', () {
    late MockDeliveryRepository deliveryRepository;
    late MockRatingRepository ratingRepository;
    late RegisterDeliveryRatingUseCase registerRatingUseCase;
    late UpdateDeliveryStatusUseCase updateStatusUseCase;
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

    final clientUser = makeIdentity(
      id: 'client-1',
      role: UserRole.client,
      name: 'Cliente Demo',
    );

    final driverUser = makeIdentity(
      id: 'driver-1',
      role: UserRole.driver,
      name: 'Carlos Repartidor',
    );

    setUp(() {
      deliveryRepository = MockDeliveryRepository(latency: Duration.zero);
      ratingRepository = MockRatingRepository();
      registerRatingUseCase = RegisterDeliveryRatingUseCase(
        deliveryRepository: deliveryRepository,
        ratingRepository: ratingRepository,
      );
      updateStatusUseCase = UpdateDeliveryStatusUseCase(deliveryRepository);

      deliveryRepository.registerDriver(
        Driver(
          id: 'driver-1',
          name: 'Carlos Repartidor',
          phoneNumber: '099111',
          status: DriverStatus.available,
          createdAt: now,
        ),
      );

      deliveryRepository.registerDriver(
        Driver(
          id: 'driver-2',
          name: 'Ana Repartidora',
          phoneNumber: '099222',
          status: DriverStatus.available,
          createdAt: now,
        ),
      );
    });

    test('Regla 1: Una solicitud activa por pedido (Previene duplicados activos para el mismo orderId)', () async {
      final request1 = DeliveryRequest(
        id: 'req-order-1',
        orderId: 'order-100',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.pendingOffer,
        createdAt: now,
      );
      final firstCreation = await deliveryRepository.createDeliveryRequest(
        request1,
      );
      expect(firstCreation.isSuccess, isTrue);

      // Intentar crear una segunda solicitud activa para el mismo orderId
      final requestDuplicate = DeliveryRequest(
        id: 'req-order-1-dup',
        orderId: 'order-100',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.pendingOffer,
        createdAt: now.add(const Duration(minutes: 1)),
      );
      final duplicateCreation = await deliveryRepository.createDeliveryRequest(
        requestDuplicate,
      );

      expect(duplicateCreation.isFailure, isTrue);
      expect(
        duplicateCreation.failureOrNull?.message,
        contains(
          'Ya existe una solicitud de delivery activa para el pedido order-100.',
        ),
      );
    });

    test(
      'Regla 2: Una sola asignación de repartidor por solicitud (RN-NEG-01)',
      () async {
        final request = DeliveryRequest(
          id: 'req-rule-2',
          orderId: 'order-200',
          customerId: 'client-1',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 4.00,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.pendingOffer,
          createdAt: now,
        );
        await deliveryRepository.createDeliveryRequest(request);

        final offer1 = DeliveryOffer(
          id: 'off-r2-1',
          deliveryRequestId: 'req-rule-2',
          driverId: 'driver-1',
          driverName: 'Carlos Repartidor',
          referenceFareInCents: 400,
          offeredFareInCents: 400,
          createdAt: now,
        );
        final offer2 = DeliveryOffer(
          id: 'off-r2-2',
          deliveryRequestId: 'req-rule-2',
          driverId: 'driver-2',
          driverName: 'Ana Repartidora',
          referenceFareInCents: 400,
          offeredFareInCents: 380,
          createdAt: now,
        );

        deliveryRepository.registerOffer(offer1);
        deliveryRepository.registerOffer(offer2);

        // Primera asignación exitosa
        final firstAccept = await deliveryRepository.acceptDeliveryOffer(
          offerId: 'off-r2-1',
          requesterUserId: 'client-1',
          requesterRole: Role.client,
        );
        expect(firstAccept.isSuccess, isTrue);
        expect(firstAccept.dataOrNull?.assignedDriverId, 'driver-1');

        // Intento simultáneo o posterior de asignar otra oferta a la misma solicitud
        final secondAccept = await deliveryRepository.acceptDeliveryOffer(
          offerId: 'off-r2-2',
          requesterUserId: 'client-1',
          requesterRole: Role.client,
        );
        expect(secondAccept.isFailure, isTrue);
        expect(
          secondAccept.failureOrNull?.message,
          contains('Solo se pueden aceptar ofertas en estado pendiente.'),
        );
      },
    );

    test('Regla 3: Una sola oferta aceptada por solicitud (la ganadora es accepted y las demás discarded)', () async {
      final request = DeliveryRequest(
        id: 'req-rule-3',
        orderId: 'order-300',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 5.00,
        isOrderConfirmedByStore: true,
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(request);

      final offer1 = DeliveryOffer(
        id: 'off-r3-1',
        deliveryRequestId: 'req-rule-3',
        driverId: 'driver-1',
        driverName: 'Carlos Repartidor',
        referenceFareInCents: 500,
        offeredFareInCents: 500,
        createdAt: now,
      );
      final offer2 = DeliveryOffer(
        id: 'off-r3-2',
        deliveryRequestId: 'req-rule-3',
        driverId: 'driver-2',
        driverName: 'Ana Repartidora',
        referenceFareInCents: 500,
        offeredFareInCents: 480,
        createdAt: now,
      );
      deliveryRepository.registerOffer(offer1);
      deliveryRepository.registerOffer(offer2);

      await deliveryRepository.acceptDeliveryOffer(
        offerId: 'off-r3-2',
        requesterUserId: 'client-1',
        requesterRole: Role.client,
      );

      final winning = await deliveryRepository.getDeliveryOfferById('off-r3-2');
      expect(winning.dataOrNull?.status, OfferStatus.accepted);

      final rival = await deliveryRepository.getDeliveryOfferById('off-r3-1');
      expect(rival.dataOrNull?.status, OfferStatus.discarded);
    });

    test('Regla 4: Descarte de todas las ofertas pendientes después de una asignación atómica', () async {
      final request = DeliveryRequest(
        id: 'req-rule-4',
        orderId: 'order-400',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.00,
        isOrderConfirmedByStore: true,
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(request);

      final offerA = DeliveryOffer(
        id: 'off-r4-a',
        deliveryRequestId: 'req-rule-4',
        driverId: 'driver-1',
        driverName: 'Carlos Repartidor',
        referenceFareInCents: 300,
        offeredFareInCents: 300,
        createdAt: now,
      );
      final offerB = DeliveryOffer(
        id: 'off-r4-b',
        deliveryRequestId: 'req-rule-4',
        driverId: 'driver-2',
        driverName: 'Ana Repartidora',
        referenceFareInCents: 300,
        offeredFareInCents: 290,
        createdAt: now,
      );
      deliveryRepository.registerOffer(offerA);
      deliveryRepository.registerOffer(offerB);

      await deliveryRepository.acceptDeliveryOffer(
        offerId: 'off-r4-a',
        requesterUserId: 'client-1',
        requesterRole: Role.client,
      );

      final allOffersResult = await deliveryRepository
          .getOffersByDeliveryRequestId('req-rule-4');
      final allOffers = allOffersResult.dataOrNull!;

      // Ninguna oferta debe quedar en estado pending
      expect(allOffers.any((o) => o.status == OfferStatus.pending), isFalse);
      expect(
        allOffers.where((o) => o.status == OfferStatus.accepted).length,
        1,
      );
      expect(
        allOffers.where((o) => o.status == OfferStatus.discarded).length,
        1,
      );
    });

    test('Regla 5: Rechazo de ofertas expiradas (RN-OFFER-09)', () async {
      final request = DeliveryRequest(
        id: 'req-rule-5',
        orderId: 'order-500',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 4.00,
        isOrderConfirmedByStore: true,
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(request);

      final expiredOffer = DeliveryOffer(
        id: 'off-r5-exp',
        deliveryRequestId: 'req-rule-5',
        driverId: 'driver-1',
        driverName: 'Carlos Repartidor',
        referenceFareInCents: 400,
        offeredFareInCents: 400,
        createdAt: now,
        expiresAt: now.add(const Duration(minutes: 5)),
      );
      deliveryRepository.registerOffer(expiredOffer);

      // Intento de aceptación en T + 10 minutos
      final acceptResult = await deliveryRepository.acceptDeliveryOffer(
        offerId: 'off-r5-exp',
        requesterUserId: 'client-1',
        requesterRole: Role.client,
        respondedAt: now.add(const Duration(minutes: 10)),
      );

      expect(acceptResult.isFailure, isTrue);
      expect(
        acceptResult.failureOrNull?.message,
        contains('RN-OFFER-09: La oferta ha expirado y no puede ser aceptada.'),
      );

      final rechecked = await deliveryRepository.getDeliveryOfferById(
        'off-r5-exp',
      );
      expect(rechecked.dataOrNull?.status, OfferStatus.expired);
    });

    test(
      'Regla 6: Rechazo de transiciones de estado inválidas (RN05)',
      () async {
        final request = DeliveryRequest(
          id: 'req-rule-6',
          orderId: 'order-600',
          customerId: 'client-1',
          storeId: 'store-1',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          status: DeliveryStatus.driverAssigned,
          assignedDriverId: 'driver-1',
          createdAt: now,
        );
        await deliveryRepository.createDeliveryRequest(request);

        // Intentar saltar directamente de driverAssigned a delivered
        final invalidTransition = await updateStatusUseCase(
          deliveryRequestId: 'req-rule-6',
          nextStatus: DeliveryStatus.delivered,
          requesterIdentity: driverUser,
        );
        expect(invalidTransition.isFailure, isTrue);
        expect(
          invalidTransition.failureOrNull?.message,
          contains('RN05: Transición no permitida'),
        );
      },
    );

    test('Regla 7: Imposibilidad de calificar entregas no completadas (RN-RATING-02)', () async {
      final activeRequest = DeliveryRequest(
        id: 'req-rule-7',
        orderId: 'order-700',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.onTheWay, // Aún en camino, no completada
        assignedDriverId: 'driver-1',
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(activeRequest);

      final ratingResult = await registerRatingUseCase(
        deliveryRequestId: 'req-rule-7',
        score: 5,
        customerIdentity: clientUser,
      );

      expect(ratingResult.isFailure, isTrue);
      expect(
        ratingResult.failureOrNull?.message,
        contains(
          'RN-RATING: Solo se puede calificar una entrega en estado delivered.',
        ),
      );
    });

    test('Regla 8: Una sola calificación por entrega (RN-RATING-04)', () async {
      final deliveredRequest = DeliveryRequest(
        id: 'req-rule-8',
        orderId: 'order-800',
        customerId: 'client-1',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.delivered,
        assignedDriverId: 'driver-1',
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(deliveredRequest);

      // Primera calificación exitosa
      final firstRating = await registerRatingUseCase(
        deliveryRequestId: 'req-rule-8',
        score: 5,
        customerIdentity: clientUser,
      );
      expect(firstRating.isSuccess, isTrue);

      // Segunda calificación rechazada
      final secondRating = await registerRatingUseCase(
        deliveryRequestId: 'req-rule-8',
        score: 4,
        customerIdentity: clientUser,
      );
      expect(secondRating.isFailure, isTrue);
      expect(
        secondRating.failureOrNull?.message,
        contains('RN-RATING: La solicitud de delivery ya fue calificada.'),
      );
    });

    test('Regla 9: Imposibilidad de que un usuario se califique a sí mismo (RN-RATING-06)', () async {
      // Cliente con mismo ID que el repartidor asignado
      final sameUserIdentity = makeIdentity(
        id: 'same-user-id',
        role: UserRole.client,
        name: 'Mismo Usuario',
      );

      final selfRequest = DeliveryRequest(
        id: 'req-rule-9',
        orderId: 'order-900',
        customerId: 'same-user-id',
        storeId: 'store-1',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 3.50,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.delivered,
        assignedDriverId: 'same-user-id',
        createdAt: now,
      );
      await deliveryRepository.createDeliveryRequest(selfRequest);

      final ratingResult = await registerRatingUseCase(
        deliveryRequestId: 'req-rule-9',
        score: 5,
        customerIdentity: sameUserIdentity,
      );

      expect(ratingResult.isFailure, isTrue);
      expect(
        ratingResult.failureOrNull?.message,
        contains('RN-RATING: Un usuario no puede calificar su propia entrega.'),
      );
    });
  });
}
