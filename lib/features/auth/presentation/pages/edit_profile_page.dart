import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_avatar.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../users/application/dtos/profile_dtos.dart';
import '../../../users/application/use_cases/update_profile_use_case.dart';
import '../../../users/domain/validators/age_validator.dart';
import '../state/auth_controller.dart';
import '../widgets/birth_date_field.dart';

class EditProfilePage extends StatefulWidget {
  static const route = '/profile/edit';

  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _auth = sl.get<AuthController>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _birthDate;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final user = _auth.session?.user;
    _name = TextEditingController(text: user?.name ?? '');
    _phone = TextEditingController(text: user?.phoneNumber ?? '');
    _birthDate = TextEditingController(
      text: user?.dateOfBirth != null
          ? AgeValidator.formatIsoDate(user!.dateOfBirth!)
          : '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _birthDate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final requester = _auth.identity;
    if (requester == null || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
    });
    final normalizedPhone = _phone.text.replaceAll(RegExp(r'\s+'), '');
    final existingBirthDate = _auth.session?.user.dateOfBirth;
    final parsedBirthDate = existingBirthDate == null
        ? AgeValidator.parseDateInput(_birthDate.text)
        : null;
    final result = await sl.get<UpdateProfileUseCase>()(
      requester.id,
      UpdateProfileRequest(
        displayName: _name.text,
        phoneNumber: normalizedPhone,
        dateOfBirth: parsedBirthDate,
      ),
      requester: requester,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      onSuccess: (identity) {
        _auth.refreshProfile(identity);
        Navigator.pop(context, true);
      },
      onFailure: (failure) {
        setState(() => _errorMessage = failure.message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.session?.user;
    final hasBirthDate = user?.dateOfBirth != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'AUTH-04 · BEBIDAS DELIVERY',
        title: 'Editar perfil',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      BdAvatar(
                        name: user?.name ?? 'Mi cuenta',
                        size: AppSizes.avatarMd,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Mantén tus datos al día',
                              style: AppTypography.title,
                            ),
                            Text(
                              'Actualiza la información que se muestra en tu perfil.',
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BdTextField(
                            fieldKey: const Key('edit-profile-name'),
                            controller: _name,
                            label: 'Nombre',
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            maxLength: UpdateProfileUseCase.maxNameLength,
                            prefixIcon: Icons.badge_outlined,
                            validator: (value) {
                              final length = value?.trim().length ?? 0;
                              if (length < UpdateProfileUseCase.minNameLength) {
                                return 'El nombre debe tener al menos 2 caracteres';
                              }
                              if (length > UpdateProfileUseCase.maxNameLength) {
                                return 'El nombre es demasiado largo';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          BdTextField(
                            fieldKey: const Key('edit-profile-phone'),
                            controller: _phone,
                            label: 'Teléfono (opcional)',
                            hintText: '+593 99 111 2233',
                            helperText: 'Entre 7 y 15 dígitos.',
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.done,
                            maxLength: 18,
                            prefixIcon: Icons.phone_outlined,
                            onFieldSubmitted: (_) => _save(),
                            validator: (value) {
                              final phone =
                                  value?.replaceAll(RegExp(r'\s+'), '') ?? '';
                              if (phone.isEmpty) return null;
                              return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(phone)
                                  ? null
                                  : 'Usa de 7 a 15 dígitos';
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          BirthDateField(
                            fieldKey: const Key('edit-profile-birth-date'),
                            controller: _birthDate,
                            readOnly: hasBirthDate,
                            isRequired: false,
                            textInputAction: TextInputAction.done,
                            helperText: hasBirthDate
                                ? 'Fecha registrada. Por seguridad (+18) no puede modificarse.'
                                : 'Opcional al editar, requerida (+18) para realizar pedidos.',
                          ),
                          if (_errorMessage != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            BdFeedbackBanner(
                              message: _errorMessage!,
                              tone: BdFeedbackTone.error,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          BdPrimaryButton(
                            label: _saving ? 'Guardando...' : 'Guardar cambios',
                            icon: Icons.save_outlined,
                            isLoading: _saving,
                            onPressed: _save,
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
