import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../chat/presentation/routes/chat_routes.dart';
import '../../../delivery/presentation/routes/delivery_routes.dart';
import '../../../event_services/presentation/routes/event_services_routes.dart';
import '../../../location/presentation/routes/location_routes.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../orders/presentation/pages/orders_history_page.dart';
import '../../../orders/presentation/routes/orders_routes.dart';
import '../../../stores/presentation/routes/stores_routes.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/role.dart' as rbac;
import '../../domain/entities/user_session.dart';
import '../pages/home_page.dart';
import '../pages/profile_page.dart';
import 'role_access_gate.dart';

/// Destinos principales de la barra inferior por rol.
enum RoleNavTab { home, exploreOrCatalog, ordersOrOffers, chat, profile }

/// Barra de navegación inferior adaptada a cada rol autenticado.
///
/// Sigue los destinos definidos en la guía visual para Cliente, Comercio y
/// Repartidor, además de una variante coherente para Proveedor de eventos.
class RoleBottomBar extends StatelessWidget {
  final UserSession session;
  final RoleNavTab currentTab;

  const RoleBottomBar({
    super.key,
    required this.session,
    required this.currentTab,
  });

  List<BdNavItem> get _items => switch (session.role) {
    UserRole.client => BdBottomBar.itemsForRole(BdRoleNavKind.client),
    UserRole.store => BdBottomBar.itemsForRole(BdRoleNavKind.store),
    UserRole.driver => BdBottomBar.itemsForRole(BdRoleNavKind.driver),
    UserRole.eventProvider => const [
      BdNavItem(
        label: 'Inicio',
        icon: Icons.home_outlined,
        activeIcon: Icons.home,
      ),
      BdNavItem(
        label: 'Servicios',
        icon: Icons.celebration_outlined,
        activeIcon: Icons.celebration,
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
  };

  int get _currentIndex => switch (session.role) {
    UserRole.client => switch (currentTab) {
      RoleNavTab.home => 0,
      RoleNavTab.exploreOrCatalog => 1,
      RoleNavTab.ordersOrOffers => 2,
      RoleNavTab.chat => 3,
      RoleNavTab.profile => 4,
    },
    UserRole.store ||
    UserRole.driver ||
    UserRole.eventProvider => switch (currentTab) {
      RoleNavTab.home => 0,
      RoleNavTab.exploreOrCatalog => 1,
      RoleNavTab.ordersOrOffers || RoleNavTab.chat =>
        session.role == UserRole.eventProvider && currentTab == RoleNavTab.chat
            ? 2
            : 2,
      RoleNavTab.profile => 3,
    },
  };

  @override
  Widget build(BuildContext context) {
    return BdBottomBar(
      items: _items,
      currentIndex: _currentIndex,
      onTap: (index) => _handleTap(context, index),
    );
  }

  void _handleTap(BuildContext context, int index) {
    if (index == _currentIndex) return;

    switch (session.role) {
      case UserRole.client:
        switch (index) {
          case 0:
            _openHome(context);
          case 1:
            _pushRouteIfRegistered(context, LocationRoutes.mapa);
          case 2:
            _openClientOrders(context);
          case 3:
            _pushRouteIfRegistered(context, ChatRoutes.conversations);
          case 4:
            _openProfile(context);
        }
      case UserRole.store:
        switch (index) {
          case 0:
            _openHome(context);
          case 1:
            _pushRouteIfRegistered(context, StoresRoutes.management);
          case 2:
            _pushRouteIfRegistered(context, StoresRoutes.orders);
          case 3:
            _openProfile(context);
        }
      case UserRole.driver:
        switch (index) {
          case 0:
            _openHome(context);
          case 1:
            _pushRouteIfRegistered(context, DeliveryRoutes.offers);
          case 2:
            _pushRouteIfRegistered(context, DeliveryRoutes.history);
          case 3:
            _openProfile(context);
        }
      case UserRole.eventProvider:
        switch (index) {
          case 0:
            _openHome(context);
          case 1:
            _pushRouteIfRegistered(context, EventServicesRoutes.listado);
          case 2:
            _pushRouteIfRegistered(context, ChatRoutes.conversations);
          case 3:
            _openProfile(context);
        }
    }
  }

  void _openHome(BuildContext context) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => HomePage(session: session)),
    );
  }

  void _openProfile(BuildContext context) {
    if (AppRouter.routes.containsKey(ProfilePage.route)) {
      Navigator.pushReplacementNamed(context, ProfilePage.route);
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => const ProfilePage()),
    );
  }

  void _openClientOrders(BuildContext context) {
    if (sl.isRegistered<OrderRepository>()) {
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
      return;
    }
    _pushRouteIfRegistered(context, OrdersRoutes.misPedidos);
  }

  void _pushRouteIfRegistered(BuildContext context, String routeName) {
    if (AppRouter.routes.containsKey(routeName)) {
      Navigator.pushNamed(context, routeName);
      return;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Esta sección estará disponible en la app completa.'),
        ),
      );
  }
}
