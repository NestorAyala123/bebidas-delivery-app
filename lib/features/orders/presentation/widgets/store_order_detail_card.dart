import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_status.dart';

enum StoreOrderFilter { all, pending, inProgress, completed }

/// Vista compartida para la cola y detalle de pedidos recibidos (`STORE-04`).
///
/// Muestra filtros por estado, selector compacto de cola y la tarjeta de detalle
/// del pedido activo con sus acciones disponibles de forma inmediata.
class StoreOrdersQueueView extends StatefulWidget {
  final List<Order> orders;
  final String? workingOrderId;
  final String Function(OrderStatus status)? statusLabelBuilder;
  final List<Widget> Function(Order order) actionsBuilder;

  const StoreOrdersQueueView({
    super.key,
    required this.orders,
    required this.actionsBuilder,
    this.workingOrderId,
    this.statusLabelBuilder,
  });

  @override
  State<StoreOrdersQueueView> createState() => _StoreOrdersQueueViewState();
}

class _StoreOrdersQueueViewState extends State<StoreOrdersQueueView> {
  StoreOrderFilter _filter = StoreOrderFilter.all;
  String? _selectedOrderId;

  bool _isPending(Order order) => order.status == OrderStatus.created;

  bool _isInProgress(Order order) =>
      order.status == OrderStatus.confirmed ||
      order.status == OrderStatus.preparing ||
      order.status == OrderStatus.readyForPickup ||
      order.status == OrderStatus.pickedUp ||
      order.status == OrderStatus.readyForDelivery ||
      order.status == OrderStatus.lookingForDriver ||
      order.status == OrderStatus.noDriversAvailable ||
      order.status == OrderStatus.driverAssigned ||
      order.status == OrderStatus.inDelivery;

  bool _isCompleted(Order order) =>
      order.status == OrderStatus.delivered ||
      order.status == OrderStatus.rejected ||
      order.status == OrderStatus.cancelled;

  List<Order> get _filteredOrders => switch (_filter) {
    StoreOrderFilter.all => widget.orders,
    StoreOrderFilter.pending => widget.orders.where(_isPending).toList(),
    StoreOrderFilter.inProgress => widget.orders.where(_isInProgress).toList(),
    StoreOrderFilter.completed => widget.orders.where(_isCompleted).toList(),
  };

  @override
  Widget build(BuildContext context) {
    final pendingCount = widget.orders.where(_isPending).length;
    final inProgressCount = widget.orders.where(_isInProgress).length;
    final completedCount = widget.orders.where(_isCompleted).length;
    final filtered = _filteredOrders;
    final activeOrder = filtered.isEmpty
        ? null
        : filtered.firstWhere(
            (order) => order.id == _selectedOrderId,
            orElse: () => filtered.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _QueueFilterChip(
              label: 'Todos (${widget.orders.length})',
              selected: _filter == StoreOrderFilter.all,
              onTap: () => setState(() => _filter = StoreOrderFilter.all),
            ),
            _QueueFilterChip(
              label: 'Pendientes · $pendingCount',
              selected: _filter == StoreOrderFilter.pending,
              onTap: () => setState(() => _filter = StoreOrderFilter.pending),
            ),
            _QueueFilterChip(
              label: 'En curso · $inProgressCount',
              selected: _filter == StoreOrderFilter.inProgress,
              onTap: () =>
                  setState(() => _filter = StoreOrderFilter.inProgress),
            ),
            _QueueFilterChip(
              label: 'Finalizados · $completedCount',
              selected: _filter == StoreOrderFilter.completed,
              onTap: () => setState(() => _filter = StoreOrderFilter.completed),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtered.isEmpty)
          const BdEmptyState(
            icon: Icons.inbox_outlined,
            title: 'Sin pedidos en esta vista',
            message: 'Cambia el filtro superior para revisar otros pedidos.',
          )
        else ...[
          if (filtered.length > 1) ...[
            BdCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'COLA DE PEDIDOS · ${filtered.length}',
                    style: AppTypography.label.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final order in filtered)
                    _QueueSelectorTile(
                      order: order,
                      selected: activeOrder?.id == order.id,
                      statusLabel:
                          widget.statusLabelBuilder?.call(order.status) ??
                          order.status.displayName,
                      onTap: () => setState(() => _selectedOrderId = order.id),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (activeOrder != null)
            StoreOrderDetailCard(
              order: activeOrder,
              isWorking: widget.workingOrderId == activeOrder.id,
              statusLabel:
                  widget.statusLabelBuilder?.call(activeOrder.status) ??
                  activeOrder.status.displayName,
              actions: widget.actionsBuilder(activeOrder),
            ),
        ],
      ],
    );
  }
}

/// Tarjeta de detalle para un pedido recibido en `STORE-04`.
class StoreOrderDetailCard extends StatelessWidget {
  final Order order;
  final bool isWorking;
  final String statusLabel;
  final List<Widget> actions;

  const StoreOrderDetailCard({
    super.key,
    required this.order,
    required this.statusLabel,
    required this.actions,
    this.isWorking = false,
  });

  @override
  Widget build(BuildContext context) {
    final tone = _toneForStatus(order.status);

    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Pedido #${order.id}', style: AppTypography.title),
              BdStatusBadge(label: statusLabel, tone: tone),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Cliente: ${order.customerId} · ${order.deliveryAddress}',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Modalidad: ${_methodLabel(order.deliveryMethod)} · Pago: ${order.paymentMethod?.displayName ?? 'Efectivo'}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: AppSpacing.md),
          for (final item in order.items) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '${item.quantity} × ${item.productName} (\$${item.frozenUnitPrice.toStringAsFixed(2)})',
                    style: AppTypography.body,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '\$${item.subtotal.toStringAsFixed(2)}',
                  style: AppTypography.bodySemibold,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppRadius.fieldBorder,
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                _BreakdownRow(
                  label: 'Productos',
                  value: '\$${order.itemsSubtotal.toStringAsFixed(2)} USD',
                ),
                const SizedBox(height: AppSpacing.xs),
                _BreakdownRow(
                  label: 'Depósitos envases',
                  value:
                      '\$${order.missingContainersFee.toStringAsFixed(2)} USD',
                ),
                const SizedBox(height: AppSpacing.xs),
                _BreakdownRow(
                  label: 'Envío',
                  value: '\$${order.deliveryFee.toStringAsFixed(2)} USD',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Divider(height: 1, color: AppColors.border),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total referencia',
                        style: AppTypography.bodySemibold,
                      ),
                    ),
                    Text(
                      '\$${order.total.toStringAsFixed(2)} USD',
                      style: AppTypography.price.copyWith(
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (order.status == OrderStatus.created &&
              order.deliveryMethod == OrderDeliveryMethod.externalDelivery) ...[
            const SizedBox(height: AppSpacing.md),
            const BdFeedbackBanner(
              tone: BdFeedbackTone.info,
              message: 'Después de aceptar: se habilita entrega externa. Nunca antes.',
            ),
          ] else if (order.status == OrderStatus.rejected &&
              (order.rejectionReason ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            BdFeedbackBanner(
              tone: BdFeedbackTone.error,
              message: 'Motivo de rechazo: ${order.rejectionReason}',
            ),
          ] else if (order.status == OrderStatus.noDriversAvailable) ...[
            const SizedBox(height: AppSpacing.md),
            const BdFeedbackBanner(
              tone: BdFeedbackTone.warning,
              message: 'Sin repartidores disponibles. El cliente puede elegir retiro o envío propio.',
            ),
          ],
          if (isWorking || actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            if (isWorking)
              const Center(child: CircularProgressIndicator())
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: actions,
              ),
          ],
        ],
      ),
    );
  }

  static BdStatusTone _toneForStatus(OrderStatus status) => switch (status) {
    OrderStatus.created => BdStatusTone.pending,
    OrderStatus.confirmed || OrderStatus.preparing => BdStatusTone.accepted,
    OrderStatus.readyForPickup ||
    OrderStatus.pickedUp ||
    OrderStatus.readyForDelivery ||
    OrderStatus.lookingForDriver ||
    OrderStatus.driverAssigned ||
    OrderStatus.inDelivery => BdStatusTone.inTransit,
    OrderStatus.delivered => BdStatusTone.delivered,
    OrderStatus.rejected => BdStatusTone.rejected,
    OrderStatus.cancelled => BdStatusTone.canceled,
    OrderStatus.noDriversAvailable => BdStatusTone.pending,
  };

  static String _methodLabel(OrderDeliveryMethod method) => switch (method) {
    OrderDeliveryMethod.pickup => 'Retiro en el local',
    OrderDeliveryMethod.storeDelivery => 'Delivery propio',
    OrderDeliveryMethod.externalDelivery => 'Repartidor externo',
  };
}

class _QueueFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _QueueFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.primarySoft,
      backgroundColor: AppColors.surface,
      labelStyle: AppTypography.label.copyWith(
        color: selected ? AppColors.primary : AppColors.textSecondary,
      ),
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.badgeBorder),
    );
  }
}

class _QueueSelectorTile extends StatelessWidget {
  final Order order;
  final bool selected;
  final String statusLabel;
  final VoidCallback onTap;

  const _QueueSelectorTile({
    required this.order,
    required this.selected,
    required this.statusLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.fieldBorder,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : Colors.transparent,
          borderRadius: AppRadius.fieldBorder,
          border: Border.all(
            color: selected ? AppColors.primaryBorder : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.circle_outlined,
              size: 14,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                '#${order.id} · ${order.customerId} · $statusLabel',
                style: selected
                    ? AppTypography.bodySemibold.copyWith(
                        color: AppColors.primary,
                      )
                    : AppTypography.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '\$${order.total.toStringAsFixed(2)}',
              style: AppTypography.label.copyWith(color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  final String label;
  final String value;

  const _BreakdownRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppTypography.helper)),
        Text(value, style: AppTypography.bodySemibold),
      ],
    );
  }
}

/// Diálogo compartido para solicitar el motivo obligatorio de rechazo.
///
/// Administra su `TextEditingController` dentro de su propio `State` para que
/// no se libere antes de finalizar la animación de cierre del diálogo.
Future<String?> showRejectOrderDialog(
  BuildContext context, {
  String cancelLabel = 'Volver',
  String confirmLabel = 'Rechazar',
  bool requireNonEmptyOnSubmit = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _RejectOrderDialog(
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      requireNonEmptyOnSubmit: requireNonEmptyOnSubmit,
    ),
  );
}

class _RejectOrderDialog extends StatefulWidget {
  final String cancelLabel;
  final String confirmLabel;
  final bool requireNonEmptyOnSubmit;

  const _RejectOrderDialog({
    required this.cancelLabel,
    required this.confirmLabel,
    required this.requireNonEmptyOnSubmit,
  });

  @override
  State<_RejectOrderDialog> createState() => _RejectOrderDialogState();
}

class _RejectOrderDialogState extends State<_RejectOrderDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rechazar pedido'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Motivo del rechazo',
          hintText: 'Indica el motivo del rechazo',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: () {
            final value = _controller.text.trim();
            if (widget.requireNonEmptyOnSubmit && value.isEmpty) return;
            Navigator.pop(context, value);
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
