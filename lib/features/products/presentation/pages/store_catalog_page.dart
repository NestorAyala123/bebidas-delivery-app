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
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../cart/domain/repositories/cart_repository.dart';
import '../../../orders/presentation/pages/order_summary_page.dart';
import '../../../stores/domain/entities/store.dart';
import '../../application/use_cases/get_store_catalog_use_case.dart';
import '../../domain/entities/product.dart';
import '../../domain/repositories/product_repository.dart';
import 'product_detail_page.dart';

enum _CatalogFilter { all, availableOnly, returnable, volumeTier }

/// Pantalla `CLIENT-02`: catálogo de productos de un comercio en USD.
class StoreCatalogPage extends StatefulWidget {
  final Store store;
  final UserSession? session;
  final ProductRepository? productRepository;
  final CartRepository? cartRepository;

  const StoreCatalogPage({
    super.key,
    required this.store,
    this.session,
    this.productRepository,
    this.cartRepository,
  });

  @override
  State<StoreCatalogPage> createState() => _StoreCatalogPageState();
}

class _StoreCatalogPageState extends State<StoreCatalogPage> {
  final _searchController = TextEditingController();
  _CatalogFilter _filter = _CatalogFilter.all;
  bool _isLoading = true;
  String? _error;
  List<Product> _products = const [];
  int _cartUnits = 0;

  ProductRepository get _productRepo =>
      widget.productRepository ?? sl.get<ProductRepository>();

  CartRepository? get _cartRepo =>
      widget.cartRepository ??
      (sl.isRegistered<CartRepository>() ? sl.get<CartRepository>() : null);

  UserSession? get _session =>
      widget.session ??
      (sl.isRegistered<AuthController>()
          ? sl.get<AuthController>().session
          : null);

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final useCase = GetStoreCatalogUseCase(_productRepo);
    final result = await useCase(
      storeId: widget.store.id,
      availableOnly: false,
    );
    final cartRes = _cartRepo != null ? await _cartRepo!.getCart() : null;
    if (!mounted) return;

    switch (result) {
      case Success(:final data):
        setState(() {
          _products = data;
          _cartUnits = cartRes?.dataOrNull?.totalItemCount ?? 0;
          _isLoading = false;
        });
      case FailureResult(:final failure):
        setState(() {
          _error = failure.message;
          _isLoading = false;
        });
    }
  }

  List<Product> get _filteredProducts {
    final query = _searchController.text.trim().toLowerCase();
    return _products
        .where((product) {
          final matchesQuery =
              query.isEmpty ||
              product.name.toLowerCase().contains(query) ||
              product.description.toLowerCase().contains(query);
          if (!matchesQuery) return false;
          return switch (_filter) {
            _CatalogFilter.all => true,
            _CatalogFilter.availableOnly => product.isAvailable,
            _CatalogFilter.returnable => product.isReturnableContainer,
            _CatalogFilter.volumeTier =>
              product.quantityTiers.isNotEmpty ||
                  product.priceRules.any((rule) => rule.isActive),
          };
        })
        .toList(growable: false);
  }

  Future<void> _openProduct(Product product) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailPage(
          store: widget.store,
          product: product,
          session: _session,
          cartRepository: _cartRepo,
        ),
      ),
    );
    await _loadCatalog();
  }

  void _openCart() {
    final session = _session;
    if (session == null) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            OrderSummaryPage(session: session, cartRepository: _cartRepo),
      ),
    ).then((_) => _loadCatalog());
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredProducts;
    final session = _session;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'CLIENT-02 · BEBIDAS DELIVERY',
        title: 'Catálogo',
      ),
      bottomNavigationBar: session != null
          ? SafeArea(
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
                child: BdPrimaryButton(
                  key: const Key('catalog-view-cart-button'),
                  label: _cartUnits > 0
                      ? 'Ver carrito · $_cartUnits unidades'
                      : 'Ver carrito',
                  icon: Icons.shopping_cart_outlined,
                  onPressed: _openCart,
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadCatalog,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screenPadding,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.primarySoft,
                                  borderRadius: AppRadius.fieldBorder,
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.storefront_outlined,
                                  color: AppColors.primary,
                                  size: AppSizes.iconMd,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.store.name,
                                      style: AppTypography.title,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      widget.store.address,
                                      style: AppTypography.helper,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (widget.store.description.trim().isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              widget.store.description,
                              style: AppTypography.body,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            children: [
                              BdStatusBadge(
                                label: widget.store.isOpen
                                    ? 'Abierto'
                                    : 'Cerrado',
                                tone: widget.store.isOpen
                                    ? BdStatusTone.accepted
                                    : BdStatusTone.rejected,
                                compact: true,
                              ),
                              if (widget.store.allowsPickup)
                                const BdStatusBadge(
                                  label: 'Retiro en local',
                                  tone: BdStatusTone.neutral,
                                  icon: Icons.shopping_bag_outlined,
                                  compact: true,
                                ),
                              if (widget.store.hasOwnDelivery)
                                const BdStatusBadge(
                                  label: 'Delivery propio',
                                  tone: BdStatusTone.neutral,
                                  icon: Icons.storefront_outlined,
                                  compact: true,
                                ),
                              if (widget.store.allowsExternalDelivery)
                                const BdStatusBadge(
                                  label: 'Entrega externa',
                                  tone: BdStatusTone.neutral,
                                  icon: Icons.delivery_dining_outlined,
                                  compact: true,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (!widget.store.isOpen) ...[
                      const BdFeedbackBanner(
                        title: 'Comercio cerrado temporalmente',
                        message: 'Puedes revisar su catálogo, pero la disponibilidad de compra se valida cuando el comercio esté abierto.',
                        tone: BdFeedbackTone.warning,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    Text('Encuentra tu bebida', style: AppTypography.subtitle),
                    const SizedBox(height: AppSpacing.sm),
                    BdTextField(
                      fieldKey: const Key('catalog-search'),
                      controller: _searchController,
                      label: 'Buscar producto',
                      hintText: 'Buscar en este comercio',
                      prefixIcon: Icons.search,
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpiar búsqueda',
                              icon: const Icon(
                                Icons.close,
                                size: AppSizes.iconSm,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        _CatalogChip(
                          label: 'Todos',
                          selected: _filter == _CatalogFilter.all,
                          onTap: () =>
                              setState(() => _filter = _CatalogFilter.all),
                        ),
                        _CatalogChip(
                          label: 'Disponibles',
                          selected: _filter == _CatalogFilter.availableOnly,
                          onTap: () => setState(
                            () => _filter = _CatalogFilter.availableOnly,
                          ),
                        ),
                        _CatalogChip(
                          label: 'Retornables',
                          selected: _filter == _CatalogFilter.returnable,
                          onTap: () => setState(
                            () => _filter = _CatalogFilter.returnable,
                          ),
                        ),
                        _CatalogChip(
                          label: 'Precio por volumen',
                          selected: _filter == _CatalogFilter.volumeTier,
                          onTap: () => setState(
                            () => _filter = _CatalogFilter.volumeTier,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_isLoading)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.xxl),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      BdFeedbackBanner(
                        title: 'No se pudo cargar el catálogo',
                        message: _error!,
                        tone: BdFeedbackTone.error,
                        action: BdSecondaryButton(
                          label: 'Reintentar',
                          fullWidth: false,
                          onPressed: _loadCatalog,
                        ),
                      )
                    else if (filtered.isEmpty)
                      BdEmptyState(
                        icon: Icons.local_drink_outlined,
                        title: 'Sin productos para mostrar',
                        message: 'No hay bebidas registradas que coincidan con tu búsqueda actual.',
                      )
                    else ...[
                      for (final product in filtered)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: BdProductCard(
                            name: product.name,
                            priceText:
                                '\$${product.basePrice.toStringAsFixed(2)} USD',
                            availabilityText: product.isAvailable
                                ? 'Disponible'
                                : 'No disponible',
                            depositText: product.isReturnableContainer
                                ? '+\$${product.containerDepositPrice.toStringAsFixed(2)} USD / envase'
                                : 'Sin depósito',
                            isAvailable: product.isAvailable,
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: AppColors.textSecondary,
                            ),
                            onTap: () => _openProduct(product),
                          ),
                        ),
                      Text(
                        'Precios del catálogo en USD. Un solo comercio por carrito.',
                        style: AppTypography.helper,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CatalogChip({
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
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      labelStyle: AppTypography.label.copyWith(
        color: selected ? AppColors.primary : AppColors.textSecondary,
      ),
    );
  }
}
