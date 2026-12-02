import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';

/// Barra superior estandarizada (`Navigation/TopBar`) con soporte opcional
/// para código/contexto, botón atrás, campana de notificaciones y acciones extra.
class BdTopBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? eyebrow;
  final bool showBack;
  final VoidCallback? onBack;
  final VoidCallback? onNotificationsTap;
  final int unreadNotifications;
  final List<Widget>? extraActions;

  const BdTopBar({
    super.key,
    required this.title,
    this.eyebrow,
    this.showBack = true,
    this.onBack,
    this.onNotificationsTap,
    this.unreadNotifications = 0,
    this.extraActions,
  });

  @override
  Size get preferredSize => const Size.fromHeight(AppSizes.topBarHeight);

  @override
  Widget build(BuildContext context) {
    final canPop = showBack && (onBack != null || Navigator.canPop(context));

    return AppBar(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      leading: canPop
          ? IconButton(
              tooltip: 'Volver',
              onPressed: onBack ?? () => Navigator.maybePop(context),
              icon: const Icon(
                Icons.arrow_back,
                size: AppSizes.iconMd,
                color: AppColors.textPrimary,
              ),
            )
          : null,
      titleSpacing: canPop ? 0 : AppSpacing.screenMargin,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (eyebrow != null && eyebrow!.trim().isNotEmpty)
            Text(
              eyebrow!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.helper.copyWith(fontSize: 10),
            ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.title,
          ),
        ],
      ),
      actions: [
        ...?extraActions,
        if (onNotificationsTap != null)
          IconButton(
            tooltip: unreadNotifications > 0
                ? 'Notificaciones ($unreadNotifications sin leer)'
                : 'Notificaciones',
            onPressed: onNotificationsTap,
            icon: Badge(
              isLabelVisible: unreadNotifications > 0,
              backgroundColor: AppColors.accent,
              label: Text(
                unreadNotifications > 99 ? '99+' : '$unreadNotifications',
              ),
              child: const Icon(
                Icons.notifications_outlined,
                size: AppSizes.iconMd,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        const SizedBox(width: AppSpacing.xs),
      ],
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, color: AppColors.border),
      ),
    );
  }
}

/// Elemento de navegación inferior para `BdBottomBar`.
class BdNavItem {
  final String label;
  final IconData icon;
  final IconData? activeIcon;

  const BdNavItem({required this.label, required this.icon, this.activeIcon});
}

/// Roles con variantes de barra inferior documentadas en Figma.
enum BdRoleNavKind { client, store, driver }

/// Barra de navegación inferior (`Navigation/BottomBar`) con variantes por rol.
class BdBottomBar extends StatelessWidget {
  final List<BdNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const BdBottomBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  /// Configuraciones predeterminadas por rol según la guía visual.
  static List<BdNavItem> itemsForRole(BdRoleNavKind role) => switch (role) {
    BdRoleNavKind.client => const [
      BdNavItem(
        label: 'Inicio',
        icon: Icons.home_outlined,
        activeIcon: Icons.home,
      ),
      BdNavItem(
        label: 'Cerca',
        icon: Icons.location_on_outlined,
        activeIcon: Icons.location_on,
      ),
      BdNavItem(
        label: 'Pedidos',
        icon: Icons.shopping_bag_outlined,
        activeIcon: Icons.shopping_bag,
      ),
      BdNavItem(
        label: 'Chat',
        icon: Icons.chat_bubble_outline,
        activeIcon: Icons.chat_bubble,
      ),
      BdNavItem(
        label: 'Perfil',
        icon: Icons.person_outline,
        activeIcon: Icons.person,
      ),
    ],
    BdRoleNavKind.store => const [
      BdNavItem(
        label: 'Inicio',
        icon: Icons.dashboard_outlined,
        activeIcon: Icons.dashboard,
      ),
      BdNavItem(
        label: 'Productos',
        icon: Icons.inventory_2_outlined,
        activeIcon: Icons.inventory_2,
      ),
      BdNavItem(
        label: 'Pedidos',
        icon: Icons.receipt_long_outlined,
        activeIcon: Icons.receipt_long,
      ),
      BdNavItem(
        label: 'Perfil',
        icon: Icons.person_outline,
        activeIcon: Icons.person,
      ),
    ],
    BdRoleNavKind.driver => const [
      BdNavItem(
        label: 'Inicio',
        icon: Icons.home_outlined,
        activeIcon: Icons.home,
      ),
      BdNavItem(
        label: 'Ofertas',
        icon: Icons.local_offer_outlined,
        activeIcon: Icons.local_offer,
      ),
      BdNavItem(
        label: 'Historial',
        icon: Icons.history_outlined,
        activeIcon: Icons.history,
      ),
      BdNavItem(
        label: 'Perfil',
        icon: Icons.person_outline,
        activeIcon: Icons.person,
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: AppSizes.bottomBarHeight,
          child: Row(
            children: List.generate(items.length, (index) {
              final item = items[index];
              final isSelected = index == currentIndex;
              final color = isSelected
                  ? AppColors.primary
                  : AppColors.textSecondary;

              return Expanded(
                child: InkWell(
                  onTap: () => onTap(index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.sm,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSelected
                              ? (item.activeIcon ?? item.icon)
                              : item.icon,
                          size: AppSizes.iconSm + 2,
                          color: color,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.helper.copyWith(
                            fontSize: 11,
                            color: color,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
