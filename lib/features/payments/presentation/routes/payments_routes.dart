import 'package:flutter/material.dart';

import '../../../../core/router/feature_route_module.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../auth/presentation/widgets/session_gate.dart';
import '../../../orders/domain/entities/payment_method.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../pages/driver_payment_page.dart';
import '../pages/store_payment_page.dart';

/// Argumentos para abrir [DriverPaymentPage] mediante ruta nombrada.
class DriverPaymentRouteArgs {
  final String orderId;
  final String? deliveryRequestId;
  final String? assignedDriverId;
  final double? orderTotal;
  final PaymentMethod? expectedMethod;

  const DriverPaymentRouteArgs({
    required this.orderId,
    this.deliveryRequestId,
    this.assignedDriverId,
    this.orderTotal,
    this.expectedMethod,
  });
}

/// Argumentos para abrir [StorePaymentPage] mediante ruta nombrada.
class StorePaymentRouteArgs {
  final String orderId;
  final String? orderStoreId;
  final String? authorizedStoreId;
  final double? orderTotal;
  final PaymentMethod? expectedMethod;

  const StorePaymentRouteArgs({
    required this.orderId,
    this.orderStoreId,
    this.authorizedStoreId,
    this.orderTotal,
    this.expectedMethod,
  });
}

/// Módulo de rutas para las pantallas de pagos contra entrega.
class PaymentsRoutes implements FeatureRouteModule {
  static const String driverPayment = '/payments/driver';
  static const String storePayment = '/payments/store';

  /// Abre la pantalla de registro/consulta de pago del repartidor.
  static Future<void> openDriverPayment(
    BuildContext context, {
    required String orderId,
    required IdentityContract identity,
    String? deliveryRequestId,
    String? assignedDriverId,
    double? orderTotal,
    PaymentMethod? expectedMethod,
  }) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DriverPaymentPage(
          orderId: orderId,
          driverId: identity.id,
          deliveryRequestId: deliveryRequestId,
          assignedDriverId: assignedDriverId,
          orderTotal: orderTotal,
          expectedMethod: expectedMethod,
          identity: identity,
        ),
      ),
    );
  }

  /// Abre la pantalla de verificación de pago del comercio.
  static Future<void> openStorePayment(
    BuildContext context, {
    required String orderId,
    required IdentityContract identity,
    String? orderStoreId,
    String? authorizedStoreId,
    double? orderTotal,
    PaymentMethod? expectedMethod,
  }) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StorePaymentPage(
          orderId: orderId,
          storeOwnerId: identity.id,
          orderStoreId: orderStoreId,
          authorizedStoreId: authorizedStoreId,
          orderTotal: orderTotal,
          expectedMethod: expectedMethod,
          identity: identity,
        ),
      ),
    );
  }

  @override
  Map<String, WidgetBuilder> get routes => const {};

  @override
  Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    if (settings.name == driverPayment) {
      final args = settings.arguments;
      final parsed = args is DriverPaymentRouteArgs
          ? args
          : (args is String ? DriverPaymentRouteArgs(orderId: args) : null);
      if (parsed == null) return null;

      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => SessionGate(
          title: 'Pago del pedido',
          builder: (_, identity) => RoleAccessGate(
            title: 'Pago del pedido',
            allowedRoles: const {Role.driver},
            child: DriverPaymentPage(
              orderId: parsed.orderId,
              driverId: identity.id,
              deliveryRequestId: parsed.deliveryRequestId,
              assignedDriverId: parsed.assignedDriverId,
              orderTotal: parsed.orderTotal,
              expectedMethod: parsed.expectedMethod,
              identity: identity,
            ),
          ),
        ),
      );
    }

    if (settings.name == storePayment) {
      final args = settings.arguments;
      final parsed = args is StorePaymentRouteArgs
          ? args
          : (args is String ? StorePaymentRouteArgs(orderId: args) : null);
      if (parsed == null) return null;

      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => SessionGate(
          title: 'Verificación de pago',
          builder: (_, identity) => RoleAccessGate(
            title: 'Verificación de pago',
            allowedRoles: const {Role.store},
            child: StorePaymentPage(
              orderId: parsed.orderId,
              storeOwnerId: identity.id,
              orderStoreId: parsed.orderStoreId,
              authorizedStoreId: parsed.authorizedStoreId,
              orderTotal: parsed.orderTotal,
              expectedMethod: parsed.expectedMethod,
              identity: identity,
            ),
          ),
        ),
      );
    }

    return null;
  }
}
