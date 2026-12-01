import 'package:bebidas_delivery_app/features/ratings/domain/entities/rating.dart';
import 'package:bebidas_delivery_app/features/ratings/infrastructure/repositories/mock_rating_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MockRatingRepository Contract and Persistence Tests', () {
    late MockRatingRepository repository;
    final now = DateTime(2026, 11, 17, 10, 0);

    setUp(() {
      repository = MockRatingRepository();
    });

    test(
      '1. Registra y consulta una calificación por deliveryRequestId',
      () async {
        final rating = Rating(
          id: 'rat-001',
          deliveryRequestId: 'req-001',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 5,
          comment: 'Excelente repartidor.',
          createdAt: now,
        );

        final result = await repository.submitRating(rating);
        expect(result.isSuccess, isTrue);

        final fetched = await repository.getRatingByDeliveryRequestId(
          'req-001',
        );
        expect(fetched.isSuccess, isTrue);
        expect(fetched.dataOrNull?.id, 'rat-001');
        expect(fetched.dataOrNull?.score, 5);
        expect(fetched.dataOrNull?.comment, 'Excelente repartidor.');
      },
    );

    test(
      '2. Devuelve null cuando una solicitud no ha sido calificada',
      () async {
        final fetched = await repository.getRatingByDeliveryRequestId(
          'req-unrated',
        );
        expect(fetched.isSuccess, isTrue);
        expect(fetched.dataOrNull, isNull);
      },
    );

    test(
      '3. Impide registrar dos calificaciones para la misma solicitud',
      () async {
        final rating1 = Rating(
          id: 'rat-002',
          deliveryRequestId: 'req-002',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 4,
          createdAt: now,
        );
        final rating2 = Rating(
          id: 'rat-003',
          deliveryRequestId: 'req-002',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 5,
          createdAt: now.add(const Duration(minutes: 5)),
        );

        final result1 = await repository.submitRating(rating1);
        expect(result1.isSuccess, isTrue);

        final result2 = await repository.submitRating(rating2);
        expect(result2.isFailure, isTrue);
        expect(
          result2.failureOrNull?.message,
          contains('RN-RATING: La solicitud ya fue calificada.'),
        );
      },
    );

    test(
      '4. Consulta las calificaciones acumuladas recibidas por un repartidor',
      () async {
        final r1 = Rating(
          id: 'rat-010',
          deliveryRequestId: 'req-010',
          customerId: 'client-1',
          driverId: 'driver-alpha',
          score: 5,
          createdAt: now,
        );
        final r2 = Rating(
          id: 'rat-011',
          deliveryRequestId: 'req-011',
          customerId: 'client-2',
          driverId: 'driver-alpha',
          score: 4,
          createdAt: now.add(const Duration(hours: 1)),
        );
        final r3 = Rating(
          id: 'rat-012',
          deliveryRequestId: 'req-012',
          customerId: 'client-3',
          driverId: 'driver-beta',
          score: 3,
          createdAt: now.add(const Duration(hours: 2)),
        );

        await repository.submitRating(r1);
        await repository.submitRating(r2);
        await repository.submitRating(r3);

        final alphaRatings = await repository.getRatingsForUser('driver-alpha');
        expect(alphaRatings.isSuccess, isTrue);
        expect(alphaRatings.dataOrNull?.length, 2);

        final betaRatings = await repository.getRatingsForUser('driver-beta');
        expect(betaRatings.isSuccess, isTrue);
        expect(betaRatings.dataOrNull?.length, 1);
      },
    );
  });
}
