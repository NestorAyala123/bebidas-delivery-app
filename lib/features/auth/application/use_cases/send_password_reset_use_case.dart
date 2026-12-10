import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/validators/email_validator.dart';

/// Solicita al backend el envío de un correo de recuperación de contraseña.
///
/// No revela si el correo existe o no: siempre devuelve [Success] desde
/// la perspectiva del llamante si el backend aceptó la solicitud.
class SendPasswordResetUseCase {
  final AuthRepository repository;

  const SendPasswordResetUseCase(this.repository);

  Future<Result<void, Failure>> call(String email) {
    final trimmed = email.trim();
    if (!EmailValidator.isValid(trimmed)) {
      return Future.value(
        const FailureResult(ValidationFailure('Formato de correo inválido')),
      );
    }
    return repository.sendPasswordResetEmail(trimmed);
  }
}
