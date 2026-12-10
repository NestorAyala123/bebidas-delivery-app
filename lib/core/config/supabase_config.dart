/// Configuración centralizada de Supabase.
///
/// Los valores se inyectan en tiempo de compilación mediante:
///   flutter run --dart-define-from-file=supabase.development.json
///   flutter build apk --dart-define-from-file=supabase.production.json
///
/// Las claves NUNCA se almacenan en el repositorio.
/// La clave anon de Supabase es pública por diseño y se protege mediante RLS.
class SupabaseConfig {
  SupabaseConfig._();

  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// URL del proyecto Supabase.
  static String get url => _url;

  /// Clave anónima del proyecto Supabase.
  static String get anonKey => _anonKey;

  /// Indica si las variables de entorno necesarias están presentes.
  static bool get isConfigured => _url.isNotEmpty && _anonKey.isNotEmpty;

  /// Lanza [StateError] si las variables de entorno no están configuradas.
  /// Se llama durante la inicialización para detectar el problema temprano
  /// con un mensaje comprensible.
  static void assertConfigured() {
    if (_url.isEmpty && _anonKey.isEmpty) {
      throw StateError(
        'Faltan SUPABASE_URL y SUPABASE_ANON_KEY.\n'
        'Ejecuta la aplicación con:\n'
        '  flutter run --dart-define-from-file=supabase.development.json\n'
        'El archivo supabase.development.json debe contener:\n'
        '  { "SUPABASE_URL": "...", "SUPABASE_ANON_KEY": "..." }',
      );
    }
    if (_url.isEmpty) {
      throw StateError(
        'Falta SUPABASE_URL.\n'
        'Verifica que supabase.development.json contenga la clave "SUPABASE_URL".',
      );
    }
    if (_anonKey.isEmpty) {
      throw StateError(
        'Falta SUPABASE_ANON_KEY.\n'
        'Verifica que supabase.development.json contenga la clave "SUPABASE_ANON_KEY".',
      );
    }
  }
}
