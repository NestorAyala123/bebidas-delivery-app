import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_avatar.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../cart/application/use_cases/clear_cart_use_case.dart';
import '../../../chat/presentation/chat_launcher.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../delivery/presentation/pages/delivery_driver_ratings_page.dart';
import '../../../delivery/presentation/routes/delivery_routes.dart';
import '../../../delivery/presentation/widgets/driver_dashboard_section.dart';
import '../../../event_services/presentation/pages/listado_servicios_page.dart';
import '../../../location/presentation/pages/mapa_proximo_page.dart';
import '../../../notifications/presentation/routes/notifications_routes.dart';
import '../../../orders/presentation/pages/order_summary_page.dart';
import '../../../orders/presentation/pages/orders_history_page.dart';
import '../../../orders/presentation/pages/store_orders_page.dart';
import '../../../stores/presentation/pages/client_stores_page.dart';
import '../../../stores/presentation/routes/stores_routes.dart';
import '../../../stores/presentation/widgets/store_dashboard_section.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart' as rbac;
import '../../domain/entities/user_session.dart';
import '../routes/auth_routes.dart';
import '../state/auth_controller.dart';
import '../widgets/role_access_gate.dart';
import '../widgets/role_bottom_bar.dart';

class HomePage extends StatelessWidget {
  final UserSession session;

  const HomePage({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final roleLabel = _roleLabel(session.role);
    final roleIcon = _roleIcon(session.role);
    final isClient = session.user.isClient;
    final isStore = session.user.isStore;
    final canUseDelivery = isClient || isStore || session.user.isDriver;
    final canBrowseEventServices = isClient || session.user.isEventProvider;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: '${_roleEyebrow(session.role)} · BEBIDAS DELIVERY',
        title: 'Bebidas Delivery - Panel',
        showBack: false,
        onNotificationsTap: () => NotificationsRoutes.open(context),
        extraActions: [
          const ChatInboxButton(),
          IconButton(
            icon: const Icon(Icons.logout, size: AppSizes.iconMd),
            tooltip: 'Cerrar Sesión',
            onPressed: () => _logout(context),
          ),
        ],
      ),
      bottomNavigationBar: RoleBottomBar(
        session: session,
        currentTab: RoleNavTab.home,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BdCard(
                    child: Row(
                      children: [
                        BdAvatar(
                          name: session.user.name.trim().isEmpty
                              ? session.email
                              : session.user.name,
                          size: AppSizes.avatarLg,
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                session.user.name.trim().isEmpty
                                    ? 'Hola'
                                    : 'Hola, ${session.user.name.trim()}',
                                style: AppTypography.title,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                session.email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.helper,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  BdStatusBadge(
                                    label: roleLabel,
                                    tone: BdStatusTone.accepted,
                                    icon: roleIcon,
                                    compact: true,
                                  ),
                                  Text(
                                    'Sesión: ${session.userId}',
                                    style: AppTypography.helper,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  if (isClient) ...[
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: AppRadius.cardBorder,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EXPLORA COMERCIOS Y BEBIDAS',
                            style: AppTypography.label.copyWith(
                              color: AppColors.onPrimary.withValues(
                                alpha: 0.85,
                              ),
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            '¿Qué deseas tomar hoy?',
                            style: AppTypography.title.copyWith(
                              color: AppColors.onPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Consulta precios por volumen y envases retornables en USD.',
                            style: AppTypography.helper.copyWith(
                              color: AppColors.onPrimary.withValues(alpha: 0.9),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          BdAccentButton(
                            key: const Key('client-home-explore-stores'),
                            label: 'Explorar comercios',
                            icon: Icons.storefront_outlined,
                            fullWidth: false,
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      ClientStoresPage(session: session),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                  if (isStore) ...[StoreDashboardSection(session: session)],
                  if (session.user.isDriver) ...[
                    DriverDashboardSection(session: session),
                  ],
                  Text(
                    'Accesos Rápidos ($roleLabel)',
                    style: AppTypography.subtitle,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (isClient) ...[
                    _HomeActionCard(
                      icon: Icons.storefront_outlined,
                      title: 'Explorar Comercios y Catálogo',
                      subtitle: 'Busca bebidas, revisa precios por rango y agrega al carrito',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => ClientStoresPage(session: session),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _HomeActionCard(
                      icon: Icons.shopping_cart_checkout,
                      title: 'Crear Pedido / Resumen',
                      subtitle:
                          'Precios por rango, envases y creación pendiente',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Crear pedido',
                              allowedRoles: const {rbac.Role.client},
                              child: OrderSummaryPage(session: session),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _HomeActionCard(
                      icon: Icons.receipt_long_outlined,
                      title: 'Historial de Pedidos',
                      subtitle: 'Pedidos registrados con precios históricos congelados',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Historial de pedidos',
                              allowedRoles: const {rbac.Role.client},
                              child: OrdersHistoryPage(session: session),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  _HomeActionCard(
                    icon: Icons.forum_outlined,
                    title: 'Mensajes',
                    subtitle: 'Chats con clientes, comercios y proveedores',
                    trailing: const ChatInboxButton(notify: false),
                    onTap: () => ChatLauncher.openInbox(context),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (isStore) ...[
                    _HomeActionCard(
                      icon: Icons.storefront_outlined,
                      title: 'Administrar comercio y catálogo',
                      subtitle: 'Perfil, productos y disponibilidad',
                      onTap: () =>
                          Navigator.pushNamed(context, StoresRoutes.management),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _HomeActionCard(
                      icon: Icons.receipt_long_outlined,
                      title: 'Gestionar pedidos del comercio',
                      subtitle: 'Aceptar, preparar y actualizar pedidos',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Pedidos del comercio',
                              allowedRoles: const {rbac.Role.store},
                              child: StoreOrdersPage(session: session),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  if (isClient) ...[
                    _HomeActionCard(
                      icon: Icons.map_outlined,
                      title: 'Mapa de Comercios Cercanos',
                      subtitle: 'Explora comercios disponibles en tu zona',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Mapa de comercios',
                              allowedRoles: const {rbac.Role.client},
                              child: const MapaProximoPage(),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  if (canBrowseEventServices) ...[
                    _HomeActionCard(
                      icon: Icons.celebration_outlined,
                      title: 'Servicios para Eventos',
                      subtitle: 'Bartenders, hielo, DJs y barras',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Servicios para Eventos',
                              allowedRoles: const {
                                rbac.Role.client,
                                rbac.Role.eventProvider,
                              },
                              child: const ListadoServiciosPage(),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  if (canUseDelivery) ...[
                    _HomeActionCard(
                      icon: Icons.local_shipping_outlined,
                      title: 'Módulo de Delivery',
                      subtitle:
                          'Ofertas, contraofertas y asignación de repartidor',
                      onTap: () =>
                          Navigator.pushNamed(context, DeliveryRoutes.offers),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  if (session.user.isDriver) ...[
                    _HomeActionCard(
                      icon: Icons.star_outline,
                      title: 'Mis Calificaciones',
                      subtitle: 'Promedio y reseñas recibidas por tus entregas',
                      onTap: () {
                        if (AppRouter.routes.containsKey(
                          DeliveryRoutes.driverRatings,
                        )) {
                          Navigator.pushNamed(
                            context,
                            DeliveryRoutes.driverRatings,
                          );
                          return;
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RoleAccessGate(
                              title: 'Mis Calificaciones',
                              allowedRoles: const {rbac.Role.driver},
                              child: DeliveryDriverRatingsPage(
                                identity: IdentityContract.fromUser(
                                  session.user,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  BdSecondaryButton(
                    label: 'Cerrar Sesión',
                    icon: Icons.logout,
                    foregroundColor: AppColors.error,
                    onPressed: () => _logout(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Ends the session for real before leaving: protected pages read it.
  Future<void> _logout(BuildContext context) async {
    if (sl.isRegistered<ClearCartUseCase>()) {
      await sl.get<ClearCartUseCase>()();
    }
    if (sl.isRegistered<AuthController>()) {
      await sl.get<AuthController>().logout();
    }
    if (!context.mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      AuthRoutes.login,
      (route) => false,
    );
  }
}

class _HomeActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _HomeActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: AppSizes.iconMd, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTypography.bodySemibold),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTypography.helper),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          trailing ??
              const Icon(
                Icons.chevron_right,
                size: AppSizes.iconMd,
                color: AppColors.textSecondary,
              ),
        ],
      ),
    );
  }
}

String _roleEyebrow(UserRole role) => switch (role) {
  UserRole.client => 'CLIENT-01',
  UserRole.store => 'STORE-01',
  UserRole.driver => 'DRIVER-01',
  UserRole.eventProvider => 'EVENTOS-01',
};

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
