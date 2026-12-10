import 'package:flutter/widgets.dart';

import '../../../../core/router/feature_route_module.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../users/domain/entities/role.dart';
import '../pages/client_stores_page.dart';
import '../pages/store_config_page.dart';
import '../pages/store_management_page.dart';
import '../pages/store_orders_page.dart';

class StoresRoutes implements FeatureRouteModule {
  static const String explore = '/stores/explore';
  static const String management = '/stores';
  static const String orders = '/stores/orders';
  static const String config = '/stores/config';

  @override
  Map<String, WidgetBuilder> get routes => {
    explore: (context) => SessionGate(
      title: 'Explorar comercios',
      builder: (_, _) => const RoleAccessGate(
        title: 'Explorar comercios',
        allowedRoles: {Role.client},
        child: ClientStoresPage(),
      ),
    ),
    management: (context) => SessionGate(
      title: 'Administración del comercio',
      builder: (_, _) => const RoleAccessGate(
        title: 'Administración del comercio',
        allowedRoles: {Role.store},
        child: StoreManagementPage(),
      ),
    ),
    orders: (context) => SessionGate(
      title: 'Pedidos del comercio',
      builder: (_, _) => const RoleAccessGate(
        title: 'Pedidos del comercio',
        allowedRoles: {Role.store},
        child: StoreOrdersPage(),
      ),
    ),
    config: (context) => SessionGate(
      title: 'Configuración del comercio',
      builder: (_, _) => const RoleAccessGate(
        title: 'Configuración del comercio',
        allowedRoles: {Role.store},
        child: StoreConfigPage(),
      ),
    ),
  };

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) => null;
}
