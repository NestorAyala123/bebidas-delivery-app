import '../../../../core/errors/exceptions.dart';

/// Utilidad pura de dominio para estandarizar y centralizar conversiones monetarias
/// entre unidades decimales (`double`), entradas de texto y centavos enteros canónicos (`int`).
///
/// Protege la aritmética contra errores de redondeo IEEE 754 y valida límites financieros.
class DeliveryMoneyConverter {
  /// Importe máximo permitido en centavos ($100,000.00).
  static const int maxCents = 10000000;

  /// Máximo número de unidades enteras permitidas ($100,000).
  static const int maxIntegerUnits = 100000;

  /// Convierte un monto decimal (`double`) a centavos enteros (`int`).
  /// Rechaza NaN, infinitos, negativos, ceros y fracciones de centavo.
  static int doubleToCents(double amount, [String fieldName = 'El importe']) {
    if (amount.isNaN || amount.isInfinite || amount <= 0) {
      throw DomainException(
        '$fieldName debe ser un número positivo finito mayor a 0.',
      );
    }

    final int cents = (amount * 100).round();
    final double reconstructed = cents / 100.0;

    // Validación estricta de precisión decimal (máximo 2 dígitos decimales exactos)
    if ((reconstructed - amount).abs() > 0.0001) {
      throw DomainException(
        '$fieldName ($amount) contiene fracciones de centavo o más de dos decimales.',
      );
    }

    if (cents > maxCents) {
      throw DomainException(
        '$fieldName excede el importe máximo permitido de \$${(maxCents / 100).toStringAsFixed(2)}.',
      );
    }

    return cents;
  }

  /// Convierte centavos enteros a unidades decimales exactas de lectura.
  static double centsToDouble(int cents) {
    if (cents < 0) {
      throw const DomainException('Los centavos no pueden ser negativos.');
    }
    return cents / 100.0;
  }

  /// Parsea una cadena de texto introducida por el usuario directamente a centavos enteros,
  /// normalizando ceros a la izquierda y validando decimales antes de la conversión.
  static int parseTextToCents(String input, [String fieldName = 'El importe']) {
    final trimmed = input.trim();

    final regex = RegExp(r'^\d+(\.\d{1,2})?$');
    if (!regex.hasMatch(trimmed)) {
      throw DomainException(
        '$fieldName debe ser un importe numérico positivo con máximo dos decimales.',
      );
    }

    final parts = trimmed.split('.');
    final rawIntegerPart = parts[0];

    // Normalización de ceros iniciales
    final normalizedIntegerPart = rawIntegerPart.replaceFirst(
      RegExp(r'^0+(?!$)'),
      '',
    );

    if (normalizedIntegerPart.length > maxIntegerUnits.toString().length) {
      throw DomainException(
        '$fieldName excede el importe máximo permitido de \$${(maxCents / 100).toStringAsFixed(2)}.',
      );
    }

    final int integerPart = int.parse(normalizedIntegerPart);
    if (integerPart > maxIntegerUnits) {
      throw DomainException(
        '$fieldName excede el importe máximo permitido de \$${(maxCents / 100).toStringAsFixed(2)}.',
      );
    }

    final int decimalPart = parts.length > 1
        ? int.parse(parts[1].padRight(2, '0'))
        : 0;

    final int totalCents = (integerPart * 100) + decimalPart;

    if (totalCents <= 0) {
      throw DomainException('$fieldName debe ser estrictamente mayor a 0.');
    }

    if (totalCents > maxCents) {
      throw DomainException(
        '$fieldName excede el importe máximo permitido de \$${(maxCents / 100).toStringAsFixed(2)}.',
      );
    }

    return totalCents;
  }

  /// Formatea centavos para presentación al usuario en formato `$0.00`.
  static String formatCents(int cents) =>
      '\$${centsToDouble(cents).toStringAsFixed(2)}';
}
