import 'package:flutter/material.dart';

import '../../../../core/router/feature_route_module.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/delivery_negotiation.dart';
import '../pages/historial_entregas_page.dart';
import '../pages/negociacion_entrega_page.dart';

/// Rutas modulares de negociación y seguimiento de entregas.
class DeliveryOffersRoutes implements FeatureRouteModule {
  static const String negociacion = '/entregas/negociacion';
  static const String historial = '/entregas/historial';

  @override
  Map<String, WidgetBuilder> get routes => {
    historial: (context) => SessionGate(
      title: 'Historial de entregas',
      builder: (_, _) => const RoleAccessGate(
        title: 'Historial de entregas',
        allowedRoles: {Role.client, Role.store, Role.driver},
        child: HistorialEntregasPage(),
      ),
    ),
  };

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    if (settings.name == negociacion) {
      final args = settings.arguments;
      final negotiationId = args is String
          ? args
          : args is DeliveryNegotiation
          ? args.id
          : null;

      if (negotiationId != null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (context) => SessionGate(
            title: 'Negociación de entrega',
            builder: (_, _) => RoleAccessGate(
              title: 'Negociación de entrega',
              allowedRoles: const {Role.client, Role.store, Role.driver},
              child: NegociacionEntregaPage(negotiationId: negotiationId),
            ),
          ),
        );
      }
    }

    return null;
  }
}
