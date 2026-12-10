import '../../../core/errors/failures.dart';
import '../../../core/result/result.dart';
import '../../users/domain/entities/app_user.dart';
import '../../users/infrastructure/in_memory_user_repository.dart';
import '../domain/entities/register_outcome.dart';
import '../domain/entities/user_session.dart';
import '../domain/repositories/auth_repository.dart';

/// Adaptador en memoria para desarrollo local y pruebas unitarias.
/// Implementa el contrato completo de [AuthRepository].
/// No usa red ni credenciales reales.
class MockAuthRepository implements AuthRepository {
  final InMemoryUserRepository users;
  final Map<String, String> _passwords = {
    for (final account in MockAccounts.all) account.email: account.password,
  };
  UserSession? _session;

  /// Registros de llamadas para pruebas: permite verificar interacciones.
  final List<String> passwordResetRequests = [];
  bool _emailVerified = false;
  bool _requireEmailConfirmationOnRegister = false;

  MockAuthRepository({InMemoryUserRepository? users})
    : users =
          users ?? InMemoryUserRepository(MockAccounts.all.map((a) => a.user));

  /// Permite configurar el estado de verificación de correo en pruebas.
  void setEmailVerified({required bool verified}) {
    _emailVerified = verified;
  }

  /// Simula un backend que exige confirmar correo antes de emitir sesión.
  void setRequireEmailConfirmationOnRegister({required bool require}) {
    _requireEmailConfirmationOnRegister = require;
  }

  @override
  Future<Result<UserSession, Failure>> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final user = users.findByEmail(normalizedEmail);
    if (user == null || _passwords[normalizedEmail] != password) {
      return const FailureResult(
        UnauthorizedFailure('Correo o contraseña incorrectos'),
      );
    }
    _session = _sessionFor(user);
    return Success(_session!);
  }

  @override
  Future<Result<RegisterOutcome, Failure>> register({
    required String email,
    required String password,
    required String name,
    required UserRole role,
    DateTime? dateOfBirth,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (name.trim().isEmpty || normalizedEmail.isEmpty) {
      return const FailureResult(ValidationFailure('El nombre es obligatorio'));
    }
    if (users.findByEmail(normalizedEmail) != null) {
      return const FailureResult(
        ValidationFailure('Ya existe una cuenta con ese correo'),
      );
    }
    final user = AppUser(
      id: 'user-${users.length + 1}',
      email: normalizedEmail,
      name: name.trim(),
      role: role,
      dateOfBirth: dateOfBirth,
      emailVerified: !_requireEmailConfirmationOnRegister,
      createdAt: DateTime.now(),
    );
    users.add(user);
    _passwords[normalizedEmail] = password;
    if (_requireEmailConfirmationOnRegister) {
      _session = null;
      return Success(
        RegisterOutcome(
          email: normalizedEmail,
          session: null,
          requiresEmailConfirmation: true,
        ),
      );
    }
    _session = _sessionFor(user);
    return Success(
      RegisterOutcome(
        email: normalizedEmail,
        session: _session,
        requiresEmailConfirmation: false,
      ),
    );
  }

  @override
  Future<Result<void, Failure>> logout() async {
    _session = null;
    return const Success(null);
  }

  @override
  Future<Result<UserSession?, Failure>> getCurrentSession() async =>
      Success(_session);

  @override
  Future<Result<void, Failure>> sendPasswordResetEmail(String email) async {
    // Registra la solicitud para verificación en pruebas.
    // Nunca revela si el correo existe (anti-enumeración).
    passwordResetRequests.add(email.trim().toLowerCase());
    return const Success(null);
  }

  @override
  Future<Result<bool, Failure>> isEmailVerified() async =>
      Success(_emailVerified);

  @override
  Future<Result<void, Failure>> resendEmailVerification() async {
    if (_session == null) {
      return const FailureResult(UnauthorizedFailure('No hay sesión activa.'));
    }
    return const Success(null);
  }

  UserSession _sessionFor(AppUser user) => UserSession(
    userId: user.id,
    email: user.email,
    token: 'mock-token-${user.id}',
    user: user,
  );
}

class MockAccount {
  final String email;
  final String password;
  final AppUser user;

  const MockAccount({
    required this.email,
    required this.password,
    required this.user,
  });
}

class MockAccounts {
  MockAccounts._();

  static final List<MockAccount> all = [
    _account('cliente@demo.com', 'cliente123', 'Cliente Demo', UserRole.client),
    _account(
      'comercio@demo.com',
      'comercio123',
      'Comercio Demo',
      UserRole.store,
    ),
    _account(
      'repartidor@demo.com',
      'repartidor123',
      'Repartidor Demo',
      UserRole.driver,
    ),
    _account(
      'eventos@demo.com',
      'eventos123',
      'Eventos Demo',
      UserRole.eventProvider,
    ),
  ];

  static MockAccount _account(
    String email,
    String password,
    String name,
    UserRole role,
  ) => MockAccount(
    email: email,
    password: password,
    user: AppUser(
      id: 'seed-${role.name}',
      email: email,
      name: name,
      role: role,
      createdAt: DateTime.utc(2026, 1, 1),
    ),
  );
}
