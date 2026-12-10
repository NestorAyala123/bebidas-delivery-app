import 'user_session.dart';

/// Resultado de un registro de cuenta en [AuthRepository].
///
/// Cuando el backend exige confirmación previa del correo (`session == null`),
/// [requiresEmailConfirmation] es `true` y [session] es `null`: el usuario
/// NO está autenticado todavía.
class RegisterOutcome {
  final String email;
  final UserSession? session;
  final bool requiresEmailConfirmation;

  const RegisterOutcome({
    required this.email,
    this.session,
    this.requiresEmailConfirmation = false,
  });

  bool get isAuthenticated => session != null && !requiresEmailConfirmation;
}
