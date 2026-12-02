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
import '../../../../core/widgets/bd_quantity_control.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../cart/application/use_cases/add_to_cart_use_case.dart';
import '../../../cart/domain/entities/cart_item.dart';
import '../../../cart/domain/repositories/cart_repository.dart';
import '../../../orders/presentation/pages/order_summary_page.dart';
import '../../../pricing/domain/entities/quantity_pricing_tier.dart';
import '../../../stores/domain/entities/store.dart';
import '../../domain/entities/product.dart';

/// Pantalla `CLIENT-03`: detalle de producto, precios por volumen (RN04),
/// depósito retornable separado (RN05) y agregado al carrito (RN07).
class ProductDetailPage extends StatefulWidget {
  final Store store;
  final Product product;
  final UserSession? session;
  final CartRepository? cartRepository;

  const ProductDetailPage({
    super.key,
    required this.store,
    required this.product,
    this.session,
    this.cartRepository,
  });

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  int _quantity = 1;
  bool _isAdding = false;

  CartRepository get _cartRepo =>
      widget.cartRepository ?? sl.get<CartRepository>();

  UserSession? get _session =>
      widget.session ??
      (sl.isRegistered<AuthController>()
          ? sl.get<AuthController>().session
          : null);

  List<QuantityPricingTier> get _effectiveTiers {
    final merged = <QuantityPricingTier>[
      ...widget.product.quantityTiers,
      ...widget.product.priceRules
          .where((rule) => rule.isActive)
          .map(
            (rule) => QuantityPricingTier(
              minQuantity: rule.minQuantity,
              unitPrice: rule.unitPrice,
            ),
          ),
    ];
    merged.sort((a, b) => a.minQuantity.compareTo(b.minQuantity));
    return merged;
  }

  Future<void> _addToCart({bool replaceOnConflict = false}) async {
    if (!widget.product.isAvailable) return;
    setState(() => _isAdding = true);

    final useCase = AddToCartUseCase(_cartRepo);
    final item = CartItem.fromProduct(widget.product, quantity: _quantity);
    final result = await useCase(
      AddToCartInput(
        targetStoreId: widget.store.id,
        item: item,
        forceReplaceStore: replaceOnConflict,
      ),
    );

    if (!mounted) return;
    setState(() => _isAdding = false);

    switch (result) {
      case Success():
        final session = _session;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Se agregaron $_quantity unidad(es) al carrito.'),
            action: session != null
                ? SnackBarAction(
                    label: 'Ver carrito',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => OrderSummaryPage(
                            session: session,
                            cartRepository: _cartRepo,
                          ),
                        ),
                      );
                    },
                  )
                : null,
          ),
        );
      case FailureResult(:final failure):
        final isSingleStoreConflict =
            failure.code == 'RN07' ||
            failure.message.toLowerCase().contains('diferentes comercios') ||
            failure.message.toLowerCase().contains('otro comercio');
        if (!replaceOnConflict && isSingleStoreConflict) {
          final confirmed = await BdConfirmationDialog.show(
            context,
            title: 'Cambiar de comercio',
            message:
                'Tu carrito ya tiene productos de otro comercio (RN07). '
                '¿Deseas reemplazarlo con este producto de ${widget.store.name}?',
            confirmLabel: 'Reemplazar carrito',
            cancelLabel: 'Mantener actual',
            confirmTone: BdButtonTone.accent,
          );
          if (confirmed == true && mounted) {
            await _addToCart(replaceOnConflict: true);
          }
          return;
        }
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
    final unitPrice = widget.product.getUnitPriceForQuantity(_quantity);
    final hasTierDiscount = unitPrice < widget.product.basePrice;
    final drinksTotal = unitPrice * _quantity;
    final depositsTotal = widget.product.isReturnableContainer
        ? widget.product.containerDepositPrice * _quantity
        : 0.0;
    final combinedTotal = drinksTotal + depositsTotal;
    final tiers = _effectiveTiers;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'CLIENT-03 · BEBIDAS DELIVERY',
        title: 'Producto',
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.sm,
            AppSpacing.screenMargin,
            AppSpacing.md,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: BdAccentButton(
            key: const Key('product-detail-add-button'),
            label: widget.product.isAvailable
                ? 'Agregar $_quantity · \$${combinedTotal.toStringAsFixed(2)} USD'
                : 'Producto no disponible',
            icon: Icons.add_shopping_cart_outlined,
            isLoading: _isAdding,
            onPressed: widget.product.isAvailable ? () => _addToCart() : null,
          ),
        ),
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
                  Container(
                    height: 176,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadius.cardBorder,
                      border: Border.all(color: AppColors.primaryBorder),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.local_drink_outlined,
                      size: 64,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      BdStatusBadge(
                        label: widget.product.isAvailable
                            ? 'Disponible'
                            : 'No disponible',
                        tone: widget.product.isAvailable
                            ? BdStatusTone.accepted
                            : BdStatusTone.rejected,
                      ),
                      if (hasTierDiscount)
                        const BdStatusBadge(
                          label: 'Precio por volumen aplicado',
                          tone: BdStatusTone.accepted,
                          icon: Icons.local_offer_outlined,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(widget.product.name, style: AppTypography.title),
                  const SizedBox(height: AppSpacing.xs),
                  Text(widget.store.name, style: AppTypography.helper),
                  if (widget.product.description.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(widget.product.description, style: AppTypography.body),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '\$${unitPrice.toStringAsFixed(2)} USD',
                              style: AppTypography.price.copyWith(fontSize: 22),
                            ),
                            if (hasTierDiscount)
                              Text(
                                '\$${widget.product.basePrice.toStringAsFixed(2)} USD',
                                style: AppTypography.helper.copyWith(
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                          ],
                        ),
                        if (widget.product.isReturnableContainer) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Depósito por unidad: +\$${widget.product.containerDepositPrice.toStringAsFixed(2)} USD',
                            style: AppTypography.label.copyWith(
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                        const Divider(height: AppSpacing.xl),
                        Wrap(
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text('Cantidad', style: AppTypography.bodySemibold),
                            BdQuantityControl(
                              quantity: _quantity,
                              minQuantity: 1,
                              onChanged: widget.product.isAvailable
                                  ? (value) => setState(() => _quantity = value)
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          widget.product.isReturnableContainer
                              ? '$_quantity bebidas: \$${drinksTotal.toStringAsFixed(2)} USD + $_quantity depósitos: \$${depositsTotal.toStringAsFixed(2)} USD'
                              : '$_quantity unidad(es): \$${drinksTotal.toStringAsFixed(2)} USD',
                          style: AppTypography.helper,
                        ),
                      ],
                    ),
                  ),
                  if (tiers.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    BdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Precios por rango de cantidad',
                            style: AppTypography.subtitle,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              for (final tier in tiers)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _quantity >= tier.minQuantity
                                        ? AppColors.primarySoft
                                        : AppColors.surfaceMuted,
                                    borderRadius: AppRadius.fieldBorder,
                                    border: Border.all(
                                      color: _quantity >= tier.minQuantity
                                          ? AppColors.primary
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Text(
                                    '${tier.minQuantity}+ u: \$${tier.unitPrice.toStringAsFixed(2)} USD',
                                    style: AppTypography.label.copyWith(
                                      color: _quantity >= tier.minQuantity
                                          ? AppColors.primary
                                          : AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (widget.product.isReturnableContainer) ...[
                    const SizedBox(height: AppSpacing.md),
                    const BdFeedbackBanner(
                      message: 'Si tienes envases vacíos para entregar al recibir tu pedido, podrás descontarlos en el resumen del carrito (RN05).',
                      tone: BdFeedbackTone.info,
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
}
