import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/repositories/auth_repository.dart';

/// Consulta si el correo del usuario autenticado está confirmado.
class CheckEmailVerifiedUseCase {
  final AuthRepository repository;

  const CheckEmailVerifiedUseCase(this.repository);

  Future<Result<bool, Failure>> call() => repository.isEmailVerified();
}
