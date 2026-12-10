import '../../../users/domain/entities/app_user.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../entities/register_outcome.dart';
import '../entities/user_session.dart';

abstract class AuthRepository {
  /// Autentica al usuario con correo y contraseña.
  Future<Result<UserSession, Failure>> login({
    required String email,
    required String password,
  });

  /// Registra un nuevo usuario. El rol inicial es [UserRole.client];
  /// el parámetro [role] se conserva en la firma para compatibilidad interna,
  /// pero la implementación Supabase lo ignora: [handle_new_user]
  /// fuerza 'client' en el backend.
  ///
  /// Cuando el backend requiere confirmación de correo (`session == null`),
  /// devuelve [RegisterOutcome] con `requiresEmailConfirmation = true` y
  /// `session = null`.
  Future<Result<RegisterOutcome, Failure>> register({
    required String email,
    required String password,
    required String name,
    required UserRole role,
    DateTime? dateOfBirth,
  });

  /// Cierra la sesión activa.
  Future<Result<void, Failure>> logout();

  /// Devuelve la sesión persistida, o null si no hay sesión activa.
  Future<Result<UserSession?, Failure>> getCurrentSession();

  /// Envía un correo de recuperación de contraseña.
  /// Devuelve [Success] si el correo fue aceptado por el backend.
  /// No revela si el correo existe o no (seguridad anti-enumeración).
  Future<Result<void, Failure>> sendPasswordResetEmail(String email);

  /// Verifica si el correo del usuario autenticado actual está confirmado.
  /// Devuelve [Success(true)] si está verificado, [Success(false)] si no.
  Future<Result<bool, Failure>> isEmailVerified();

  /// Reenvía el correo de verificación al usuario autenticado.
  Future<Result<void, Failure>> resendEmailVerification();
}
