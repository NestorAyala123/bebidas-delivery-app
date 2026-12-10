import 'package:flutter/foundation.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../application/dtos/auth_dtos.dart';
import '../../application/use_cases/check_email_verified_use_case.dart';
import '../../application/use_cases/get_current_user_use_case.dart';
import '../../application/use_cases/login_use_case.dart';
import '../../application/use_cases/logout_use_case.dart';
import '../../application/use_cases/register_use_case.dart';
import '../../application/use_cases/resend_email_verification_use_case.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../domain/entities/register_outcome.dart';
import '../../domain/entities/user_session.dart';

class AuthController extends ChangeNotifier {
  final LoginUseCase loginUseCase;
  final RegisterUseCase registerUseCase;
  final LogoutUseCase logoutUseCase;
  final GetCurrentUserUseCase getCurrentUserUseCase;
  final CheckEmailVerifiedUseCase? checkEmailVerifiedUseCase;
  final ResendEmailVerificationUseCase? resendEmailVerificationUseCase;

  AuthController({
    required this.loginUseCase,
    required this.registerUseCase,
    required this.logoutUseCase,
    required this.getCurrentUserUseCase,
    this.checkEmailVerifiedUseCase,
    this.resendEmailVerificationUseCase,
  });

  UserSession? session;
  bool isLoading = false;
  bool isRestoringSession = false;
  bool pendingEmailConfirmation = false;
  String? pendingConfirmationEmail;
  bool _hasRestoredSession = false;
  Future<void>? _restoreInFlight;
  String? errorMessage;

  bool get isAuthenticated => session != null;

  Future<bool> login(LoginRequest request) async {
    isLoading = true;
    errorMessage = null;
    pendingEmailConfirmation = false;
    pendingConfirmationEmail = null;
    notifyListeners();
    final result = await loginUseCase(
      email: request.email,
      password: request.password,
    );
    return _finish(result);
  }

  Future<bool> register(RegisterRequest request) async {
    isLoading = true;
    errorMessage = null;
    pendingEmailConfirmation = false;
    pendingConfirmationEmail = null;
    notifyListeners();
    final result = await registerUseCase(request);
    return _finishRegister(result);
  }

  /// Restaura la sesión persistida una sola vez al arrancar la app.
  ///
  /// Evita llamadas concurrentes o duplicadas salvo que [force] sea `true`.
  Future<void> restoreSession({bool force = false}) {
    final inFlight = _restoreInFlight;
    if (inFlight != null) return inFlight;
    if (_hasRestoredSession && !force) return Future.value();

    final future = _performRestoreSession();
    _restoreInFlight = future;
    return future.whenComplete(() {
      if (identical(_restoreInFlight, future)) {
        _restoreInFlight = null;
      }
    });
  }

  Future<void> _performRestoreSession() async {
    isRestoringSession = true;
    notifyListeners();
    try {
      final result = await getCurrentUserUseCase();
      switch (result) {
        case Success(data: final currentSession):
          session = currentSession;
        case FailureResult():
          session = null;
      }
      _hasRestoredSession = true;
    } catch (_) {
      session = null;
      _hasRestoredSession = true;
    } finally {
      isRestoringSession = false;
      notifyListeners();
    }
  }

  /// The identity of the signed-in user, as consumed by other modules.
  IdentityContract? get identity {
    final current = session;
    return current == null ? null : IdentityContract.fromUser(current.user);
  }

  /// Keeps the in-memory session aligned after the profile is edited.
  void refreshProfile(IdentityContract updated) {
    final current = session;
    if (current == null || current.userId != updated.id) return;
    session = UserSession(
      userId: current.userId,
      email: current.email,
      token: current.token,
      user: AppUser(
        id: updated.id,
        email: updated.email,
        name: updated.displayName,
        phoneNumber: updated.phoneNumber,
        role: updated.role,
        createdAt: updated.createdAt,
        dateOfBirth: updated.dateOfBirth,
        isActive: updated.isActive,
        avatarUrl: updated.avatarUrl,
        emailVerified: updated.emailVerified,
      ),
    );
    notifyListeners();
  }

  /// Consulta si el correo de la sesión actual ya fue verificado.
  Future<Result<bool, Failure>> checkEmailVerified() async {
    final useCase = checkEmailVerifiedUseCase;
    if (useCase == null) {
      return Success(session?.user.emailVerified ?? false);
    }
    final result = await useCase();
    if (result case Success(data: final verified)) {
      final current = session;
      if (current != null && verified && !current.user.emailVerified) {
        final u = current.user;
        session = UserSession(
          userId: current.userId,
          email: current.email,
          token: current.token,
          user: AppUser(
            id: u.id,
            email: u.email,
            name: u.name,
            phoneNumber: u.phoneNumber,
            role: u.role,
            createdAt: u.createdAt,
            dateOfBirth: u.dateOfBirth,
            isActive: u.isActive,
            avatarUrl: u.avatarUrl,
            emailVerified: true,
          ),
        );
        notifyListeners();
      }
    }
    return result;
  }

  /// Reenvía el correo de verificación para la sesión activa.
  Future<Result<void, Failure>> resendEmailVerification() {
    final useCase = resendEmailVerificationUseCase;
    if (useCase == null) {
      return Future.value(
        const FailureResult(
          ServerFailure('Reenvío de verificación no configurado.'),
        ),
      );
    }
    return useCase();
  }

  void clearPendingEmailConfirmation() {
    if (!pendingEmailConfirmation && pendingConfirmationEmail == null) return;
    pendingEmailConfirmation = false;
    pendingConfirmationEmail = null;
    notifyListeners();
  }

  Future<void> logout() async {
    await logoutUseCase();
    session = null;
    isLoading = false;
    isRestoringSession = false;
    pendingEmailConfirmation = false;
    pendingConfirmationEmail = null;
    _hasRestoredSession = true;
    errorMessage = null;
    notifyListeners();
  }

  bool _finishRegister(Result<RegisterOutcome, Failure> result) {
    isLoading = false;
    _hasRestoredSession = true;
    if (result case Success(data: final outcome)) {
      if (outcome.requiresEmailConfirmation || outcome.session == null) {
        session = null;
        pendingEmailConfirmation = true;
        pendingConfirmationEmail = outcome.email;
      } else {
        session = outcome.session;
        pendingEmailConfirmation = false;
        pendingConfirmationEmail = null;
      }
      notifyListeners();
      return true;
    }
    errorMessage = result.failureOrNull?.message;
    notifyListeners();
    return false;
  }

  bool _finish(Result<UserSession, Failure> result) {
    isLoading = false;
    _hasRestoredSession = true;
    if (result case Success(data: final currentSession)) {
      session = currentSession;
      notifyListeners();
      return true;
    }
    errorMessage = result.failureOrNull?.message;
    notifyListeners();
    return false;
  }
}
