import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_avatar.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../chat/presentation/routes/chat_routes.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../delivery/presentation/pages/delivery_driver_ratings_page.dart';
import '../../../delivery/presentation/routes/delivery_routes.dart';
import '../../../location/domain/entities/delivery_destination.dart';
import '../../../location/presentation/routes/location_routes.dart';
import '../../../notifications/presentation/routes/notifications_routes.dart';
import '../../../cart/application/use_cases/clear_cart_use_case.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/validators/age_validator.dart';
import '../state/auth_controller.dart';
import '../widgets/role_bottom_bar.dart';
import 'edit_profile_page.dart';
import 'home_page.dart';
import 'login_page.dart';

class ProfilePage extends StatefulWidget {
  static const route = '/profile';

  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  DeliveryDestination? _savedDestination;
  bool _checkingEmail = false;
  bool _resendingEmail = false;

  @override
  Widget build(BuildContext context) {
    final controller = sl.get<AuthController>();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final session = controller.session;
        if (session == null) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: const BdTopBar(
              eyebrow: 'AUTH-04 · BEBIDAS DELIVERY',
              title: 'Perfil',
            ),
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: AppSpacing.screenPadding,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BdEmptyState(
                          icon: Icons.person_outline,
                          title: 'Sin sesión activa',
                          message: 'Inicia sesión para consultar o editar tu perfil.',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdPrimaryButton(
                          label: 'Iniciar sesión',
                          icon: Icons.login,
                          onPressed: () => Navigator.pushReplacementNamed(
                            context,
                            LoginPage.route,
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

        final user = session.user;
        final name = user.name.trim();

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: BdTopBar(
            eyebrow: 'AUTH-04 · BEBIDAS DELIVERY',
            title: 'Perfil',
            onNotificationsTap: () => NotificationsRoutes.open(context),
            extraActions: [
              const ChatInboxButton(),
              IconButton(
                onPressed: () => _logout(context, controller),
                icon: const Icon(Icons.logout, size: AppSizes.iconMd),
                tooltip: 'Cerrar sesión',
              ),
            ],
          ),
          bottomNavigationBar: RoleBottomBar(
            session: session,
            currentTab: RoleNavTab.profile,
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: AppSpacing.screenPadding,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      BdCard(
                        child: Row(
                          children: [
                            BdAvatar(
                              name: name.isEmpty ? user.email : name,
                              size: AppSizes.avatarLg,
                            ),
                            const SizedBox(width: AppSpacing.lg),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name.isEmpty ? 'Mi cuenta' : name,
                                    style: AppTypography.title,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  BdStatusBadge(
                                    label: _roleLabel(user.role),
                                    tone: BdStatusTone.accepted,
                                    icon: _roleIcon(user.role),
                                    compact: true,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      BdCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Datos personales',
                              style: AppTypography.subtitle,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            _ProfileInfoRow(
                              icon: Icons.email_outlined,
                              label: 'Correo electrónico',
                              value: user.email,
                            ),
                            const Divider(height: AppSpacing.xl),
                            _ProfileInfoRow(
                              icon: user.emailVerified
                                  ? Icons.verified_outlined
                                  : Icons.mark_email_unread_outlined,
                              label: 'Verificación de correo',
                              value: user.emailVerified
                                  ? 'Correo verificado'
                                  : 'Pendiente de confirmación',
                            ),
                            const Divider(height: AppSpacing.xl),
                            _ProfileInfoRow(
                              icon: Icons.phone_outlined,
                              label: 'Teléfono',
                              value: user.phoneNumber ?? 'No agregado todavía',
                            ),
                            const Divider(height: AppSpacing.xl),
                            _ProfileInfoRow(
                              icon: Icons.cake_outlined,
                              label: 'Fecha de nacimiento',
                              value: user.dateOfBirth != null
                                  ? AgeValidator.formatIsoDate(
                                      user.dateOfBirth!,
                                    )
                                  : 'Pendiente (+18 requerido para pedir)',
                            ),
                          ],
                        ),
                      ),
                      if (!user.emailVerified) ...[
                        const SizedBox(height: AppSpacing.md),
                        BdFeedbackBanner(
                          key: const Key('profile-email-unverified-banner'),
                          title: 'Confirma tu correo electrónico',
                          message:
                              'Verifica tu bandeja de entrada para confirmar tu '
                              'correo.',
                          tone: BdFeedbackTone.info,
                          action: Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              BdSecondaryButton(
                                key: const Key('profile-check-email-btn'),
                                label: _checkingEmail
                                    ? 'Verificando...'
                                    : 'Ya confirmé',
                                fullWidth: false,
                                onPressed: _checkingEmail
                                    ? null
                                    : () => _checkEmail(context, controller),
                              ),
                              BdSecondaryButton(
                                key: const Key('profile-resend-email-btn'),
                                label: _resendingEmail
                                    ? 'Enviando...'
                                    : 'Reenviar correo',
                                fullWidth: false,
                                onPressed: _resendingEmail
                                    ? null
                                    : () => _resendEmail(context, controller),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (user.isClient && user.dateOfBirth == null) ...[
                        const SizedBox(height: AppSpacing.md),
                        BdFeedbackBanner(
                          key: const Key('profile-birth-date-missing-banner'),
                          title: 'Completa tu mayoría de edad (+18)',
                          message:
                              'Debes registrar tu fecha de nacimiento en tu '
                              'perfil para poder realizar pedidos.',
                          tone: BdFeedbackTone.warning,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      BdPrimaryButton(
                        label: 'Editar perfil',
                        icon: Icons.edit_outlined,
                        onPressed: () => _editProfile(context),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      BdCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Dirección guardada',
                              style: AppTypography.subtitle,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft,
                                    borderRadius: AppRadius.fieldBorder,
                                  ),
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.location_on_outlined,
                                    size: AppSizes.iconSm,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _savedDestination != null
                                            ? _savedDestination!.address
                                            : 'Sin dirección guardada todavía',
                                        style: AppTypography.bodySemibold,
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                      Text(
                                        _savedDestination?.reference
                                                    .trim()
                                                    .isNotEmpty ==
                                                true
                                            ? _savedDestination!.reference
                                            : 'Selecciona tu dirección de entrega '
                                                  'cuando realices un pedido.',
                                        style: AppTypography.helper,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            BdSecondaryButton(
                              label: 'Editar dirección guardada',
                              icon: Icons.edit_location_alt_outlined,
                              onPressed: () => _pickSavedAddress(context),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      BdSecondaryButton(
                        label: 'Ir a mi panel',
                        icon: Icons.dashboard_outlined,
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => HomePage(session: session),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      BdSecondaryButton(
                        label: 'Ver mis mensajes',
                        icon: Icons.chat_bubble_outline,
                        onPressed: () => _openMessages(context),
                      ),
                      if (user.isDriver) ...[
                        const SizedBox(height: AppSpacing.sm),
                        BdSecondaryButton(
                          label: 'Ver mis calificaciones',
                          icon: Icons.star_outline,
                          onPressed: () => _openDriverRatings(context, user),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      BdSecondaryButton(
                        label: 'Cerrar sesión',
                        icon: Icons.logout,
                        foregroundColor: AppColors.error,
                        onPressed: () => _logout(context, controller),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Los cambios requieren confirmación. La cuenta no cambia '
                        'de rol desde este perfil.',
                        style: AppTypography.helper,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickSavedAddress(BuildContext context) async {
    if (!AppRouter.routes.containsKey(LocationRoutes.seleccionarDestino)) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'El selector de dirección está disponible en la app completa.',
            ),
          ),
        );
      return;
    }

    final result = await Navigator.pushNamed<DeliveryDestination?>(
      context,
      LocationRoutes.seleccionarDestino,
      arguments: {'initialDestination': _savedDestination},
    );
    if (result != null && mounted) {
      setState(() => _savedDestination = result);
    }
  }

  void _openMessages(BuildContext context) {
    if (AppRouter.routes.containsKey(ChatRoutes.conversations)) {
      Navigator.pushNamed(context, ChatRoutes.conversations);
      return;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Los mensajes están disponibles en la app completa.'),
        ),
      );
  }

  void _openDriverRatings(BuildContext context, AppUser user) {
    if (AppRouter.routes.containsKey(DeliveryRoutes.driverRatings)) {
      Navigator.pushNamed(context, DeliveryRoutes.driverRatings);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DeliveryDriverRatingsPage(
          identity: IdentityContract.fromUser(user),
        ),
      ),
    );
  }

  Future<void> _checkEmail(
    BuildContext context,
    AuthController controller,
  ) async {
    setState(() => _checkingEmail = true);
    final result = await controller.checkEmailVerified();
    if (!mounted) return;
    setState(() => _checkingEmail = false);
    if (!context.mounted) return;
    result.fold(
      onSuccess: (verified) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                verified
                    ? 'Correo verificado correctamente.'
                    : 'Tu correo aún no aparece como confirmado.',
              ),
            ),
          );
      },
      onFailure: (failure) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }

  Future<void> _resendEmail(
    BuildContext context,
    AuthController controller,
  ) async {
    setState(() => _resendingEmail = true);
    final result = await controller.resendEmailVerification();
    if (!mounted) return;
    setState(() => _resendingEmail = false);
    if (!context.mounted) return;
    result.fold(
      onSuccess: (_) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Correo de verificación reenviado.')),
          );
      },
      onFailure: (failure) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }

  Future<void> _editProfile(BuildContext context) async {
    final updated = await Navigator.pushNamed(context, EditProfilePage.route);
    if (updated == true && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Perfil actualizado correctamente')),
        );
    }
  }

  Future<void> _logout(BuildContext context, AuthController controller) async {
    if (sl.isRegistered<ClearCartUseCase>()) {
      await sl.get<ClearCartUseCase>()();
    }
    await controller.logout();
    if (context.mounted) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        LoginPage.route,
        (route) => false,
      );
    }
  }
}

class _ProfileInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ProfileInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadius.fieldBorder,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: AppSizes.iconSm, color: AppColors.primary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTypography.helper),
              const SizedBox(height: 2),
              Text(value, style: AppTypography.bodySemibold),
            ],
          ),
        ),
      ],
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
