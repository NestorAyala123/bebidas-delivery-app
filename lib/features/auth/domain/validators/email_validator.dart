/// Validación estándar de formato de correo electrónico.
class EmailValidator {
  EmailValidator._();

  static final RegExp _pattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static bool isValid(String raw) => _pattern.hasMatch(raw.trim());
}
