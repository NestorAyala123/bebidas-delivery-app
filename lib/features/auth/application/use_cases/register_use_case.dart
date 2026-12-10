import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../users/domain/validators/age_validator.dart';
import '../../domain/entities/register_outcome.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/validators/email_validator.dart';
import '../dtos/auth_dtos.dart';

class RegisterUseCase {
  final AuthRepository repository;

  const RegisterUseCase(this.repository);

  Future<Result<RegisterOutcome, Failure>> call(RegisterRequest request) {
    if (request.name.trim().isEmpty) {
      return Future.value(
        const FailureResult(ValidationFailure('El nombre es obligatorio')),
      );
    }

    if (!EmailValidator.isValid(request.email)) {
      return Future.value(
        const FailureResult(ValidationFailure('Formato de correo inválido')),
      );
    }

    if (request.password.trim().length < 6) {
      return Future.value(
        const FailureResult(
          ValidationFailure('La contraseña debe tener al menos 6 caracteres'),
        ),
      );
    }

    final ageError = AgeValidator.validateAdultBirthDate(request.dateOfBirth);
    if (ageError != null) {
      return Future.value(FailureResult(ValidationFailure(ageError)));
    }

    return repository.register(
      email: request.email.trim(),
      password: request.password,
      name: request.name.trim(),
      role: request.role,
      dateOfBirth: request.dateOfBirth,
    );
  }
}
