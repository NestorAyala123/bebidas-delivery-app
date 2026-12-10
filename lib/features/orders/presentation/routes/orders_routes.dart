import 'package:flutter/material.dart';

import '../../../../core/router/feature_route_module.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/order.dart';
import '../pages/checkout_page.dart';
import '../pages/mis_pedidos_page.dart';
import '../pages/pedido_estado_page.dart';

/// Rutas modulares de pedidos, estado y checkout (David).
class OrdersRoutes implements FeatureRouteModule {
  static const String misPedidos = '/pedidos';
  static const String estado = '/pedidos/estado';
  static const String checkout = '/pedidos/checkout';

  @override
  Map<String, WidgetBuilder> get routes => {
    misPedidos: (context) => SessionGate(
      title: 'Mis pedidos',
      builder: (_, _) => const RoleAccessGate(
        title: 'Mis pedidos',
        allowedRoles: {Role.client},
        child: MisPedidosPage(),
      ),
    ),
  };

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    if (settings.name == estado) {
      final args = settings.arguments;
      final orderId = args is String ? args : (args as Order?)?.id;
      if (orderId != null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (context) => SessionGate(
            title: 'Estado del pedido',
            builder: (_, _) => RoleAccessGate(
              title: 'Estado del pedido',
              allowedRoles: const {Role.client},
              child: PedidoEstadoPage(orderId: orderId),
            ),
          ),
        );
      }
    }

    if (settings.name == checkout) {
      final order = settings.arguments as Order?;
      if (order != null) {
        return MaterialPageRoute<bool>(
          settings: settings,
          builder: (context) => SessionGate(
            title: 'Checkout del pedido',
            builder: (_, _) => RoleAccessGate(
              title: 'Checkout del pedido',
              allowedRoles: const {Role.client},
              child: CheckoutPage(order: order),
            ),
          ),
        );
      }
    }

    return null;
  }
}
