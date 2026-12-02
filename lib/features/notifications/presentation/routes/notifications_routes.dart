import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../core/router/feature_route_module.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../pages/notifications_page.dart';

/// Rutas modulares del centro de notificaciones (`NOTIF-01`).
class NotificationsRoutes implements FeatureRouteModule {
  static const String inbox = '/notifications';

  /// Abre `NOTIF-01` usando la ruta registrada o una ruta directa de respaldo.
  static Future<void> open(BuildContext context) {
    if (AppRouter.routes.containsKey(inbox)) {
      return Navigator.pushNamed(context, inbox);
    }
    return Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SessionGate(
          title: 'Notificaciones',
          builder: (_, _) => const NotificationsPage(),
        ),
      ),
    );
  }

  @override
  Map<String, WidgetBuilder> get routes => {
    inbox: (context) => SessionGate(
      title: 'Notificaciones',
      builder: (_, _) => const NotificationsPage(),
    ),
  };

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) => null;
}
