import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../delivery/domain/entities/delivery_mode.dart';
import '../../../pricing/domain/services/delivery_fee_policy.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/payment_method.dart';
import '../controllers/order_flow_controller.dart';
import '../order_flow_factory.dart';

/// Pantalla `CLIENT-05`: selección de modalidad de entrega (RN02) y método de
/// pago (efectivo o transferencia) antes de confirmar el checkout.
class CheckoutPage extends StatefulWidget {
  final Order order;
  final OrderFlowController? controller;

  const CheckoutPage({super.key, required this.order, this.controller});

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  static const _feePolicy = DeliveryFeePolicy();

  late final OrderFlowController _controller;
  late final bool _ownsController;
  late DeliveryMode _mode;
  PaymentMethod? _paymentMethod;
  double _distanceKm = 4;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? buildOrderFlowController();
    _mode = widget.order.deliveryMode;
    _paymentMethod = widget.order.paymentMethod;
    _distanceKm = widget.order.isPickup
        ? 0
        : ((widget.order.deliveryFee - DeliveryFeePolicy.baseFee) /
                  DeliveryFeePolicy.feePerKm)
              .clamp(0, 10)
              .toDouble();

    _controller.addListener(_onUpdate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadOrder(widget.order.id);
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

  Order get _order => _controller.activeOrder ?? widget.order;

  double get _deliveryFee {
    if (_mode.isPickup) return 0;
    return _feePolicy.calculate(_distanceKm).dataOrNull ?? 0;
  }

  void _onModeChanged(DeliveryMode? value) {
    if (value == null) return;
    final fee = value.isPickup
        ? 0.0
        : (_feePolicy.calculate(_distanceKm).dataOrNull ?? 0);
    final applied = _controller.selectDeliveryMode(value, deliveryFee: fee);
    if (applied) {
      setState(() {
        _mode = value;
        if (value.isPickup) _distanceKm = 0;
      });
    }
  }

  void _onDistanceChanged(double value) {
    setState(() => _distanceKm = value);
    if (!_mode.isPickup) {
      final fee = _feePolicy.calculate(value).dataOrNull ?? 0;
      _controller.selectDeliveryMode(_mode, deliveryFee: fee);
    }
  }

  Future<void> _confirm() async {
    if (_paymentMethod == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selecciona efectivo o transferencia para continuar'),
        ),
      );
      return;
    }

    final confirmed = await _controller.confirmCheckout();
    if (!mounted) return;

    if (confirmed) {
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.error,
          content: Text(
            _controller.errorMessage ?? 'No se pudo confirmar el checkout',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = _order.itemsSubtotal;
    final total = subtotal + _deliveryFee + _order.missingContainersFee;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'CLIENT-05 · BEBIDAS DELIVERY',
        title: 'Confirmación',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pedido ${_order.id}',
                          style: AppTypography.subtitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Entrega: ${_order.deliveryAddress}',
                          style: AppTypography.helper,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Modalidad de entrega',
                          style: AppTypography.subtitle,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        RadioGroup<DeliveryMode>(
                          groupValue: _mode,
                          onChanged: _onModeChanged,
                          child: Column(
                            children: [
                              _modeTile(
                                mode: DeliveryMode.externalDriver,
                                title: 'Repartidor externo',
                                subtitle: 'Negocia la tarifa con repartidores de la app',
                                enabled: _controller.supportsExternalDriver,
                                icon: Icons.delivery_dining_outlined,
                              ),
                              _modeTile(
                                mode: DeliveryMode.ownDelivery,
                                title: 'Delivery propio del comercio',
                                subtitle: 'El comercio entrega con su propio personal',
                                enabled: _controller.supportsOwnDelivery,
                                icon: Icons.storefront_outlined,
                              ),
                              _modeTile(
                                mode: DeliveryMode.pickupAtStore,
                                title: 'Retiro en local',
                                subtitle: 'Sin costo de envío',
                                enabled: _controller.supportsPickup,
                                icon: Icons.shopping_bag_outlined,
                              ),
                            ],
                          ),
                        ),
                        if (!_mode.isPickup) ...[
                          const Divider(height: AppSpacing.xl),
                          Text(
                            'Distancia estimada: ${_distanceKm.toStringAsFixed(1)} km',
                            style: AppTypography.bodySemibold,
                          ),
                          Slider(
                            value: _distanceKm,
                            min: 0,
                            max: 10,
                            divisions: 20,
                            label: '${_distanceKm.toStringAsFixed(1)} km',
                            onChanged: _onDistanceChanged,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Método de pago', style: AppTypography.subtitle),
                        const SizedBox(height: AppSpacing.sm),
                        RadioGroup<PaymentMethod>(
                          groupValue: _paymentMethod,
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() => _paymentMethod = value);
                            _controller.registerPayment(value);
                          },
                          child: Column(
                            children: [
                              for (final method in PaymentMethod.values)
                                RadioListTile<PaymentMethod>(
                                  contentPadding: EdgeInsets.zero,
                                  value: method,
                                  title: Text(
                                    method.label,
                                    style: AppTypography.bodySemibold,
                                  ),
                                  subtitle: Text(
                                    method.description,
                                    style: AppTypography.helper,
                                  ),
                                  secondary: Icon(
                                    method.isCash
                                        ? Icons.payments_outlined
                                        : Icons.account_balance_outlined,
                                    color: AppColors.primary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      children: [
                        _row('Productos', subtotal),
                        _row('Envío', _deliveryFee),
                        if (_order.missingContainersFee > 0)
                          _row(
                            'Envases faltantes',
                            _order.missingContainersFee,
                          ),
                        const Divider(height: AppSpacing.lg),
                        _row('Total', total, bold: true),
                      ],
                    ),
                  ),
                  if (_controller.errorMessage != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    BdFeedbackBanner(
                      message: _controller.errorMessage!,
                      tone: BdFeedbackTone.error,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  const BdFeedbackBanner(
                    message: 'RN02: la modalidad elegida se valida contra las capacidades del comercio. El pago queda registrado antes de buscar repartidor.',
                    tone: BdFeedbackTone.info,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  BdPrimaryButton(
                    label: _controller.isSaving
                        ? 'Confirmando...'
                        : 'Confirmar checkout',
                    icon: Icons.check_circle_outline,
                    isLoading: _controller.isSaving,
                    onPressed: _confirm,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeTile({
    required DeliveryMode mode,
    required String title,
    required String subtitle,
    required bool enabled,
    required IconData icon,
  }) {
    return RadioListTile<DeliveryMode>(
      contentPadding: EdgeInsets.zero,
      value: mode,
      enabled: enabled,
      title: Text(title, style: AppTypography.bodySemibold),
      subtitle: Text(
        enabled ? subtitle : '$subtitle (no disponible en este comercio)',
        style: AppTypography.helper,
      ),
      secondary: Icon(
        icon,
        color: enabled ? AppColors.primary : AppColors.textDisabled,
      ),
    );
  }

  Widget _row(String label, double amount, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: bold ? AppTypography.subtitle : AppTypography.body,
            ),
          ),
          Text(
            '\$${amount.toStringAsFixed(2)} USD',
            style: bold
                ? AppTypography.price.copyWith(fontSize: 18)
                : AppTypography.bodySemibold,
          ),
        ],
      ),
    );
  }
}
