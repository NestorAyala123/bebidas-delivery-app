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
import '../../application/dtos/auth_dtos.dart';
import '../state/auth_controller.dart';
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
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _controller = sl.get<AuthController>();
  UserRole _role = UserRole.client;
  bool _acceptedTerms = false;
  String? _termsError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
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

    final success = await _controller.register(
      RegisterRequest(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        role: _role,
      ),
    );
    if (!mounted || !success) return;

    final phone = _phone.text.replaceAll(RegExp(r'\s+'), '');
    final requester = _controller.identity;
    if (phone.isNotEmpty &&
        requester != null &&
        sl.isRegistered<UpdateProfileUseCase>()) {
      final profileResult = await sl.get<UpdateProfileUseCase>()(
        requester.id,
        UpdateProfileRequest(
          displayName: _name.text.trim(),
          phoneNumber: phone,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Empecemos por ti', style: AppTypography.title),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Crea tu cuenta y elige el tipo de perfil con el que '
                    'participarás.',
                    style: AppTypography.helper,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  BdCard(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Elige tu tipo de cuenta',
                            style: AppTypography.subtitle,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Esto adapta las pantallas y accesos disponibles en la app.',
                            style: AppTypography.helper,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final columns = constraints.maxWidth >= 380
                                  ? 2
                                  : 1;
                              final itemWidth = columns == 2
                                  ? (constraints.maxWidth - AppSpacing.sm) / 2
                                  : constraints.maxWidth;
                              return Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.sm,
                                children: UserRole.values
                                    .map(
                                      (role) => SizedBox(
                                        width: itemWidth,
                                        child: _RoleOption(
                                          role: role,
                                          selected: _role == role,
                                          onTap: () =>
                                              setState(() => _role = role),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              );
                            },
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
                              final email = value?.trim() ?? '';
                              if (email.isEmpty || !email.contains('@')) {
                                return 'Ingresa un correo válido';
                              }
                              return null;
                            },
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
                                      RegExp(r'^\+?[0-9]{7,15}$')
                                          .hasMatch(phone.replaceAll(' ', ''))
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
                            fieldKey: const Key('register-confirm-password'),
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                    value: _acceptedTerms,
                                    activeColor: AppColors.primary,
                                    onChanged: (value) => setState(() {
                                      _acceptedTerms = value ?? false;
                                      if (_acceptedTerms) _termsError = null;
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
                                          const SizedBox(height: AppSpacing.xs),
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                              onPressed: () => Navigator.pushReplacementNamed(
                                context,
                                LoginPage.route,
                              ),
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleOption extends StatelessWidget {
  final UserRole role;
  final bool selected;
  final VoidCallback onTap;

  const _RoleOption({
    required this.role,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: _roleLabel(role),
      child: BdCard(
        backgroundColor: selected ? AppColors.primarySoft : AppColors.surface,
        borderColor: selected ? AppColors.primary : AppColors.border,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              _roleIcon(role),
              size: AppSizes.iconSm,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                _roleLabel(role),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.label.copyWith(
                  color: selected ? AppColors.primary : AppColors.textPrimary,
                ),
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle,
                color: AppColors.primary,
                size: AppSizes.iconSm,
              ),
          ],
        ),
      ),
    );
  }
}

String _roleLabel(UserRole role) => switch (role) {
  UserRole.client => 'Cliente',
  UserRole.store => 'Comercio',
  UserRole.driver => 'Repartidor',
  UserRole.eventProvider => 'Proveedor de eventos',
};

IconData _roleIcon(UserRole role) => switch (role) {
  UserRole.client => Icons.person_outline,
  UserRole.store => Icons.storefront_outlined,
  UserRole.driver => Icons.delivery_dining_outlined,
  UserRole.eventProvider => Icons.celebration_outlined,
};
