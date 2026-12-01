import 'package:bebidas_delivery_app/core/errors/exceptions.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/utils/delivery_money_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeliveryMoneyConverter Standardized Currency Tests', () {
    test('1. Conversión exacta de double a centavos (casos típicos)', () {
      expect(DeliveryMoneyConverter.doubleToCents(3.25), 325);
      expect(DeliveryMoneyConverter.doubleToCents(10.00), 1000);
      expect(DeliveryMoneyConverter.doubleToCents(0.01), 1);
      expect(DeliveryMoneyConverter.doubleToCents(15.99), 1599);
    });

    test('2. Conversión exacta de centavos a double', () {
      expect(DeliveryMoneyConverter.centsToDouble(325), 3.25);
      expect(DeliveryMoneyConverter.centsToDouble(1000), 10.00);
      expect(DeliveryMoneyConverter.centsToDouble(1), 0.01);
      expect(DeliveryMoneyConverter.centsToDouble(0), 0.0);
    });

    test('3. Protección contra fracciones de centavo (más de 2 decimales)', () {
      expect(
        () => DeliveryMoneyConverter.doubleToCents(3.255),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.doubleToCents(0.001),
        throwsA(isA<DomainException>()),
      );
    });

    test('4. Rechaza valores no finitos o menores o iguales a cero', () {
      expect(
        () => DeliveryMoneyConverter.doubleToCents(0.0),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.doubleToCents(-5.0),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.doubleToCents(double.nan),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.doubleToCents(double.infinity),
        throwsA(isA<DomainException>()),
      );
    });

    test(
      '5. Validación de límite superior (\$100,000.00 = 10,000,000 centavos)',
      () {
        expect(DeliveryMoneyConverter.doubleToCents(100000.00), 10000000);
        expect(
          () => DeliveryMoneyConverter.doubleToCents(100000.01),
          throwsA(isA<DomainException>()),
        );
      },
    );

    test('6. Parseo textual a centavos normalizando ceros a la izquierda', () {
      expect(DeliveryMoneyConverter.parseTextToCents('004.50'), 450);
      expect(DeliveryMoneyConverter.parseTextToCents('0005'), 500);
      expect(DeliveryMoneyConverter.parseTextToCents('  12.30  '), 1230);
      expect(DeliveryMoneyConverter.parseTextToCents('2.5'), 250);
    });

    test('7. Parseo textual rechaza entradas no numéricas o con más de dos decimales', () {
      expect(
        () => DeliveryMoneyConverter.parseTextToCents('abc'),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.parseTextToCents('12.345'),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DeliveryMoneyConverter.parseTextToCents('-4.00'),
        throwsA(isA<DomainException>()),
      );
    });

    test('8. Formateo legible en formato \$0.00', () {
      expect(DeliveryMoneyConverter.formatCents(325), '\$3.25');
      expect(DeliveryMoneyConverter.formatCents(1000), '\$10.00');
      expect(DeliveryMoneyConverter.formatCents(5), '\$0.05');
    });
  });
}
