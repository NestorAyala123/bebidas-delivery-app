import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';

/// Inicializa Supabase una única vez durante el arranque de la aplicación.
///
/// Garantías:
/// - Llama a [Supabase.initialize] solo si aún no se inicializó.
/// - Valida la presencia de las variables de entorno antes de intentar
///   la conexión y lanza un [StateError] con instrucciones claras si faltan.
/// - No imprime ni registra los valores de las credenciales.
class SupabaseInitializer {
  SupabaseInitializer._();

  static bool _initialized = false;

  /// Inicializa Supabase con las variables de compilación.
  /// Si ya fue inicializado previamente no hace nada.
  static Future<void> initialize() async {
    if (_initialized) return;

    SupabaseConfig.assertConfigured();

    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
      debug: false,
    );

    _initialized = true;
  }

  /// Proporciona acceso al cliente Supabase ya inicializado.
  /// Lanza [StateError] si se llama antes de [initialize].
  static SupabaseClient get client {
    if (!_initialized) {
      throw StateError(
        'SupabaseInitializer.initialize() debe ejecutarse antes de acceder al cliente.',
      );
    }
    return Supabase.instance.client;
  }

  /// Solo para uso en pruebas: reinicia el estado del inicializador.
  static void resetForTesting() {
    _initialized = false;
  }
}
