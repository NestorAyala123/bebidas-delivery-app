import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/repositories/auth_repository.dart';

/// Reenvía el correo de verificación al usuario autenticado actual.
class ResendEmailVerificationUseCase {
  final AuthRepository repository;

  const ResendEmailVerificationUseCase(this.repository);

  Future<Result<void, Failure>> call() => repository.resendEmailVerification();
}
