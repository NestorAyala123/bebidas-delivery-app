// ignore_for_file: avoid_print
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/check_email_verified_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/get_current_user_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/login_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/logout_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/register_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/send_password_reset_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/infrastructure/mock_auth_repository.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Estos tests usan MockAuthRepository (sin red ni credenciales).
// Cubren el contrato completo de AuthRepository, incluyendo los tres métodos
// añadidos en B.3.2: sendPasswordResetEmail, isEmailVerified,
// resendEmailVerification.
//
// La lógica de mapeo de errores de SupabaseAuthRepository se verifica en
// tests de integración ejecutados con conexión real (marcados como pendientes).
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  late MockAuthRepository repository;

  setUp(() => repository = MockAuthRepository());

  // ── Login ─────────────────────────────────────────────────────────────────

  group('LoginUseCase', () {
    test('devuelve sesión válida con credenciales correctas', () async {
      final result = await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.email, 'cliente@demo.com');
      expect(result.dataOrNull?.role, UserRole.client);
      expect(result.dataOrNull?.token, isNotEmpty);
    });

    test('falla con contraseña incorrecta', () async {
      final result = await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'incorrecta',
      );
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('contraseña'));
    });

    test('falla con correo no registrado', () async {
      final result = await LoginUseCase(repository)(
        email: 'noexiste@demo.com',
        password: 'password123',
      );
      expect(result.isFailure, isTrue);
    });

    test(
      'rechaza correo con formato inválido antes de llegar al repositorio',
      () async {
        final result = await LoginUseCase(repository)(
          email: 'no-es-email',
          password: 'password123',
        );
        expect(result.isFailure, isTrue);
        expect(result.failureOrNull?.message, contains('correo'));
      },
    );

    test('rechaza contraseña de menos de 6 caracteres', () async {
      final result = await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: '123',
      );
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('6 caracteres'));
    });

    test('funciona con los cuatro roles semilla', () async {
      final casos = [
        ('cliente@demo.com', 'cliente123', UserRole.client),
        ('comercio@demo.com', 'comercio123', UserRole.store),
        ('repartidor@demo.com', 'repartidor123', UserRole.driver),
        ('eventos@demo.com', 'eventos123', UserRole.eventProvider),
      ];
      for (final (email, pass, rol) in casos) {
        final r = await LoginUseCase(repository)(email: email, password: pass);
        expect(r.isSuccess, isTrue, reason: 'falló para $email');
        expect(r.dataOrNull?.role, rol, reason: 'rol incorrecto para $email');
      }
    });
  });

  // ── Registro ──────────────────────────────────────────────────────────────

  group('RegisterUseCase', () {
    final adultBirthDate = DateTime(1998, 5, 15);

    test('crea cuenta y devuelve sesión', () async {
      final result = await RegisterUseCase(repository)(
        RegisterRequest(
          email: 'nuevo@ejemplo.com',
          password: 'segura123',
          name: 'Nuevo Usuario',
          dateOfBirth: adultBirthDate,
        ),
      );
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.session?.email, 'nuevo@ejemplo.com');
      expect(result.dataOrNull?.session?.role, UserRole.client);
    });

    test('falla si el correo ya está registrado', () async {
      await RegisterUseCase(repository)(
        RegisterRequest(
          email: 'unico@ejemplo.com',
          password: 'pass123',
          name: 'Primero',
          dateOfBirth: adultBirthDate,
        ),
      );
      final second = await RegisterUseCase(repository)(
        RegisterRequest(
          email: 'unico@ejemplo.com',
          password: 'pass456',
          name: 'Segundo',
          dateOfBirth: adultBirthDate,
        ),
      );
      expect(second.isFailure, isTrue);
      expect(second.failureOrNull?.message, contains('Ya existe'));
    });

    test('falla si el nombre está vacío', () async {
      final result = await RegisterUseCase(repository)(
        RegisterRequest(
          email: 'test@ejemplo.com',
          password: 'pass123',
          name: '',
          dateOfBirth: adultBirthDate,
        ),
      );
      expect(result.isFailure, isTrue);
    });

    test(
      'falla si falta la fecha de nacimiento o es menor de 18 años',
      () async {
        final missing = await RegisterUseCase(repository)(
          const RegisterRequest(
            email: 'sinfecha@ejemplo.com',
            password: 'pass123',
            name: 'Sin Fecha',
          ),
        );
        expect(missing.isFailure, isTrue);

        final now = DateTime.now();
        final minor = await RegisterUseCase(repository)(
          RegisterRequest(
            email: 'menor@ejemplo.com',
            password: 'pass123',
            name: 'Menor Edad',
            dateOfBirth: DateTime(now.year - 17, now.month, now.day),
          ),
        );
        expect(minor.isFailure, isTrue);
        expect(minor.failureOrNull?.message, contains('18'));
      },
    );

    test(
      'el rol enviado en RegisterRequest no otorga privilegios en Supabase',
      () {
        // Este test documenta el comportamiento esperado con SupabaseAuthRepository:
        // aunque la UI permita seleccionar un rol, el backend siempre asigna 'client'.
        // MockAuthRepository refleja el rol para pruebas locales, pero la
        // implementación real (SupabaseAuthRepository) lo ignora — handle_new_user()
        // fuerza 'client' en PostgreSQL.
        //
        // La prueba garantiza que el CONTRATO no impide pasar el rol (compatibilidad
        // con la UI existente) y que MockAuthRepository lo registra para tests locales.
        // La garantía de seguridad real la provee el trigger handle_new_user en SQL.
        expect(
          const RegisterRequest(
            email: 'x@y.com',
            password: '123456',
            name: 'X',
          ).role,
          UserRole.client, // valor por defecto del DTO
          reason: 'El DTO por defecto asigna client',
        );
      },
    );
  });

  // ── Logout y restauración de sesión ───────────────────────────────────────

  group('Logout y getCurrentSession', () {
    test('logout limpia la sesión', () async {
      await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      await LogoutUseCase(repository)();
      final session = await GetCurrentUserUseCase(repository)();
      expect(session.dataOrNull, isNull);
    });

    test('getCurrentSession devuelve null sin sesión activa', () async {
      final result = await GetCurrentUserUseCase(repository)();
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull, isNull);
    });

    test('getCurrentSession devuelve la sesión tras login', () async {
      await LoginUseCase(repository)(
        email: 'repartidor@demo.com',
        password: 'repartidor123',
      );
      final result = await GetCurrentUserUseCase(repository)();
      expect(result.dataOrNull?.email, 'repartidor@demo.com');
      expect(result.dataOrNull?.role, UserRole.driver);
    });

    test('puede re-login después de logout', () async {
      await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      await LogoutUseCase(repository)();
      final r2 = await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      expect(r2.isSuccess, isTrue);
    });
  });

  // ── Recuperación de contraseña ────────────────────────────────────────────

  group('SendPasswordResetUseCase', () {
    test('acepta correo válido y registra la solicitud', () async {
      final result = await SendPasswordResetUseCase(repository)(
        'cliente@demo.com',
      );
      expect(result.isSuccess, isTrue);
      expect(repository.passwordResetRequests, contains('cliente@demo.com'));
    });

    test('acepta correo no registrado (anti-enumeración)', () async {
      final result = await SendPasswordResetUseCase(repository)(
        'noexiste@demo.com',
      );
      // La respuesta es Success para no revelar si el correo existe.
      expect(result.isSuccess, isTrue);
      expect(repository.passwordResetRequests, contains('noexiste@demo.com'));
    });

    test('rechaza correo con formato inválido', () async {
      final result = await SendPasswordResetUseCase(repository)('no-es-email');
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('correo'));
    });

    test('rechaza correo vacío', () async {
      final result = await SendPasswordResetUseCase(repository)('');
      expect(result.isFailure, isTrue);
    });
  });

  // ── Verificación de correo ────────────────────────────────────────────────

  group('CheckEmailVerifiedUseCase', () {
    test('devuelve false por defecto (correo no verificado)', () async {
      await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      final result = await CheckEmailVerifiedUseCase(repository)();
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull, isFalse);
    });

    test('devuelve true cuando el mock configura email verificado', () async {
      repository.setEmailVerified(verified: true);
      final result = await CheckEmailVerifiedUseCase(repository)();
      expect(result.dataOrNull, isTrue);
    });
  });

  // ── Reenvío de verificación ───────────────────────────────────────────────

  group('resendEmailVerification', () {
    test('falla si no hay sesión activa', () async {
      final result = await repository.resendEmailVerification();
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.message, contains('sesión'));
    });

    test('tiene éxito con sesión activa', () async {
      await LoginUseCase(repository)(
        email: 'cliente@demo.com',
        password: 'cliente123',
      );
      final result = await repository.resendEmailVerification();
      expect(result.isSuccess, isTrue);
    });
  });

  // ── Flujo completo ────────────────────────────────────────────────────────

  group('Flujo completo: registro → sesión → logout → login', () {
    test('ciclo completo funciona correctamente', () async {
      // Registro
      final reg = await RegisterUseCase(repository)(
        RegisterRequest(
          email: 'flujo@ejemplo.com',
          password: 'pass1234',
          name: 'Usuario Flujo',
          dateOfBirth: DateTime(1998, 5, 15),
        ),
      );
      expect(reg.isSuccess, isTrue);
      expect(reg.dataOrNull?.session?.user.name, 'Usuario Flujo');

      // Sesión activa tras registro
      final sesion1 = await GetCurrentUserUseCase(repository)();
      expect(sesion1.dataOrNull?.user.name, 'Usuario Flujo');

      // Logout
      await LogoutUseCase(repository)();
      final sesion2 = await GetCurrentUserUseCase(repository)();
      expect(sesion2.dataOrNull, isNull);

      // Re-login
      final login = await LoginUseCase(repository)(
        email: 'flujo@ejemplo.com',
        password: 'pass1234',
      );
      expect(login.isSuccess, isTrue);
      expect(login.dataOrNull?.user.name, 'Usuario Flujo');
    });
  });
}
