import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_status.dart';
import '../controllers/order_flow_controller.dart';
import '../order_flow_factory.dart';
import 'pedido_estado_page.dart';

/// Historial de pedidos del cliente con su estado actual (`CLIENT-08`).
class MisPedidosPage extends StatefulWidget {
  final OrderFlowController? controller;

  const MisPedidosPage({super.key, this.controller});

  @override
  State<MisPedidosPage> createState() => _MisPedidosPageState();
}

class _MisPedidosPageState extends State<MisPedidosPage> {
  late final OrderFlowController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? buildOrderFlowController();
    _controller.addListener(_onUpdate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadOrders('customer-demo');
    });
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onUpdate);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _open(Order order) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            PedidoEstadoPage(orderId: order.id, controller: _controller),
      ),
    );
    if (mounted) {
      _controller.loadOrders('customer-demo');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'CLIENT-08 · BEBIDAS DELIVERY',
        title: 'Mis pedidos',
      ),
      body: SafeArea(
        child: _controller.isLoading && _controller.orders.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _controller.orders.isEmpty
            ? BdEmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Todavía no tienes pedidos',
                message: _controller.errorMessage ?? 'Cuando confirmes tu compra podrás seguir su estado desde aquí.',
              )
            : RefreshIndicator(
                onRefresh: () => _controller.loadOrders('customer-demo'),
                child: ListView.builder(
                  padding: AppSpacing.screenPadding,
                  itemCount: _controller.orders.length,
                  itemBuilder: (context, index) {
                    final order = _controller.orders[index];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: BdOrderCard(
                          margin: const EdgeInsets.only(bottom: AppSpacing.md),
                          code: 'Pedido ${order.id}',
                          dateText: _modeLabel(order),
                          storeName: order.isPaymentRegistered
                              ? order.paymentMethod!.label
                              : 'Pago pendiente',
                          statusLabel: _statusLabel(order.status),
                          statusTone: _statusTone(order.status),
                          totalLabel: 'Total congelado',
                          totalText: '\$${order.total.toStringAsFixed(2)} USD',
                          onTap: () => _open(order),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  static String _modeLabel(Order order) {
    if (order.isPickup) return 'Retiro en local';
    if (order.deliveryMode.isOwnDelivery) return 'Delivery del comercio';
    return 'Repartidor externo';
  }

  static String _statusLabel(OrderStatus status) => switch (status) {
    OrderStatus.created => 'Creado',
    OrderStatus.confirmed => 'Confirmado',
    OrderStatus.rejected => 'Rechazado',
    OrderStatus.preparing => 'En preparación',
    OrderStatus.readyForPickup => 'Listo para retirar',
    OrderStatus.pickedUp => 'Retirado',
    OrderStatus.readyForDelivery => 'Listo para entrega',
    OrderStatus.lookingForDriver => 'Buscando repartidor',
    OrderStatus.noDriversAvailable => 'Sin repartidores disponibles',
    OrderStatus.driverAssigned => 'Repartidor asignado',
    OrderStatus.inDelivery => 'En camino',
    OrderStatus.delivered => 'Entregado',
    OrderStatus.cancelled => 'Cancelado',
  };

  static BdStatusTone _statusTone(OrderStatus status) => switch (status) {
    OrderStatus.delivered ||
    OrderStatus.readyForPickup => BdStatusTone.delivered,
    OrderStatus.cancelled || OrderStatus.rejected => BdStatusTone.rejected,
    OrderStatus.lookingForDriver ||
    OrderStatus.noDriversAvailable ||
    OrderStatus.created => BdStatusTone.pending,
    OrderStatus.driverAssigned ||
    OrderStatus.inDelivery => BdStatusTone.inTransit,
    _ => BdStatusTone.accepted,
  };
}
