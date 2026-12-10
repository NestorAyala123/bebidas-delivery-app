import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/core/config/supabase_config.dart';

void main() {
  group('SupabaseConfig', () {
    test('isConfigured devuelve false cuando no se inyectan variables', () {
      // En el entorno de pruebas no se ejecuta
      // --dart-define-from-file, por lo que las constantes están vacías.
      expect(SupabaseConfig.url, isEmpty);
      expect(SupabaseConfig.anonKey, isEmpty);
      expect(SupabaseConfig.isConfigured, isFalse);
    });

    test('assertConfigured lanza StateError cuando faltan ambas variables', () {
      expect(
        () => SupabaseConfig.assertConfigured(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('SUPABASE_URL'),
          ),
        ),
      );
    });

    test(
      'assertConfigured incluye instrucciones sobre --dart-define-from-file',
      () {
        expect(
          () => SupabaseConfig.assertConfigured(),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('--dart-define-from-file'),
            ),
          ),
        );
      },
    );
  });
}
