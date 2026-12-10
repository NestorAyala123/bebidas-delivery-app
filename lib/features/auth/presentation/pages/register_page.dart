import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../users/application/dtos/profile_dtos.dart';
import '../../../users/application/use_cases/update_profile_use_case.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/validators/age_validator.dart';
import '../../application/dtos/auth_dtos.dart';
import '../../domain/validators/email_validator.dart';
import '../state/auth_controller.dart';
import '../widgets/birth_date_field.dart';
import 'login_page.dart';
import 'profile_page.dart';

class RegisterPage extends StatefulWidget {
  static const route = '/register';

  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _birthDate = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _controller = sl.get<AuthController>();
  bool _acceptedTerms = false;
  String? _termsError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _birthDate.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final validForm = _formKey.currentState!.validate();
    if (!_acceptedTerms) {
      setState(() {
        _termsError = 'Debes aceptar los términos y la política de privacidad.';
      });
    } else if (_termsError != null) {
      setState(() => _termsError = null);
    }
    if (!validForm || !_acceptedTerms) return;

    final birthDate = AgeValidator.parseDateInput(_birthDate.text);
    if (birthDate == null ||
        AgeValidator.validateAdultBirthDate(birthDate) != null) {
      return;
    }

    final success = await _controller.register(
      RegisterRequest(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        role: UserRole.client,
        dateOfBirth: birthDate,
      ),
    );
    if (!mounted || !success) return;

    // Si el backend requiere confirmación de correo (session == null),
    // no autenticamos ni navegamos a áreas privadas.
    if (_controller.pendingEmailConfirmation || _controller.session == null) {
      return;
    }

    final phone = _phone.text.replaceAll(RegExp(r'\s+'), '');
    final requester = _controller.identity;
    if (requester != null && sl.isRegistered<UpdateProfileUseCase>()) {
      final profileResult = await sl.get<UpdateProfileUseCase>()(
        requester.id,
        UpdateProfileRequest(
          displayName: _name.text.trim(),
          phoneNumber: phone.isEmpty ? null : phone,
          dateOfBirth: birthDate,
        ),
        requester: requester,
      );
      final updated = profileResult.dataOrNull;
      if (updated != null) {
        _controller.refreshProfile(updated);
      }
    }

    if (!mounted) return;
    Navigator.pushReplacementNamed(context, ProfilePage.route);
  }

  void _goToLogin() {
    _controller.clearPendingEmailConfirmation();
    Navigator.pushReplacementNamed(context, LoginPage.route);
  }

  void _showLegalNotice() {
    BdConfirmationDialog.show(
      context,
      title: 'Términos y privacidad',
      message:
          'El uso de Bebidas Delivery está sujeto a verificación de identidad '
          'y edad mínima legal vigente en Ecuador para la compra de bebidas '
          'alcohólicas. Tus datos se usan únicamente para gestionar pedidos, '
          'entregas y contacto autorizado.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'AUTH-02 · BEBIDAS DELIVERY',
        title: 'Registro',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) {
                  if (_controller.pendingEmailConfirmation) {
                    final pendingEmail =
                        _controller.pendingConfirmationEmail ??
                        _email.text.trim();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BdFeedbackBanner(
                          key: const Key('register-email-confirmation-pending'),
                          title: 'Confirma tu correo electrónico',
                          message:
                              'Creamos tu cuenta para $pendingEmail. '
                              'Antes de iniciar sesión debes abrir el enlace '
                              'de verificación enviado a tu bandeja. Cuando '
                              'ingreses por primera vez, verifica que tu fecha '
                              'de nacimiento (+18) quede guardada en tu perfil.',
                          tone: BdFeedbackTone.info,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        BdPrimaryButton(
                          key: const Key('register-pending-go-login'),
                          label: 'Ir a iniciar sesión',
                          icon: Icons.login,
                          onPressed: _goToLogin,
                        ),
                      ],
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Empecemos por ti', style: AppTypography.title),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Crea tu cuenta de cliente (+18) para explorar '
                        'comercios y realizar pedidos.',
                        style: AppTypography.helper,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      BdCard(
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              BdFeedbackBanner(
                                key: const Key('register-client-role-notice'),
                                title: 'Cuenta de cliente',
                                message:
                                    'Todas las cuentas nuevas inician como '
                                    'Cliente (+18). Los perfiles de comercio, '
                                    'reparto o eventos se asignan tras '
                                    'verificación administrativa.',
                                tone: BdFeedbackTone.info,
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              BdTextField(
                                fieldKey: const Key('register-name'),
                                controller: _name,
                                label: 'Nombre completo',
                                hintText: 'Lucía Fernández',
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                prefixIcon: Icons.badge_outlined,
                                validator: (value) =>
                                    (value?.trim().isEmpty ?? true)
                                    ? 'Ingresa tu nombre'
                                    : null,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key('register-email'),
                                controller: _email,
                                label: 'Correo electrónico',
                                hintText: 'lucia.fernandez@ejemplo.com',
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                prefixIcon: Icons.email_outlined,
                                validator: (value) {
                                  if (!EmailValidator.isValid(value ?? '')) {
                                    return 'Ingresa un correo válido';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BirthDateField(
                                fieldKey: const Key('register-birth-date'),
                                controller: _birthDate,
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key('register-phone'),
                                controller: _phone,
                                label: 'Teléfono (opcional)',
                                hintText: '+593 99 111 2233',
                                helperText: 'Entre 7 y 15 dígitos.',
                                keyboardType: TextInputType.phone,
                                textInputAction: TextInputAction.next,
                                prefixIcon: Icons.phone_outlined,
                                validator: (value) {
                                  final phone = value?.trim() ?? '';
                                  if (phone.isEmpty) return null;
                                  return RegExp(r'^\+?[0-9\s]{7,18}$')
                                              .hasMatch(phone) &&
                                          RegExp(
                                            r'^\+?[0-9]{7,15}$',
                                          ).hasMatch(phone.replaceAll(' ', ''))
                                      ? null
                                      : 'Usa entre 7 y 15 dígitos';
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdPasswordField(
                                fieldKey: const Key('register-password'),
                                controller: _password,
                                label: 'Contraseña',
                                helperText: 'Usa al menos 6 caracteres.',
                                textInputAction: TextInputAction.next,
                                validator: (value) => (value ?? '').length < 6
                                    ? 'La contraseña debe tener al menos 6 caracteres'
                                    : null,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdPasswordField(
                                fieldKey: const Key(
                                  'register-confirm-password',
                                ),
                                controller: _confirmPassword,
                                label: 'Confirmar contraseña',
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _submit(),
                                validator: (value) {
                                  if ((value ?? '').isEmpty) {
                                    return 'Confirma tu contraseña';
                                  }
                                  if (value != _password.text) {
                                    return 'Las contraseñas no coinciden';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              InkWell(
                                key: const Key('register-terms'),
                                borderRadius: AppRadius.fieldBorder,
                                onTap: () => setState(() {
                                  _acceptedTerms = !_acceptedTerms;
                                  if (_acceptedTerms) _termsError = null;
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.xs,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Checkbox(
                                        value: _acceptedTerms,
                                        activeColor: AppColors.primary,
                                        onChanged: (value) => setState(() {
                                          _acceptedTerms = value ?? false;
                                          if (_acceptedTerms) {
                                            _termsError = null;
                                          }
                                        }),
                                      ),
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: AppSpacing.sm,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Acepto los términos y la política '
                                                'de privacidad.',
                                                style: AppTypography.body,
                                              ),
                                              const SizedBox(
                                                height: AppSpacing.xs,
                                              ),
                                              Text(
                                                'Verificación legal y edad mínima '
                                                'sujetas a la normativa vigente.',
                                                style: AppTypography.helper,
                                              ),
                                              Align(
                                                alignment: Alignment.centerLeft,
                                                child: TextButton(
                                                  style: TextButton.styleFrom(
                                                    padding: EdgeInsets.zero,
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: _showLegalNotice,
                                                  child: const Text(
                                                    'Ver resumen legal',
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_termsError != null) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  _termsError!,
                                  style: AppTypography.helper.copyWith(
                                    color: AppColors.error,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.lg),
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
                                          message: message,
                                          tone: BdFeedbackTone.error,
                                        ),
                                        const SizedBox(height: AppSpacing.md),
                                      ],
                                      BdPrimaryButton(
                                        label: _controller.isLoading
                                            ? 'Creando cuenta...'
                                            : 'Crear mi cuenta',
                                        icon: Icons.person_add_alt_1,
                                        isLoading: _controller.isLoading,
                                        onPressed: _submit,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Center(
                                child: TextButton(
                                  onPressed: _goToLogin,
                                  child: const Text(
                                    'Ya tengo cuenta · Iniciar sesión',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
