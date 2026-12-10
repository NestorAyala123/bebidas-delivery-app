import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../application/dtos/auth_dtos.dart';
import '../../infrastructure/mock_auth_repository.dart';
import '../state/auth_controller.dart';
import 'forgot_password_page.dart';
import 'home_page.dart';
import 'profile_page.dart';
import 'register_page.dart';

class LoginPage extends StatefulWidget {
  static const route = '/login';

  /// Permite forzar la visibilidad del bloque demo en pruebas; por defecto se
  /// oculta automáticamente en builds release (`!kReleaseMode`).
  final bool? showDemoAccess;

  const LoginPage({super.key, this.showDemoAccess});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _controller = sl.get<AuthController>();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final success = await _controller.login(
      LoginRequest(email: _email.text, password: _password.text),
    );
    if (!mounted || !success) return;
    Navigator.pushReplacementNamed(context, ProfilePage.route);
  }

  Future<void> _loginWithDemo(MockAccount account) async {
    _email.text = account.email;
    _password.text = account.password;
    final success = await _controller.login(
      LoginRequest(email: account.email, password: account.password),
    );
    if (!mounted || !success) return;
    final session = _controller.session;
    if (session != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => HomePage(session: session)),
      );
      return;
    }
    Navigator.pushReplacementNamed(context, ProfilePage.route);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'AUTH-01 · BEBIDAS DELIVERY',
        title: 'Iniciar sesión',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: AppRadius.cardBorder,
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.local_drink_outlined,
                          color: AppColors.onPrimary,
                          size: AppSizes.iconMd,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bebidas Delivery',
                              style: AppTypography.title,
                            ),
                            Text(
                              'Tu próxima bebida, más cerca.',
                              style: AppTypography.helper,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  BdCard(
                    child: Form(
                      key: _formKey,
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            BdTextField(
                              fieldKey: const Key('login-email'),
                              controller: _email,
                              label: 'Correo',
                              hintText: 'cliente@demo.com',
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              prefixIcon: Icons.email_outlined,
                              validator: (value) {
                                final email = value?.trim() ?? '';
                                if (email.isEmpty || !email.contains('@')) {
                                  return 'Ingresa un correo válido';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            BdPasswordField(
                              fieldKey: const Key('login-password'),
                              controller: _password,
                              label: 'Contraseña',
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              validator: (value) {
                                if ((value ?? '').length < 6) {
                                  return 'La contraseña debe tener al menos 6 caracteres';
                                }
                                return null;
                              },
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: const Key('login-forgot-password'),
                                onPressed: () => Navigator.pushNamed(
                                  context,
                                  ForgotPasswordPage.route,
                                ),
                                child: const Text('¿Olvidaste tu contraseña?'),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            ListenableBuilder(
                              listenable: _controller,
                              builder: (context, _) {
                                final message = _controller.errorMessage;
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (message != null) ...[
                                      BdFeedbackBanner(
                                        key: const Key('auth-error'),
                                        message: message,
                                        tone: BdFeedbackTone.error,
                                      ),
                                      const SizedBox(height: AppSpacing.md),
                                    ],
                                    BdPrimaryButton(
                                      label: _controller.isLoading
                                          ? 'Ingresando...'
                                          : 'Continuar',
                                      icon: Icons.login,
                                      isLoading: _controller.isLoading,
                                      onPressed: _submit,
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            BdSecondaryButton(
                              label: 'Crear una cuenta',
                              onPressed: () => Navigator.pushNamed(
                                context,
                                RegisterPage.route,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (widget.showDemoAccess ??
                      (!kReleaseMode && !SupabaseConfig.isConfigured)) ...[
                    const SizedBox(height: AppSpacing.lg),
                    BdCard(
                      backgroundColor: AppColors.surface,
                      child: ListenableBuilder(
                        listenable: _controller,
                        builder: (context, _) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'ACCESO DEMOSTRATIVO POR ROL',
                                style: AppTypography.label.copyWith(
                                  color: AppColors.textSecondary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              ...MockAccounts.all.map(
                                (account) => Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: BdSecondaryButton(
                                    key: Key(
                                      'demo-login-${account.user.role.name}',
                                    ),
                                    label: _demoLabel(account.user.role),
                                    icon: _demoIcon(account.user.role),
                                    onPressed: _controller.isLoading
                                        ? null
                                        : () => _loginWithDemo(account),
                                  ),
                                ),
                              ),
                              Text(
                                'Accesos de prueba con roles separados. Para '
                                'cambiar de rol debes cerrar sesión.',
                                style: AppTypography.helper,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _demoLabel(UserRole role) => switch (role) {
  UserRole.client => 'Cliente · Acceso demo',
  UserRole.store => 'Comercio · Acceso demo',
  UserRole.driver => 'Repartidor · Acceso demo',
  UserRole.eventProvider => 'Eventos · Acceso demo',
};

IconData _demoIcon(UserRole role) => switch (role) {
  UserRole.client => Icons.person_outline,
  UserRole.store => Icons.storefront_outlined,
  UserRole.driver => Icons.delivery_dining_outlined,
  UserRole.eventProvider => Icons.celebration_outlined,
};
