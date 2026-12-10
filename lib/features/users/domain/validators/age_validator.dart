/// Reglas de cálculo y validación de mayoría de edad (+18) alineadas con SQL.
class AgeValidator {
  AgeValidator._();

  static const int minimumAge = 18;
  static const int maxAgeYears = 120;

  /// Calcula la edad exacta en años completos considerando mes y día.
  static int calculateAge(DateTime birthDate, {DateTime? now}) {
    final today = now ?? DateTime.now();
    var age = today.year - birthDate.year;
    if (today.month < birthDate.month ||
        (today.month == birthDate.month && today.day < birthDate.day)) {
      age--;
    }
    return age;
  }

  /// Formatea [date] como `yyyy-MM-dd` (formato `date` de PostgreSQL/Supabase).
  static String formatIsoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Parsea una fecha ingresada en formato `yyyy-MM-dd` o `dd/MM/yyyy`.
  /// Verifica que el calendario sea válido (ej. rechaza 31/02).
  static DateTime? parseDateInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$')
        .firstMatch(trimmed);
    int? year;
    int? month;
    int? day;
    if (isoMatch != null) {
      year = int.tryParse(isoMatch.group(1)!);
      month = int.tryParse(isoMatch.group(2)!);
      day = int.tryParse(isoMatch.group(3)!);
    } else {
      final latamMatch = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$')
          .firstMatch(trimmed);
      if (latamMatch != null) {
        day = int.tryParse(latamMatch.group(1)!);
        month = int.tryParse(latamMatch.group(2)!);
        year = int.tryParse(latamMatch.group(3)!);
      }
    }

    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  /// Valida que [birthDate] no sea futura, no supere 120 años y sea >= 18 años.
  /// Devuelve un mensaje de error legible o `null` si es válida.
  static String? validateAdultBirthDate(DateTime? birthDate, {DateTime? now}) {
    if (birthDate == null) {
      return 'Debes ingresar tu fecha de nacimiento (+18).';
    }
    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final normalizedBirth = DateTime(
      birthDate.year,
      birthDate.month,
      birthDate.day,
    );

    if (normalizedBirth.isAfter(todayDate)) {
      return 'La fecha de nacimiento no puede ser futura.';
    }

    final oldestAllowed = DateTime(
      todayDate.year - maxAgeYears,
      todayDate.month,
      todayDate.day,
    );
    if (normalizedBirth.isBefore(oldestAllowed)) {
      return 'Ingresa una fecha de nacimiento válida.';
    }

    if (calculateAge(normalizedBirth, now: todayDate) < minimumAge) {
      return 'Debes tener al menos 18 años para registrarte.';
    }

    return null;
  }
}
