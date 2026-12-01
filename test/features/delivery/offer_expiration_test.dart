import 'package:bebidas_delivery_app/core/errors/exceptions.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_offer.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/driver_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/offer_status.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/role.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Delivery Offer Expiration and TTL Tests', () {
    final baseTime = DateTime(2026, 11, 17, 10, 0);

    test('1. Entidad DeliveryOffer rechaza expiresAt anterior a createdAt', () {
      expect(
        () => DeliveryOffer(
          id: 'off-exp-01',
          deliveryRequestId: 'req-001',
          driverId: 'drv-1',
          driverName: 'Repartidor 1',
          referenceFareInCents: 350,
          offeredFareInCents: 350,
          createdAt: baseTime,
          expiresAt: baseTime.subtract(const Duration(minutes: 5)),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test(
      '2. Comprobación de vigencia temporal determinística con fecha inyectada',
      () {
        final offer = DeliveryOffer(
          id: 'off-exp-02',
          deliveryRequestId: 'req-001',
          driverId: 'drv-1',
          driverName: 'Repartidor 1',
          referenceFareInCents: 350,
          offeredFareInCents: 350,
          createdAt: baseTime,
          expiresAt: baseTime.add(const Duration(minutes: 15)),
        );

        // Antes de la expiración: vigente
        expect(
          offer.isExpired(baseTime.add(const Duration(minutes: 10))),
          isFalse,
        );

        // En el límite exacto de expiración: no expirado (isAfter)
        expect(
          offer.isExpired(baseTime.add(const Duration(minutes: 15))),
          isFalse,
        );

        // Posterior a la expiración: expirado
        expect(
          offer.isExpired(baseTime.add(const Duration(minutes: 16))),
          isTrue,
        );
      },
    );

    test('3. Transición a estado expired mediante expire()', () {
      final offer = DeliveryOffer(
        id: 'off-exp-03',
        deliveryRequestId: 'req-001',
        driverId: 'drv-1',
        driverName: 'Repartidor 1',
        referenceFareInCents: 350,
        offeredFareInCents: 350,
        createdAt: baseTime,
        expiresAt: baseTime.add(const Duration(minutes: 15)),
      );

      final expired = offer.expire(
        respondedAt: baseTime.add(const Duration(minutes: 20)),
      );

      expect(expired.status, OfferStatus.expired);
      expect(expired.isExpiredStatus, isTrue);
      expect(expired.status.isTerminal, isTrue);
      expect(expired.respondedAt, baseTime.add(const Duration(minutes: 20)));
    });

    test('4. Repositorio rechaza aceptación de oferta expirada y la marca como expired', () async {
      final repository = MockDeliveryRepository(latency: Duration.zero);

      final request = DeliveryRequest(
        id: 'req-exp-10',
        orderId: 'ord-10',
        customerId: 'client-10',
        storeId: 'store-10',
        originAddress: 'Origen',
        destinationAddress: 'Destino',
        referenceFare: 4.00,
        isOrderConfirmedByStore: true,
        createdAt: baseTime,
      );
      await repository.createDeliveryRequest(request);

      final driver = Driver(
        id: 'drv-10',
        name: 'Carlos Repartidor',
        phoneNumber: '099111222',
        status: DriverStatus.available,
        createdAt: baseTime,
      );
      repository.registerDriver(driver);

      final expiredOffer = DeliveryOffer(
        id: 'off-exp-10',
        deliveryRequestId: 'req-exp-10',
        driverId: 'drv-10',
        driverName: 'Carlos Repartidor',
        referenceFareInCents: 400,
        offeredFareInCents: 400,
        createdAt: baseTime,
        expiresAt: baseTime.add(const Duration(minutes: 10)),
      );
      repository.registerOffer(expiredOffer);

      // Intentar aceptar la oferta en un momento posterior a expiresAt
      final acceptAttemptTime = baseTime.add(const Duration(minutes: 15));
      final acceptResult = await repository.acceptDeliveryOffer(
        offerId: 'off-exp-10',
        requesterUserId: 'client-10',
        requesterRole: Role.client,
        respondedAt: acceptAttemptTime,
      );

      // Verificaciones:
      // 1. Debe fallar con regla de negocio
      expect(acceptResult.isFailure, isTrue);
      expect(
        acceptResult.failureOrNull?.message,
        contains('RN-OFFER-09: La oferta ha expirado y no puede ser aceptada.'),
      );

      // 2. La oferta debe quedar marcada como expirada en el repositorio
      final updatedOfferResult = await repository.getDeliveryOfferById(
        'off-exp-10',
      );
      expect(updatedOfferResult.isSuccess, isTrue);
      expect(updatedOfferResult.dataOrNull?.status, OfferStatus.expired);

      // 3. La solicitud no debe haber sido asignada y permanece en pendingOffer
      final updatedRequestResult = await repository.getDeliveryRequestById(
        'req-exp-10',
      );
      expect(updatedRequestResult.isSuccess, isTrue);
      expect(
        updatedRequestResult.dataOrNull?.status,
        DeliveryStatus.pendingOffer,
      );
      expect(updatedRequestResult.dataOrNull?.assignedDriverId, isNull);

      // 4. El repartidor debe seguir disponible
      final driverStatusResult = await repository.getDriverAvailability(
        'drv-10',
      );
      expect(driverStatusResult.dataOrNull, DriverStatus.available);
    });

    test(
      '5. Oferta vigente con fecha de expiración futura se acepta con éxito',
      () async {
        final repository = MockDeliveryRepository(latency: Duration.zero);

        final request = DeliveryRequest(
          id: 'req-valid-11',
          orderId: 'ord-11',
          customerId: 'client-11',
          storeId: 'store-11',
          originAddress: 'Origen',
          destinationAddress: 'Destino',
          referenceFare: 3.50,
          isOrderConfirmedByStore: true,
          createdAt: baseTime,
        );
        await repository.createDeliveryRequest(request);

        final driver = Driver(
          id: 'drv-11',
          name: 'Ana Repartidora',
          phoneNumber: '099333444',
          status: DriverStatus.available,
          createdAt: baseTime,
        );
        repository.registerDriver(driver);

        final validOffer = DeliveryOffer(
          id: 'off-valid-11',
          deliveryRequestId: 'req-valid-11',
          driverId: 'drv-11',
          driverName: 'Ana Repartidora',
          referenceFareInCents: 350,
          offeredFareInCents: 350,
          createdAt: baseTime,
          expiresAt: baseTime.add(const Duration(minutes: 30)),
        );
        repository.registerOffer(validOffer);

        // Aceptar dentro del tiempo de vigencia
        final acceptResult = await repository.acceptDeliveryOffer(
          offerId: 'off-valid-11',
          requesterUserId: 'client-11',
          requesterRole: Role.client,
          respondedAt: baseTime.add(const Duration(minutes: 10)),
        );

        expect(acceptResult.isSuccess, isTrue);
        final updatedRequest = acceptResult.dataOrNull!;
        expect(updatedRequest.status, DeliveryStatus.driverAssigned);
        expect(updatedRequest.assignedDriverId, 'drv-11');
      },
    );
  });
}
