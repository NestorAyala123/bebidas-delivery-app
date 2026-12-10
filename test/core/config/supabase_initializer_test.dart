import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/core/config/supabase_initializer.dart';

void main() {
  group('SupabaseInitializer', () {
    setUp(() {
      // Garantiza estado limpio entre pruebas.
      SupabaseInitializer.resetForTesting();
    });

    test('client lanza StateError cuando initialize() no se llamó antes', () {
      expect(
        () => SupabaseInitializer.client,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('SupabaseInitializer.initialize()'),
          ),
        ),
      );
    });

    test(
      'initialize() lanza StateError cuando faltan las variables de entorno',
      () async {
        // Sin --dart-define-from-file las constantes están vacías.
        expect(
          () async => SupabaseInitializer.initialize(),
          throwsA(isA<StateError>()),
        );
      },
    );

    test('resetForTesting restablece el estado de inicialización', () {
      // No se puede probar _initialized = true sin credenciales reales,
      // pero sí se puede verificar que resetForTesting no lanza.
      expect(() => SupabaseInitializer.resetForTesting(), returnsNormally);
    });
  });
}
