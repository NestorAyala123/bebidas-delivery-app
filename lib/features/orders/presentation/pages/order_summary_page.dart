import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/result/result.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_quantity_control.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../cart/application/use_cases/clear_cart_use_case.dart';
import '../../../cart/domain/entities/cart.dart';
import '../../../cart/domain/entities/cart_calculation.dart';
import '../../../cart/domain/entities/cart_item.dart';
import '../../../cart/domain/repositories/cart_repository.dart';
import '../../../location/domain/entities/delivery_destination.dart';
import '../../../location/presentation/routes/location_routes.dart';
import '../../../pricing/domain/entities/quantity_pricing_tier.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../stores/presentation/pages/client_stores_page.dart';
import '../../application/use_cases/create_order_use_case.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_payment_method.dart';
import 'orders_history_page.dart';
import 'pedido_estado_page.dart';

/// Pantalla `CLIENT-04` y `CLIENT-06`: carrito, precios por rango (RN04),
/// deducción por envases retornables (RN05) y envío de solicitud pendiente.
class OrderSummaryPage extends StatefulWidget {
  final UserSession session;
  final CreateOrderUseCase? createOrderUseCase;
  final CartRepository? cartRepository;

  const OrderSummaryPage({
    super.key,
    required this.session,
    this.createOrderUseCase,
    this.cartRepository,
  });

  @override
  State<OrderSummaryPage> createState() => _OrderSummaryPageState();
}

class _OrderSummaryPageState extends State<OrderSummaryPage> {
  final _addressController = TextEditingController(
    text: 'Av. 4 de Noviembre y Calle 115, Manta',
  );
  int _returnedContainers = 0;
  bool _isLoading = false;
  Cart _cart = const Cart();
  OrderDeliveryMethod _deliveryMethod = OrderDeliveryMethod.externalDelivery;
  OrderPaymentMethod _paymentMethod = OrderPaymentMethod.cash;

  /// Distancia en km para el cálculo de tarifa (DeliveryFeePolicy).
  /// El usuario la ajusta con un slider idéntico al de CheckoutPage.
  /// Valor inicial: 4 km (tarifa referencial de $3.50).
  // ignore: prefer_final_fields
  double _deliveryDistanceKm = 4.0;

  CartRepository get _cartRepo =>
      widget.cartRepository ??
      (sl.isRegistered<CartRepository>()
          ? sl.get<CartRepository>()
          : throw Exception('CartRepository no registrado'));

  CreateOrderUseCase get _createOrderUseCase =>
      widget.createOrderUseCase ??
      (sl.isRegistered<CreateOrderUseCase>()
          ? sl.get<CreateOrderUseCase>()
          : throw Exception('CreateOrderUseCase no registrado'));

  @override
  void initState() {
    super.initState();
    _loadCart();
  }

  @override
  void dispose() {
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _loadCart() async {
    final res = await _cartRepo.getCart();
    final cart = res.dataOrNull;
    if (cart != null && mounted) {
      setState(() {
        _cart = cart;
        if (_returnedContainers > _cart.totalReturnableContainers) {
          _returnedContainers = _cart.totalReturnableContainers;
        }
      });
    }
  }

  Future<void> _updateItemQuantity(String productId, int newQuantity) async {
    final updatedCart = _cart.updateQuantity(productId, newQuantity);
    await _cartRepo.saveCart(updatedCart);
    await _loadCart();
  }

  Future<void> _pickAddressFromMap() async {
    if (!AppRouter.routes.containsKey(LocationRoutes.seleccionarDestino)) {
      return;
    }
    final selected = await Navigator.pushNamed(
      context,
      LocationRoutes.seleccionarDestino,
    );
    if (!mounted) return;
    if (selected is DeliveryDestination) {
      setState(() {
        _addressController.text = selected.address;
      });
    }
  }

  Future<void> _loadDemoProducts() async {
    const beerItem = CartItem(
      productId: 'prod-cerveza-especial',
      productName: 'Cerveza Club Premium 330ml (Retornable)',
      unitPrice: 3.00,
      basePrice: 3.00,
      quantity: 6,
      isReturnable: true,
      containerDeposit: 0.50,
      quantityTiers: [
        QuantityPricingTier(minQuantity: 6, unitPrice: 2.40),
        QuantityPricingTier(minQuantity: 12, unitPrice: 2.10),
      ],
    );

    const waterItem = CartItem(
      productId: 'prod-agua-mineral',
      productName: 'Agua con Gas Manantial 500ml',
      unitPrice: 1.00,
      basePrice: 1.00,
      quantity: 2,
      isReturnable: false,
      containerDeposit: 0.0,
    );

    var newCart = const Cart();
    newCart = newCart.addItem(
      targetStoreId: 'store-licorera-central',
      item: beerItem,
    );
    newCart = newCart.addItem(
      targetStoreId: 'store-licorera-central',
      item: waterItem,
    );

    await _cartRepo.saveCart(newCart);
    await _loadCart();
  }

  Future<void> _submitOrder() async {
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Por favor ingresa una dirección de entrega válida.'),
        ),
      );
      return;
    }

    if (_cart.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('El carrito está vacío.')));
      return;
    }

    setState(() => _isLoading = true);

    final input = CreateOrderInput.fromCart(
      customerId: widget.session.userId,
      deliveryAddress: address,
      cart: _cart,
      deliveryMethod: _deliveryMethod,
      paymentMethod: _paymentMethod,
      returnedContainers: _returnedContainers,
      deliveryDistanceKm: _deliveryMethod == OrderDeliveryMethod.pickup
          ? 0.0
          : _deliveryDistanceKm,
    );

    final result = await _createOrderUseCase(input);

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success(:final data):
        if (sl.isRegistered<ClearCartUseCase>()) {
          await sl.get<ClearCartUseCase>()();
        } else {
          await _cartRepo.clearCart();
        }
        await _loadCart();

        if (!mounted) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.screenMargin,
              vertical: AppSpacing.xl,
            ),
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadius.cardBorder,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.screenMargin),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: AppRadius.cardBorder,
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.mark_email_read_outlined,
                          color: AppColors.primary,
                          size: 32,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      '¡Pedido Creado!',
                      style: AppTypography.title,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'ID del Pedido: ${data.id}',
                      style: AppTypography.bodySemibold,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text('Estado:', style: AppTypography.helper),
                        BdStatusBadge(
                          label: data.status.displayName,
                          tone: BdStatusTone.pending,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    BdCard(
                      backgroundColor: AppColors.surfaceMuted,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Importe total congelado: \$${data.total.toStringAsFixed(2)}',
                            style: AppTypography.bodySemibold,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Tu pedido está en estado PENDIENTE, esperando confirmación del comercio.',
                            style: AppTypography.helper,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    BdPrimaryButton(
                      label: 'Ver en Historial',
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                OrdersHistoryPage(session: widget.session),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    BdSecondaryButton(
                      label: 'Seguir pedido',
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => PedidoEstadoPage(orderId: data.id),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      case FailureResult(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text(failure.message),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final calculation = _cart.calculateTotals(
      returnedContainers: _returnedContainers,
    );
    final canExploreStores = sl.isRegistered<StoreRepository>();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CLIENT-04 · BEBIDAS DELIVERY',
        title: 'Carrito y resumen',
        extraActions: [
          IconButton(
            tooltip: 'Historial de Pedidos',
            icon: const Icon(Icons.history, size: AppSizes.iconMd),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => OrdersHistoryPage(session: widget.session),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: _cart.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: AppSpacing.screenPadding,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BdEmptyState(
                          icon: Icons.shopping_cart_outlined,
                          title: 'Tu carrito está vacío',
                          message: 'Agrega productos con precios por rango y envases retornables para comprobar el flujo.',
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        BdAccentButton(
                          label: 'Cargar Artículos de Demostración',
                          icon: Icons.add_shopping_cart,
                          onPressed: _loadDemoProducts,
                        ),
                        if (canExploreStores) ...[
                          const SizedBox(height: AppSpacing.sm),
                          BdSecondaryButton(
                            label: 'Explorar comercios',
                            icon: Icons.storefront_outlined,
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      ClientStoresPage(session: widget.session),
                                ),
                              ).then((_) => _loadCart());
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            : SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BdCard(
                          backgroundColor: AppColors.primarySoft,
                          borderColor: AppColors.primaryBorder,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  'Comercio: ${_cart.storeId}',
                                  style: AppTypography.bodySemibold.copyWith(
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              BdStatusBadge(
                                label: '${_cart.totalItemCount} ítems',
                                tone: BdStatusTone.accepted,
                                compact: true,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          'Artículos en tu Pedido (Precios por Rango)',
                          style: AppTypography.subtitle,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ..._cart.items.map(_buildCartItemCard),
                        if (_cart.totalReturnableContainers > 0) ...[
                          const SizedBox(height: AppSpacing.md),
                          _buildReturnableContainersCard(calculation),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        BdCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Entrega y pago',
                                style: AppTypography.subtitle,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              DropdownButtonFormField<OrderDeliveryMethod>(
                                initialValue: _deliveryMethod,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Modalidad de entrega',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: OrderDeliveryMethod.pickup,
                                    child: Text(
                                      'Retiro en el local',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: OrderDeliveryMethod.storeDelivery,
                                    child: Text(
                                      'Delivery propio del comercio',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: OrderDeliveryMethod.externalDelivery,
                                    child: Text(
                                      'Repartidor externo',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                onChanged: _isLoading
                                    ? null
                                    : (method) {
                                        if (method != null) {
                                          setState(
                                            () => _deliveryMethod = method,
                                          );
                                        }
                                      },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              DropdownButtonFormField<OrderPaymentMethod>(
                                initialValue: _paymentMethod,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Método de pago',
                                ),
                                items: OrderPaymentMethod.values
                                    .map(
                                      (method) => DropdownMenuItem(
                                        value: method,
                                        child: Text(
                                          method.displayName,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: _isLoading
                                    ? null
                                    : (method) {
                                        if (method != null) {
                                          setState(
                                            () => _paymentMethod = method,
                                          );
                                        }
                                      },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                controller: _addressController,
                                label: 'Dirección de Entrega',
                                hintText: 'Ingresa calle y número',
                                prefixIcon: Icons.location_on_outlined,
                              ),
                              if (AppRouter.routes.containsKey(
                                LocationRoutes.seleccionarDestino,
                              )) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    icon: const Icon(
                                      Icons.map_outlined,
                                      size: AppSizes.iconSm,
                                    ),
                                    label: const Text('Seleccionar en mapa'),
                                    onPressed: _pickAddressFromMap,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _buildTotalsCard(calculation),
                        const SizedBox(height: AppSpacing.lg),
                        BdPrimaryButton(
                          label: 'Confirmar Pedido (Crear como Pendiente)',
                          icon: Icons.check_circle_outline,
                          isLoading: _isLoading,
                          onPressed: _submitOrder,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildCartItemCard(CartItem item) {
    return BdCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.fieldBorder,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.local_drink_outlined,
                  color: AppColors.primary,
                  size: AppSizes.iconSm,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.productName, style: AppTypography.bodySemibold),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (item.hasTierDiscount)
                          Text(
                            '\$${item.basePrice.toStringAsFixed(2)}',
                            style: AppTypography.helper.copyWith(
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        Text(
                          '\$${item.unitPrice.toStringAsFixed(2)} c/u',
                          style: AppTypography.label.copyWith(
                            color: item.hasTierDiscount
                                ? AppColors.primary
                                : AppColors.textPrimary,
                          ),
                        ),
                        if (item.hasTierDiscount)
                          const BdStatusBadge(
                            label: 'Precio por Rango',
                            tone: BdStatusTone.accepted,
                            compact: true,
                          ),
                      ],
                    ),
                    if (item.isReturnable) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Envase retornable (Depósito: \$${item.containerDeposit.toStringAsFixed(2)} c/u)',
                        style: AppTypography.helper,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                '\$${item.subtotal.toStringAsFixed(2)}',
                style: AppTypography.priceSmall.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const Divider(height: AppSpacing.lg),
          Align(
            alignment: Alignment.centerRight,
            child: BdQuantityControl(
              quantity: item.quantity,
              minQuantity: 0,
              onChanged: (value) => _updateItemQuantity(item.productId, value),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReturnableContainersCard(CartCalculation calculation) {
    return BdCard(
      backgroundColor: AppColors.accentSoft,
      borderColor: AppColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.recycling_outlined, color: AppColors.accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Envases Retornables (RN05)',
                  style: AppTypography.bodySemibold.copyWith(
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Total de envases requeridos por tu pedido: ${_cart.totalReturnableContainers}',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'Envases vacíos que entregas al recibir:',
                style: AppTypography.label,
              ),
              BdQuantityControl(
                quantity: _returnedContainers,
                minQuantity: 0,
                maxQuantity: _cart.totalReturnableContainers,
                onChanged: (value) =>
                    setState(() => _returnedContainers = value),
              ),
            ],
          ),
          const Divider(height: AppSpacing.xl),
          _SummaryPairRow(
            label: 'Envases faltantes a cobrar:',
            value: '${calculation.missingContainers} envase(s)',
            valueColor: AppColors.accent,
          ),
          const SizedBox(height: AppSpacing.xs),
          _SummaryPairRow(
            label: 'Cargo por envases faltantes:',
            value: '\$${calculation.missingContainersFee.toStringAsFixed(2)}',
            valueColor: AppColors.accent,
          ),
        ],
      ),
    );
  }

  Widget _buildTotalsCard(CartCalculation calculation) {
    return BdCard(
      child: Column(
        children: [
          _SummaryPairRow(
            label: 'Subtotal productos:',
            value: '\$${calculation.itemsSubtotal.toStringAsFixed(2)}',
          ),
          if (calculation.missingContainersFee > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            _SummaryPairRow(
              label: 'Garantía envases faltantes:',
              value:
                  '+\$${calculation.missingContainersFee.toStringAsFixed(2)}',
              valueColor: AppColors.accent,
            ),
          ],
          const Divider(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total (Precio Congelado):',
                  style: AppTypography.subtitle,
                ),
              ),
              Text(
                '\$${calculation.total.toStringAsFixed(2)}',
                style: AppTypography.price.copyWith(fontSize: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryPairRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _SummaryPairRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppTypography.body)),
        const SizedBox(width: AppSpacing.sm),
        Text(
          value,
          style: AppTypography.bodySemibold.copyWith(
            color: valueColor ?? AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
