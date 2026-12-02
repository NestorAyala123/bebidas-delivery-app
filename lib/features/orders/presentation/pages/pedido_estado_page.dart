import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_status.dart';
import '../../domain/services/order_flow_service.dart';
import '../controllers/order_flow_controller.dart';
import '../order_flow_factory.dart';
import 'checkout_page.dart';

/// Pantalla `CLIENT-07`: seguimiento del pedido, alternativas sin repartidores
/// (RN03) y acceso al checkout de modalidad/pago.
class PedidoEstadoPage extends StatefulWidget {
  final String orderId;
  final OrderFlowController? controller;

  const PedidoEstadoPage({super.key, required this.orderId, this.controller});

  @override
  State<PedidoEstadoPage> createState() => _PedidoEstadoPageState();
}

class _PedidoEstadoPageState extends State<PedidoEstadoPage> {
  late final OrderFlowController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? buildOrderFlowController();
    _controller.addListener(_onUpdate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadOrder(widget.orderId);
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

  Order? get _order => _controller.activeOrder;

  Future<void> _openCheckout() async {
    final order = _order;
    if (order == null) return;

    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => CheckoutPage(order: order, controller: _controller),
      ),
    );

    if (changed == true) {
      await _controller.loadOrder(widget.orderId);
    }
  }

  Future<void> _advance(OrderStatus next) async {
    await _controller.advanceTo(next);
    _showFeedback();
  }

  void _showFeedback() {
    if (!mounted) return;
    final message = _controller.errorMessage ?? _controller.successMessage;
    if (message == null) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    _controller.clearMessages();
  }

  Future<void> _openNoDriversSheet() async {
    final action = await showModalBottomSheet<OrderNoDriversAction>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenMargin,
                  0,
                  AppSpacing.screenMargin,
                  AppSpacing.xs,
                ),
                child: Text(
                  'No hay repartidores disponibles',
                  style: AppTypography.title,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenMargin,
                  0,
                  AppSpacing.screenMargin,
                  AppSpacing.md,
                ),
                child: Text(
                  'RN03: elige cómo continuar con tu pedido.',
                  style: AppTypography.helper,
                ),
              ),
              for (final option in _controller.noDriverActions)
                ListTile(
                  leading: Icon(_iconFor(option), color: AppColors.primary),
                  title: Text(option.label, style: AppTypography.bodyMedium),
                  onTap: () => Navigator.pop(context, option),
                ),
            ],
          ),
        ),
      ),
    );

    if (action == null || !mounted) return;

    double? increasedFee;
    if (action == OrderNoDriversAction.increaseOffer) {
      increasedFee = await _askNewFee();
      if (increasedFee == null) return;
    }

    await _controller.resolveNoDrivers(action, increasedFee: increasedFee);
    _showFeedback();
  }

  Future<double?> _askNewFee() async {
    final order = _order;
    if (order == null) return null;
    final controller = TextEditingController(
      text: (order.deliveryFee + 1).toStringAsFixed(2),
    );

    final value = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screenMargin,
          vertical: AppSpacing.xl,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardBorder),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Aumentar tarifa', style: AppTypography.title),
                const SizedBox(height: AppSpacing.md),
                BdTextField(
                  controller: controller,
                  label: 'Nueva tarifa de envío (USD)',
                  hintText: '0.00',
                  prefixIcon: Icons.attach_money,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                BdPrimaryButton(
                  label: 'Ofertar',
                  onPressed: () => Navigator.pop(context, controller.text),
                ),
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  label: 'Cancelar',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    controller.dispose();
    return double.tryParse((value ?? '').replaceAll(',', '.'));
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CLIENT-07 · BEBIDAS DELIVERY',
        title: 'Pedido ${widget.orderId}',
      ),
      body: SafeArea(
        child: order == null
            ? Center(
                child: Padding(
                  padding: AppSpacing.screenPadding,
                  child: _controller.errorMessage != null
                      ? BdFeedbackBanner(
                          message: _controller.errorMessage!,
                          tone: BdFeedbackTone.error,
                        )
                      : const CircularProgressIndicator(),
                ),
              )
            : SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StatusHeader(order: order),
                        const SizedBox(height: AppSpacing.md),
                        BdCard(
                          child: Column(
                            children: [
                              _infoRow(
                                Icons.delivery_dining_outlined,
                                'Modalidad',
                                _modeLabel(order),
                              ),
                              const Divider(height: AppSpacing.lg),
                              _infoRow(
                                Icons.payments_outlined,
                                'Método de pago',
                                order.isPaymentRegistered
                                    ? order.paymentMethod!.label
                                    : 'Pendiente de registrar',
                              ),
                              const Divider(height: AppSpacing.lg),
                              _infoRow(
                                Icons.location_on_outlined,
                                'Dirección',
                                order.deliveryAddress,
                              ),
                              const Divider(height: AppSpacing.lg),
                              _infoRow(
                                Icons.receipt_long_outlined,
                                'Total',
                                '\$${order.total.toStringAsFixed(2)} USD '
                                    '(envío \$${order.deliveryFee.toStringAsFixed(2)} USD)',
                              ),
                              const Divider(height: AppSpacing.lg),
                              _infoRow(
                                Icons.inventory_2_outlined,
                                'Envases faltantes',
                                '\$${order.missingContainersFee.toStringAsFixed(2)} USD',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text('Seguimiento', style: AppTypography.subtitle),
                        const SizedBox(height: AppSpacing.sm),
                        if (order.status == OrderStatus.cancelled ||
                            order.status == OrderStatus.rejected)
                          BdFeedbackBanner(
                            message: order.status == OrderStatus.cancelled
                                ? 'Este pedido fue cancelado.'
                                : 'El comercio rechazó este pedido.',
                            tone: BdFeedbackTone.error,
                          )
                        else
                          BdCard(child: _Timeline(current: order.status)),
                        const SizedBox(height: AppSpacing.lg),
                        ..._actionButtons(order),
                        if (!order.status.isTerminal) ...[
                          const SizedBox(height: AppSpacing.sm),
                          BdSecondaryButton(
                            label: 'Editar modalidad y método de pago',
                            icon: Icons.tune_outlined,
                            onPressed: _openCheckout,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  List<Widget> _actionButtons(Order order) {
    final buttons = <Widget>[];

    switch (order.status) {
      case OrderStatus.created:
        buttons.add(
          BdPrimaryButton(
            onPressed: _controller.isSaving
                ? null
                : () => _advance(OrderStatus.confirmed),
            icon: Icons.verified_outlined,
            isLoading: _controller.isSaving,
            label: 'Confirmar pedido',
          ),
        );
      case OrderStatus.confirmed:
        buttons.add(
          BdPrimaryButton(
            onPressed: _controller.isSaving
                ? null
                : () => _advance(OrderStatus.lookingForDriver),
            icon: Icons.search,
            isLoading: _controller.isSaving,
            label: 'Buscar repartidor',
          ),
        );
      case OrderStatus.lookingForDriver:
        buttons.add(
          BdAccentButton(
            onPressed: _openNoDriversSheet,
            icon: Icons.help_outline,
            label: 'Ver alternativas sin repartidores',
          ),
        );
      case OrderStatus.driverAssigned:
        buttons.add(
          BdPrimaryButton(
            onPressed: _controller.isSaving
                ? null
                : () => _advance(OrderStatus.inDelivery),
            icon: Icons.local_shipping_outlined,
            isLoading: _controller.isSaving,
            label: 'Iniciar entrega',
          ),
        );
      case OrderStatus.inDelivery:
        buttons.add(
          BdPrimaryButton(
            onPressed: _controller.isSaving
                ? null
                : () => _advance(OrderStatus.delivered),
            icon: Icons.check_circle_outline,
            isLoading: _controller.isSaving,
            label: 'Marcar como entregado',
          ),
        );
      case OrderStatus.preparing:
      case OrderStatus.readyForPickup:
      case OrderStatus.pickedUp:
      case OrderStatus.readyForDelivery:
      case OrderStatus.noDriversAvailable:
      case OrderStatus.delivered:
      case OrderStatus.rejected:
      case OrderStatus.cancelled:
        break;
    }

    return buttons;
  }

  static String _modeLabel(Order order) {
    if (order.isPickup) return 'Retiro en local';
    if (order.deliveryMode.isOwnDelivery) return 'Delivery propio del comercio';
    return 'Repartidor externo';
  }

  static IconData _iconFor(OrderNoDriversAction action) => switch (action) {
    OrderNoDriversAction.wait => Icons.hourglass_empty,
    OrderNoDriversAction.increaseOffer => Icons.trending_up,
    OrderNoDriversAction.pickupAtStore => Icons.shopping_bag_outlined,
    OrderNoDriversAction.useStoreOwnDelivery => Icons.storefront_outlined,
    OrderNoDriversAction.cancelOrder => Icons.cancel_outlined,
  };

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadius.fieldBorder,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: AppSizes.iconSm, color: AppColors.primary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTypography.helper),
              const SizedBox(height: 2),
              Text(value, style: AppTypography.bodySemibold),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusHeader extends StatelessWidget {
  final Order order;

  const _StatusHeader({required this.order});

  @override
  Widget build(BuildContext context) {
    return BdCard(
      backgroundColor: AppColors.primarySoft,
      borderColor: AppColors.primaryBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_label(order.status), style: AppTypography.title),
              BdStatusBadge(
                label: order.status.displayName,
                tone: _tone(order.status),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            order.isCheckoutReady
                ? 'Checkout completo'
                : 'Falta registrar modalidad o método de pago',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }

  static BdStatusTone _tone(OrderStatus status) => switch (status) {
    OrderStatus.delivered ||
    OrderStatus.readyForPickup => BdStatusTone.delivered,
    OrderStatus.cancelled || OrderStatus.rejected => BdStatusTone.rejected,
    OrderStatus.inDelivery ||
    OrderStatus.driverAssigned => BdStatusTone.inTransit,
    OrderStatus.confirmed ||
    OrderStatus.preparing ||
    OrderStatus.pickedUp => BdStatusTone.accepted,
    _ => BdStatusTone.pending,
  };

  static String _label(OrderStatus status) => switch (status) {
    OrderStatus.created => 'Pedido creado',
    OrderStatus.confirmed => 'Confirmado por el comercio',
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
}

class _Timeline extends StatelessWidget {
  final OrderStatus current;

  const _Timeline({required this.current});

  static const _steps = [
    (OrderStatus.created, 'Pedido creado'),
    (OrderStatus.confirmed, 'Confirmado'),
    (OrderStatus.lookingForDriver, 'Buscando repartidor'),
    (OrderStatus.driverAssigned, 'Repartidor asignado'),
    (OrderStatus.inDelivery, 'En camino'),
    (OrderStatus.delivered, 'Entregado'),
  ];

  @override
  Widget build(BuildContext context) {
    final currentIndex = _steps.indexWhere((step) => step.$1 == current);

    return Column(
      children: [
        for (var i = 0; i < _steps.length; i++)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Icon(
                    i <= currentIndex
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: i <= currentIndex
                        ? AppColors.primary
                        : AppColors.textDisabled,
                    size: AppSizes.iconSm,
                  ),
                  if (i < _steps.length - 1)
                    Container(
                      width: 2,
                      height: 26,
                      color: i < currentIndex
                          ? AppColors.primary
                          : AppColors.border,
                    ),
                ],
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    _steps[i].$2,
                    style: i == currentIndex
                        ? AppTypography.bodySemibold.copyWith(
                            color: AppColors.primary,
                          )
                        : AppTypography.body.copyWith(
                            color: i <= currentIndex
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
