import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/result/result.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../application/use_cases/cancel_order_use_case.dart';
import '../../application/use_cases/get_customer_orders_use_case.dart';
import '../../application/use_cases/order_delivery_alternatives_use_case.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_status.dart';
import 'pedido_estado_page.dart';

enum _NoDriversSelection { wait, increaseOffer, pickup, ownDelivery, cancel }

/// Pantalla `CLIENT-08`: historial y detalle de pedidos del cliente con
/// precios históricos congelados (RN08).
class OrdersHistoryPage extends StatefulWidget {
  final UserSession session;
  final GetCustomerOrdersUseCase? getCustomerOrdersUseCase;
  final CancelOrderUseCase? cancelOrderUseCase;
  final OrderDeliveryAlternativesUseCase? deliveryAlternativesUseCase;
  final Future<void> Function(Order order)? onIncreaseDeliveryOffer;

  const OrdersHistoryPage({
    super.key,
    required this.session,
    this.getCustomerOrdersUseCase,
    this.cancelOrderUseCase,
    this.deliveryAlternativesUseCase,
    this.onIncreaseDeliveryOffer,
  });

  @override
  State<OrdersHistoryPage> createState() => _OrdersHistoryPageState();
}

class _OrdersHistoryPageState extends State<OrdersHistoryPage> {
  bool _isLoading = true;
  List<Order> _orders = [];
  String? _error;

  GetCustomerOrdersUseCase get _useCase =>
      widget.getCustomerOrdersUseCase ??
      (sl.isRegistered<GetCustomerOrdersUseCase>()
          ? sl.get<GetCustomerOrdersUseCase>()
          : throw Exception('GetCustomerOrdersUseCase no registrado'));

  CancelOrderUseCase get _cancelUseCase =>
      widget.cancelOrderUseCase ??
      (sl.isRegistered<CancelOrderUseCase>()
          ? sl.get<CancelOrderUseCase>()
          : throw Exception('CancelOrderUseCase no registrado'));

  OrderDeliveryAlternativesUseCase get _alternativesUseCase =>
      widget.deliveryAlternativesUseCase ??
      sl.get<OrderDeliveryAlternativesUseCase>();

  @override
  void initState() {
    super.initState();
    _fetchOrders();
  }

  Future<void> _fetchOrders() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final res = await _useCase(widget.session.userId);

    if (!mounted) return;

    switch (res) {
      case Success(:final data):
        setState(() {
          _orders = data;
          _isLoading = false;
        });
      case FailureResult(:final failure):
        setState(() {
          _error = failure.message;
          _isLoading = false;
        });
    }
  }

  Future<void> _cancelOrder(Order order) async {
    final confirmed = await BdConfirmationDialog.show(
      context,
      title: 'Cancelar pedido',
      message: '¿Deseas cancelar el pedido ${order.id}?',
      confirmLabel: 'Cancelar pedido',
      cancelLabel: 'Volver',
      confirmTone: BdButtonTone.danger,
    );
    if (confirmed != true || !mounted) return;

    final result = await _cancelUseCase(
      orderId: order.id,
      customerId: widget.session.userId,
    );
    if (!mounted) return;
    switch (result) {
      case Success():
        await _fetchOrders();
      case FailureResult(:final failure):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _showDeliveryAlternatives(Order order) async {
    final result = await _alternativesUseCase.availableFor(
      order: order,
      customerId: widget.session.userId,
    );
    if (!mounted) return;

    switch (result) {
      case FailureResult(:final failure):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
      case Success(:final data):
        final selected = await showModalBottomSheet<_NoDriversSelection>(
          context: context,
          showDragHandle: true,
          backgroundColor: AppColors.surface,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: AppSpacing.screenPadding,
              children: [
                Text(
                  'No hay repartidores disponibles',
                  style: AppTypography.title,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Puedes volver a intentar la búsqueda o elegir una alternativa disponible.',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.sm),
                ListTile(
                  leading: const Icon(
                    Icons.hourglass_top,
                    color: AppColors.primary,
                  ),
                  title: const Text('Esperar más repartidores'),
                  onTap: () => Navigator.pop(context, _NoDriversSelection.wait),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.price_change,
                    color: AppColors.primary,
                  ),
                  title: const Text('Aumentar tarifa ofrecida'),
                  onTap: () =>
                      Navigator.pop(context, _NoDriversSelection.increaseOffer),
                ),
                for (final method in data)
                  ListTile(
                    leading: Icon(
                      method == OrderDeliveryMethod.pickup
                          ? Icons.storefront_outlined
                          : Icons.delivery_dining_outlined,
                      color: AppColors.primary,
                    ),
                    title: Text(_deliveryMethodLabel(method)),
                    onTap: () => Navigator.pop(
                      context,
                      method == OrderDeliveryMethod.pickup
                          ? _NoDriversSelection.pickup
                          : _NoDriversSelection.ownDelivery,
                    ),
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.cancel_outlined,
                    color: AppColors.error,
                  ),
                  title: const Text('Cancelar pedido'),
                  onTap: () =>
                      Navigator.pop(context, _NoDriversSelection.cancel),
                ),
              ],
            ),
          ),
        );
        if (!mounted || selected == null) return;
        if (selected == _NoDriversSelection.wait) {
          final waitResult = await _alternativesUseCase.waitForAvailableDrivers(
            order: order,
            customerId: widget.session.userId,
          );
          if (!mounted) return;
          switch (waitResult) {
            case Success():
              await _fetchOrders();
            case FailureResult(:final failure):
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(failure.message)));
          }
          return;
        }
        if (selected == _NoDriversSelection.increaseOffer) {
          final onIncrease = widget.onIncreaseDeliveryOffer;
          if (onIncrease == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'La negociación de tarifa se gestiona desde el módulo de delivery.',
                ),
              ),
            );
          } else {
            await onIncrease(order);
          }
          return;
        }
        if (selected == _NoDriversSelection.cancel) {
          await _cancelOrder(order);
          return;
        }

        final changeResult = await _alternativesUseCase.select(
          order: order,
          customerId: widget.session.userId,
          deliveryMethod: selected == _NoDriversSelection.pickup
              ? OrderDeliveryMethod.pickup
              : OrderDeliveryMethod.storeDelivery,
        );
        if (!mounted) return;
        switch (changeResult) {
          case Success():
            await _fetchOrders();
          case FailureResult(:final failure):
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(failure.message)));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CLIENT-08 · BEBIDAS DELIVERY',
        title: 'Historial de Pedidos',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Actualizar',
            onPressed: _fetchOrders,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: AppSpacing.screenPadding,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: BdFeedbackBanner(
                      title: 'Error al cargar pedidos',
                      message: _error!,
                      tone: BdFeedbackTone.error,
                      action: BdSecondaryButton(
                        label: 'Reintentar',
                        fullWidth: false,
                        onPressed: _fetchOrders,
                      ),
                    ),
                  ),
                ),
              )
            : _orders.isEmpty
            ? const BdEmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Aún no tienes pedidos registrados',
                message: 'Crea tu primer pedido desde el resumen para verlo reflejado en este historial.',
              )
            : RefreshIndicator(
                onRefresh: _fetchOrders,
                child: ListView.builder(
                  padding: AppSpacing.screenPadding,
                  itemCount: _orders.length,
                  itemBuilder: (context, index) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: _buildOrderCard(_orders[index]),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }

  Widget _buildOrderCard(Order order) {
    return BdCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    size: AppSizes.iconSm,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Pedido #${order.id}',
                      style: AppTypography.subtitle,
                    ),
                  ),
                ],
              ),
              BdStatusBadge(
                label: order.status.displayName,
                tone: _statusTone(order.status),
                icon: _statusIcon(order.status),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Fecha: ${_formatDate(order.createdAt)}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.sm),
          _OrderMetaRow(
            icon: Icons.storefront_outlined,
            text: 'Comercio: ${order.storeId}',
          ),
          const SizedBox(height: AppSpacing.xs),
          _OrderMetaRow(
            icon: Icons.location_on_outlined,
            text: 'Entrega: ${order.deliveryAddress}',
          ),
          const SizedBox(height: AppSpacing.xs),
          _OrderMetaRow(
            icon: Icons.local_shipping_outlined,
            text: _deliveryMethodLabel(order.deliveryMethod),
          ),
          const SizedBox(height: AppSpacing.xs),
          _OrderMetaRow(
            icon: Icons.payments_outlined,
            text: 'Pago: ${order.paymentMethod?.displayName ?? 'Efectivo'}',
          ),
          if (order.rejectionReason != null) ...[
            const SizedBox(height: AppSpacing.sm),
            BdFeedbackBanner(
              message: 'Motivo del rechazo: ${order.rejectionReason}',
              tone: BdFeedbackTone.error,
            ),
          ],
          if (order.status == OrderStatus.noDriversAvailable) ...[
            const SizedBox(height: AppSpacing.md),
            BdSecondaryButton(
              onPressed: () => _showDeliveryAlternatives(order),
              icon: Icons.alt_route,
              label: 'Ver alternativas de entrega',
            ),
          ],
          if (order.timeline.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text('Seguimiento', style: AppTypography.bodySemibold),
            const SizedBox(height: AppSpacing.xs),
            for (final change in order.timeline)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Icon(
                        Icons.circle,
                        size: 8,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: 2,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            change.status.displayName,
                            style: AppTypography.body,
                          ),
                          Text(
                            _formatDate(change.changedAt),
                            style: AppTypography.helper,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const Divider(height: AppSpacing.xl),
          Text(
            'Artículos (Precios Históricos Congelados):',
            style: AppTypography.bodySemibold,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadius.badgeBorder,
                    ),
                    child: Text(
                      '${item.quantity}x',
                      style: AppTypography.label.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.productName, style: AppTypography.bodyMedium),
                        Text(
                          'Precio congelado: \$${item.frozenUnitPrice.toStringAsFixed(2)} c/u'
                          '${item.isReturnable ? ' (Retornable)' : ''}',
                          style: AppTypography.helper,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '\$${item.subtotal.toStringAsFixed(2)}',
                    style: AppTypography.bodySemibold,
                  ),
                ],
              ),
            ),
          if (order.missingContainersFee > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Cargo por envases faltantes:',
                    style: AppTypography.label.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                ),
                Text(
                  '+\$${order.missingContainersFee.toStringAsFixed(2)}',
                  style: AppTypography.label.copyWith(color: AppColors.accent),
                ),
              ],
            ),
          ],
          const Divider(height: AppSpacing.xl),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Inalterable:',
                  style: AppTypography.subtitle,
                ),
              ),
              Text(
                '\$${order.total.toStringAsFixed(2)}',
                style: AppTypography.price.copyWith(fontSize: 18),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Precios conservados del pedido en USD. Cambios en el catálogo no modifican estos importes.',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              BdSecondaryButton(
                label: 'Ver seguimiento',
                icon: Icons.timeline_outlined,
                fullWidth: false,
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => PedidoEstadoPage(orderId: order.id),
                    ),
                  );
                },
              ),
              if (order.canCancel)
                TextButton.icon(
                  onPressed: () => _cancelOrder(order),
                  icon: const Icon(
                    Icons.cancel_outlined,
                    size: AppSizes.iconSm,
                    color: AppColors.error,
                  ),
                  label: Text(
                    'Cancelar pedido',
                    style: AppTypography.bodySemibold.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _deliveryMethodLabel(OrderDeliveryMethod method) => switch (method) {
    OrderDeliveryMethod.pickup => 'Retiro en el local',
    OrderDeliveryMethod.storeDelivery => 'Delivery propio',
    OrderDeliveryMethod.externalDelivery => 'Repartidor externo',
  };

  BdStatusTone _statusTone(OrderStatus status) => switch (status) {
    OrderStatus.created ||
    OrderStatus.preparing ||
    OrderStatus.lookingForDriver ||
    OrderStatus.noDriversAvailable => BdStatusTone.pending,
    OrderStatus.confirmed ||
    OrderStatus.pickedUp ||
    OrderStatus.readyForDelivery => BdStatusTone.accepted,
    OrderStatus.driverAssigned ||
    OrderStatus.inDelivery => BdStatusTone.inTransit,
    OrderStatus.readyForPickup ||
    OrderStatus.delivered => BdStatusTone.delivered,
    OrderStatus.rejected => BdStatusTone.rejected,
    OrderStatus.cancelled => BdStatusTone.canceled,
  };

  IconData _statusIcon(OrderStatus status) => switch (status) {
    OrderStatus.created => Icons.hourglass_top,
    OrderStatus.confirmed => Icons.check_circle_outline,
    OrderStatus.rejected => Icons.cancel_outlined,
    OrderStatus.preparing => Icons.restaurant,
    OrderStatus.readyForPickup => Icons.storefront,
    OrderStatus.pickedUp => Icons.shopping_bag,
    OrderStatus.readyForDelivery => Icons.inventory_2,
    OrderStatus.lookingForDriver => Icons.search,
    OrderStatus.noDriversAvailable => Icons.person_search,
    OrderStatus.driverAssigned => Icons.two_wheeler,
    OrderStatus.inDelivery => Icons.local_shipping,
    OrderStatus.delivered => Icons.done_all,
    OrderStatus.cancelled => Icons.block,
  };

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}

class _OrderMetaRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _OrderMetaRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(text, style: AppTypography.body)),
      ],
    );
  }
}
