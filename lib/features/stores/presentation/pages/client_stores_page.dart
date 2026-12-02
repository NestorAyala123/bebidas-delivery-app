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
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../cart/domain/repositories/cart_repository.dart';
import '../../../location/presentation/routes/location_routes.dart';
import '../../../orders/presentation/pages/order_summary_page.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../products/presentation/pages/store_catalog_page.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';
import '../widgets/client_demo_catalog_loader.dart';

enum _StoreFilter { all, openOnly, ownDelivery, pickup }

/// Pantalla de exploración de comercios para el rol Cliente (`CLIENT-01`).
class ClientStoresPage extends StatefulWidget {
  final UserSession? session;
  final StoreRepository? storeRepository;
  final ProductRepository? productRepository;
  final CartRepository? cartRepository;

  const ClientStoresPage({
    super.key,
    this.session,
    this.storeRepository,
    this.productRepository,
    this.cartRepository,
  });

  @override
  State<ClientStoresPage> createState() => _ClientStoresPageState();
}

class _ClientStoresPageState extends State<ClientStoresPage> {
  final _searchController = TextEditingController();
  _StoreFilter _filter = _StoreFilter.all;
  bool _isLoading = true;
  String? _error;
  List<Store> _stores = const [];
  int _cartCount = 0;

  StoreRepository get _storeRepo =>
      widget.storeRepository ?? sl.get<StoreRepository>();

  ProductRepository? get _productRepo =>
      widget.productRepository ??
      (sl.isRegistered<ProductRepository>()
          ? sl.get<ProductRepository>()
          : null);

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
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _storeRepo.getStores();
    final cartRes = _cartRepo != null ? await _cartRepo!.getCart() : null;
    if (!mounted) return;

    switch (result) {
      case Success(:final data):
        setState(() {
          _stores = data;
          _cartCount = cartRes?.dataOrNull?.totalItemCount ?? 0;
          _isLoading = false;
        });
      case FailureResult(:final failure):
        setState(() {
          _error = failure.message;
          _isLoading = false;
        });
    }
  }

  Future<void> _loadDemoStores() async {
    final productRepo = _productRepo;
    if (productRepo == null) return;
    await seedClientDemoStoresIfEmpty(
      storeRepository: _storeRepo,
      productRepository: productRepo,
    );
    await _loadData();
  }

  List<Store> get _filteredStores {
    final query = _searchController.text.trim().toLowerCase();
    return _stores
        .where((store) {
          final matchesQuery =
              query.isEmpty ||
              store.name.toLowerCase().contains(query) ||
              store.description.toLowerCase().contains(query) ||
              store.address.toLowerCase().contains(query);
          if (!matchesQuery) return false;
          return switch (_filter) {
            _StoreFilter.all => true,
            _StoreFilter.openOnly => store.isOpen,
            _StoreFilter.ownDelivery => store.hasOwnDelivery,
            _StoreFilter.pickup => store.allowsPickup,
          };
        })
        .toList(growable: false);
  }

  Future<void> _openStore(Store store) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StoreCatalogPage(
          store: store,
          session: _session,
          productRepository: _productRepo,
          cartRepository: _cartRepo,
        ),
      ),
    );
    await _loadData();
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
    ).then((_) => _loadData());
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final filtered = _filteredStores;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'CLIENT-01 · BEBIDAS DELIVERY',
        title: 'Comercios cercanos',
        extraActions: [
          if (session != null)
            IconButton(
              tooltip: 'Ver carrito ($_cartCount)',
              onPressed: _openCart,
              icon: Badge(
                isLabelVisible: _cartCount > 0,
                backgroundColor: AppColors.accent,
                label: Text('$_cartCount'),
                child: const Icon(
                  Icons.shopping_cart_outlined,
                  size: AppSizes.iconMd,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: session != null
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.exploreOrCatalog,
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screenPadding,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BdTextField(
                      fieldKey: const Key('client-stores-search'),
                      controller: _searchController,
                      label: 'Buscar comercios',
                      hintText: 'Buscar comercios o bebidas...',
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
                        _FilterChipButton(
                          label: 'Todos',
                          selected: _filter == _StoreFilter.all,
                          onTap: () =>
                              setState(() => _filter = _StoreFilter.all),
                        ),
                        _FilterChipButton(
                          label: 'Abiertos',
                          selected: _filter == _StoreFilter.openOnly,
                          onTap: () =>
                              setState(() => _filter = _StoreFilter.openOnly),
                        ),
                        _FilterChipButton(
                          label: 'Delivery propio',
                          selected: _filter == _StoreFilter.ownDelivery,
                          onTap: () => setState(
                            () => _filter = _StoreFilter.ownDelivery,
                          ),
                        ),
                        _FilterChipButton(
                          label: 'Retiro en local',
                          selected: _filter == _StoreFilter.pickup,
                          onTap: () =>
                              setState(() => _filter = _StoreFilter.pickup),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (AppRouter.routes.containsKey(LocationRoutes.mapa))
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: BdCard(
                          backgroundColor: AppColors.primarySoft,
                          borderColor: AppColors.primaryBorder,
                          onTap: () =>
                              Navigator.pushNamed(context, LocationRoutes.mapa),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.map_outlined,
                                color: AppColors.primary,
                                size: AppSizes.iconMd,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Explorar en mapa GPS',
                                      style: AppTypography.bodySemibold
                                          .copyWith(color: AppColors.primary),
                                    ),
                                    Text(
                                      'Visualiza comercios según tu ubicación actual.',
                                      style: AppTypography.helper,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_isLoading)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.xxl),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      BdFeedbackBanner(
                        title: 'No se pudieron cargar los comercios',
                        message: _error!,
                        tone: BdFeedbackTone.error,
                        action: BdSecondaryButton(
                          label: 'Reintentar',
                          fullWidth: false,
                          onPressed: _loadData,
                        ),
                      )
                    else if (_stores.isEmpty)
                      BdEmptyState(
                        icon: Icons.storefront_outlined,
                        title: 'Aún no hay comercios publicados',
                        message: 'Cuando los comercios publiquen su perfil y catálogo aparecerán aquí.',
                        actionLabel: _productRepo != null
                            ? 'Cargar comercios de demostración'
                            : null,
                        onAction: _productRepo != null ? _loadDemoStores : null,
                      )
                    else if (filtered.isEmpty)
                      BdEmptyState(
                        icon: Icons.search_off_outlined,
                        title: 'Sin coincidencias',
                        message: 'Prueba otro término de búsqueda o cambia el filtro seleccionado.',
                        actionLabel: 'Limpiar filtros',
                        onAction: () {
                          _searchController.clear();
                          setState(() => _filter = _StoreFilter.all);
                        },
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Comercios disponibles (${filtered.length})',
                              style: AppTypography.subtitle,
                            ),
                          ),
                          BdStatusBadge(
                            label: 'Precios en USD',
                            tone: BdStatusTone.neutral,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      for (final store in filtered)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: BdStoreCard(
                            name: store.name,
                            subtitle: store.address,
                            metaText: _storeMeta(store),
                            isOpen: store.isOpen,
                            leadingGraphic: Icon(
                              Icons.storefront_outlined,
                              size: 40,
                              color: store.isOpen
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                            onTap: () => _openStore(store),
                          ),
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

  String _storeMeta(Store store) {
    final status = store.isOpen ? 'Abierto' : 'Cerrado';
    final modes = <String>[
      if (store.allowsPickup) 'Retiro',
      if (store.hasOwnDelivery) 'Delivery propio',
      if (store.allowsExternalDelivery) 'Entrega externa',
    ];
    if (modes.isEmpty) return status;
    return '$status · ${modes.join(' · ')}';
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipButton({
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
