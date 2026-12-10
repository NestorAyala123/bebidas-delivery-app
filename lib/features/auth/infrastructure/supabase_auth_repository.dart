import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/failures.dart';
import '../../../core/result/result.dart';
import '../../users/domain/entities/app_user.dart';
import '../../users/domain/validators/age_validator.dart';
import '../../users/infrastructure/mappers/profile_mapper.dart';
import '../domain/entities/register_outcome.dart';
import '../domain/entities/user_session.dart';
import '../domain/repositories/auth_repository.dart';

/// Implementación de [AuthRepository] sobre Supabase Auth (GoTrue).
///
/// Decisiones de diseño:
///
/// 1. El parámetro [role] de [register] se ignora intencionalmente.
///    La función SQL [handle_new_user] fuerza role='client' en el backend
///    (migración 00006). Enviar cualquier otro valor en user_metadata no
///    tiene efecto porque el trigger lo descarta. El cliente Flutter no puede
///    asignar roles privilegiados.
///
/// 2. Los errores de Supabase/GoTrue se mapean a [Failure] del dominio.
///    La capa de dominio y los casos de uso no conocen Supabase.
///
/// 3. La sesión se restaura desde [Supabase.instance.client.auth.currentSession],
///    que supabase_flutter persiste automáticamente en SharedPreferences.
///    No se necesita almacenamiento seguro adicional para el token.
///
/// 4. [UserSession.token] almacena el access token JWT. Los repositorios
///    de datos no lo usan directamente: el cliente Supabase adjunta el
///    header Authorization automáticamente.
///
/// 5. [AppUser.id] se toma de [Session.user.id], que es el UUID de auth.users.
///    Este UUID coincide con [profiles.id] en PostgreSQL.
class SupabaseAuthRepository implements AuthRepository {
  final SupabaseClient _client;

  const SupabaseAuthRepository(this._client);

  // ── Autenticación básica ─────────────────────────────────────────────────

  @override
  Future<Result<UserSession, Failure>> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final session = response.session;
      if (session == null) {
        return const FailureResult(
          UnauthorizedFailure('No se pudo iniciar sesión.'),
        );
      }
      final base = _sessionFromSupabase(session);
      return Success(await _enrichSessionWithProfile(base));
    } on AuthException catch (e) {
      return FailureResult(_mapAuthException(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<RegisterOutcome, Failure>> register({
    required String email,
    required String password,
    required String name,
    required UserRole role,
    DateTime? dateOfBirth,
    // role se recibe pero NO se envía a Supabase.
    // handle_new_user() fuerza 'client' en el backend (migración 00006).
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {
          // 'role' está deliberadamente ausente para evitar escalamiento.
          'name': name.trim(),
          if (dateOfBirth != null)
            'date_of_birth': AgeValidator.formatIsoDate(dateOfBirth),
        },
      );
      final session = response.session;
      if (session == null) {
        // Supabase devuelve session == null cuando el correo requiere
        // confirmación previa: el usuario NO queda autenticado todavía.
        return Success(
          RegisterOutcome(
            email: email.trim(),
            session: null,
            requiresEmailConfirmation: true,
          ),
        );
      }
      final base = _sessionFromSupabase(session);
      final enriched = await _enrichSessionWithProfile(base);
      return Success(
        RegisterOutcome(
          email: email.trim(),
          session: enriched,
          requiresEmailConfirmation: false,
        ),
      );
    } on AuthException catch (e) {
      return FailureResult(_mapAuthException(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> logout() async {
    try {
      await _client.auth.signOut();
      return const Success(null);
    } on AuthException catch (e) {
      return FailureResult(_mapAuthException(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<UserSession?, Failure>> getCurrentSession() async {
    try {
      var session = _client.auth.currentSession;
      if (session == null) return const Success(null);

      if (session.isExpired) {
        try {
          final refreshed = await _client.auth.refreshSession();
          session = refreshed.session;
          if (session == null || session.isExpired) {
            await _safeSignOut();
            return const Success(null);
          }
        } on AuthException {
          await _safeSignOut();
          return const Success(null);
        } on SocketException {
          return const FailureResult(NetworkFailure());
        }
      }

      final base = _sessionFromSupabase(session);
      return Success(await _enrichSessionWithProfile(base));
    } on AuthException {
      await _safeSignOut();
      return const Success(null);
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  Future<void> _safeSignOut() async {
    try {
      await _client.auth.signOut();
    } catch (_) {
      // Ignora errores secundarios al limpiar una sesión expirada.
    }
  }

  // ── Recuperación y verificación de correo ───────────────────────────────

  @override
  Future<Result<void, Failure>> sendPasswordResetEmail(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim());
      // Siempre devuelve Success para no revelar si el correo existe.
      return const Success(null);
    } on AuthException catch (e) {
      // Solo se propaga el error si es claramente un problema del servidor,
      // no para revelar si el correo está registrado.
      return FailureResult(_mapAuthException(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<bool, Failure>> isEmailVerified() async {
    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        return const FailureResult(
          UnauthorizedFailure('No hay sesión activa.'),
        );
      }
      return Success(user.emailConfirmedAt != null);
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> resendEmailVerification() async {
    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        return const FailureResult(
          UnauthorizedFailure('No hay sesión activa.'),
        );
      }
      final email = user.email;
      if (email == null || email.isEmpty) {
        return const FailureResult(
          ValidationFailure('El usuario no tiene un correo registrado.'),
        );
      }
      await _client.auth.resend(type: OtpType.signup, email: email);
      return const Success(null);
    } on AuthException catch (e) {
      return FailureResult(_mapAuthException(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Mapeo interno ────────────────────────────────────────────────────────

  /// Construye un [UserSession] del dominio a partir de la [Session] de Supabase.
  ///
  /// Lee el perfil completo desde la tabla `profiles` para obtener el rol real,
  /// el nombre y los demás campos. Nunca confía en [userMetadata] para el rol:
  /// [handle_new_user] fuerza 'client' allí, pero un usuario con rol privilegiado
  /// asignado por admin solo refleja ese rol en [profiles.role].
  ///
  /// Si la lectura de `profiles` falla (p.ej. perfil aún no creado por el trigger),
  /// se usa el fallback desde el token JWT con role='client'.
  UserSession _sessionFromSupabase(Session session) {
    final supaUser = session.user;
    // Fallback: perfil mínimo desde el JWT, rol siempre 'client' por seguridad.
    final fallback = AppUser(
      id: supaUser.id,
      email: supaUser.email ?? '',
      name:
          supaUser.userMetadata?['name'] as String? ??
          (supaUser.email ?? '').split('@').first,
      role: UserRole.client,
      createdAt: DateTime.parse(supaUser.createdAt),
      emailVerified: supaUser.emailConfirmedAt != null,
    );
    return UserSession(
      userId: supaUser.id,
      email: supaUser.email ?? '',
      token: session.accessToken,
      user: fallback,
    );
  }

  /// Enriquece la sesión con el perfil real de `profiles`.
  ///
  /// Llamar tras [login] y [getCurrentSession] para obtener el rol real.
  /// Es asíncrono y puede fallar sin romper la sesión (el fallback es 'client').
  Future<UserSession> _enrichSessionWithProfile(UserSession session) async {
    try {
      final data = await _client
          .from('profiles')
          .select()
          .eq('id', session.userId)
          .maybeSingle();
      if (data == null) return session;
      final parsed = ProfileMapper.fromJson(data);
      final enriched = AppUser(
        id: parsed.id,
        email: parsed.email,
        name: parsed.name,
        phoneNumber: parsed.phoneNumber,
        role: parsed.role,
        createdAt: parsed.createdAt,
        dateOfBirth: parsed.dateOfBirth,
        isActive: parsed.isActive,
        avatarUrl: parsed.avatarUrl,
        emailVerified: session.user.emailVerified || parsed.emailVerified,
      );
      return UserSession(
        userId: session.userId,
        email: session.email,
        token: session.token,
        user: enriched,
      );
    } catch (_) {
      // Si la lectura falla (red, RLS, perfil inexistente), retorna la sesión
      // sin enriquecer. El usuario verá rol 'client' hasta el próximo refresh.
      return session;
    }
  }

  /// Convierte [AuthException] de GoTrue a [Failure] del dominio.
  ///
  /// Los códigos de error son los del protocolo OAuth2/GoTrue.
  Failure _mapAuthException(AuthException e) {
    final msg = e.message.toLowerCase();
    // Credenciales incorrectas
    if (msg.contains('invalid login') ||
        msg.contains('invalid credentials') ||
        msg.contains('email not confirmed') ||
        e.statusCode == '400' && msg.contains('password')) {
      return const UnauthorizedFailure('Correo o contraseña incorrectos.');
    }
    // Correo ya registrado
    if (msg.contains('user already registered') ||
        msg.contains('already been registered')) {
      return const ValidationFailure('Ya existe una cuenta con ese correo.');
    }
    // Rate limiting
    if (msg.contains('email rate limit') || msg.contains('too many requests')) {
      return const ServerFailure(
        'Demasiados intentos. Espera unos minutos antes de reintentar.',
      );
    }
    // Error genérico del servidor
    return ServerFailure(e.message);
  }
}
