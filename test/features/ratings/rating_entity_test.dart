import 'package:bebidas_delivery_app/features/ratings/domain/entities/rating.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Rating Entity Invariant Tests', () {
    final now = DateTime(2026, 11, 17, 10, 0);

    test('1. Crea una calificación válida con score 5 y comentario', () {
      final rating = Rating(
        id: 'rat-101',
        deliveryRequestId: 'req-001',
        customerId: 'client-1',
        driverId: 'driver-1',
        score: 5,
        comment: 'Excelente servicio, muy rápido.',
        createdAt: now,
      );

      expect(rating.id, 'rat-101');
      expect(rating.deliveryRequestId, 'req-001');
      expect(rating.customerId, 'client-1');
      expect(rating.driverId, 'driver-1');
      expect(rating.score, 5);
      expect(rating.hasComment, isTrue);
      expect(rating.normalizedComment, 'Excelente servicio, muy rápido.');
    });

    test('2. Permite calificación válida sin comentario', () {
      final rating = Rating(
        id: 'rat-102',
        deliveryRequestId: 'req-002',
        customerId: 'client-1',
        driverId: 'driver-2',
        score: 4,
        createdAt: now,
      );

      expect(rating.hasComment, isFalse);
      expect(rating.normalizedComment, isNull);
    });

    test('3. Rechaza score menor a 1 o mayor a 5', () {
      expect(
        () => Rating(
          id: 'rat-103',
          deliveryRequestId: 'req-003',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 0,
          createdAt: now,
        ),
        throwsA(isA<AssertionError>()),
      );

      expect(
        () => Rating(
          id: 'rat-104',
          deliveryRequestId: 'req-003',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 6,
          createdAt: now,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test(
      '4. RN-RATING: Rechaza auto-calificación cuando customerId == driverId',
      () {
        expect(
          () => Rating(
            id: 'rat-105',
            deliveryRequestId: 'req-004',
            customerId: 'user-same',
            driverId: 'user-same',
            score: 5,
            createdAt: now,
          ),
          throwsA(isA<AssertionError>()),
        );
      },
    );

    test('5. Rechaza campos de identificación vacíos', () {
      expect(
        () => Rating(
          id: '   ',
          deliveryRequestId: 'req-005',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 5,
          createdAt: now,
        ),
        throwsA(isA<AssertionError>()),
      );

      expect(
        () => Rating(
          id: 'rat-106',
          deliveryRequestId: '',
          customerId: 'client-1',
          driverId: 'driver-1',
          score: 5,
          createdAt: now,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}
