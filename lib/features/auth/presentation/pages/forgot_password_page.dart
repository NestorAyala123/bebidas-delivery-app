import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_text_field.dart';
import 'login_page.dart';

/// Pantalla `AUTH-03`: recuperación de contraseña con confirmación integrada.
class ForgotPasswordPage extends StatefulWidget {
  static const route = '/forgot-password';

  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  static const int _maxResendAttempts = 3;

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _sent = false;
  int _attempts = 0;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _sent = true;
      _attempts = 1;
    });
  }

  void _resend() {
    if (_attempts >= _maxResendAttempts) return;
    setState(() => _attempts++);
  }

  void _backToLogin() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }
    Navigator.pushReplacementNamed(context, LoginPage.route);
  }

  @override
  Widget build(BuildContext context) {
    final limitReached = _attempts >= _maxResendAttempts;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'AUTH-03 · BEBIDAS DELIVERY',
        title: 'Recuperar contraseña',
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
                  Text('Vuelve a tu cuenta', style: AppTypography.title),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Ingresa tu correo electrónico. Si existe una cuenta '
                    'asociada, recibirás instrucciones para elegir una nueva '
                    'contraseña.',
                    style: AppTypography.helper,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  BdCard(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BdTextField(
                            fieldKey: const Key('forgot-email'),
                            controller: _emailController,
                            label: 'Correo de tu cuenta',
                            hintText: 'cliente@demo.com',
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.done,
                            prefixIcon: Icons.email_outlined,
                            onFieldSubmitted: (_) => _submit(),
                            validator: (value) {
                              final email = value?.trim() ?? '';
                              if (email.isEmpty || !email.contains('@')) {
                                return 'Ingresa un correo válido';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          BdPrimaryButton(
                            label: 'Solicitar recuperación',
                            icon: Icons.mark_email_read_outlined,
                            onPressed: _submit,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          BdSecondaryButton(
                            label: 'Volver al inicio de sesión',
                            onPressed: _backToLogin,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_sent) ...[
                    const SizedBox(height: AppSpacing.lg),
                    BdFeedbackBanner(
                      key: const Key('recovery-sent-banner'),
                      title: 'Revisa tu correo',
                      message:
                          'Si el correo está registrado, enviamos instrucciones. '
                          'Revisa también la carpeta de spam.',
                      tone: BdFeedbackTone.success,
                      action: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            limitReached
                                ? 'Alcanzaste el límite de seguridad de envíos. '
                                      'Espera unos minutos antes de reintentar.'
                                : 'Reenvío sujeto al límite de seguridad '
                                      '($_attempts/$_maxResendAttempts).',
                            style: AppTypography.helper,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          BdSecondaryButton(
                            label: 'Solicitar de nuevo',
                            fullWidth: false,
                            onPressed: limitReached ? null : _resend,
                          ),
                        ],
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
