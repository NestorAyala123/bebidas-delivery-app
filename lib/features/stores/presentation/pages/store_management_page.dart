import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../products/application/use_cases/save_product_use_case.dart';
import '../../../products/application/use_cases/update_product_availability_use_case.dart';
import '../../../products/domain/entities/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../application/use_cases/save_store_use_case.dart';
import '../../application/use_cases/update_store_status_use_case.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';
import '../routes/stores_routes.dart';
import 'product_editor_page.dart';
import 'store_config_page.dart';

enum _CatalogFilter { all, active, outOfStock }

/// Gestión del catálogo de productos del comercio (`STORE-02`).
class StoreManagementPage extends StatefulWidget {
  final UserSession? session;
  final StoreRepository? storeRepository;
  final ProductRepository? productRepository;
  final SaveStoreUseCase? saveStoreUseCase;
  final UpdateStoreStatusUseCase? updateStoreStatusUseCase;
  final SaveProductUseCase? saveProductUseCase;
  final UpdateProductAvailabilityUseCase? updateProductAvailabilityUseCase;

  const StoreManagementPage({
    super.key,
    this.session,
    this.storeRepository,
    this.productRepository,
    this.saveStoreUseCase,
    this.updateStoreStatusUseCase,
    this.saveProductUseCase,
    this.updateProductAvailabilityUseCase,
  });

  @override
  State<StoreManagementPage> createState() => _StoreManagementPageState();
}

class _StoreManagementPageState extends State<StoreManagementPage> {
  final _searchController = TextEditingController();

  List<Store> _stores = const [];
  List<Product> _products = const [];
  Store? _selectedStore;
  _CatalogFilter _filter = _CatalogFilter.all;
  bool _loading = true;
  bool _togglingStore = false;

  StoreRepository get _storeRepository =>
      widget.storeRepository ?? sl.get<StoreRepository>();

  ProductRepository get _productRepository =>
      widget.productRepository ?? sl.get<ProductRepository>();

  UpdateStoreStatusUseCase get _updateStoreStatus =>
      widget.updateStoreStatusUseCase ?? sl.get<UpdateStoreStatusUseCase>();

  UpdateProductAvailabilityUseCase get _updateProductAvailability =>
      widget.updateProductAvailabilityUseCase ??
      sl.get<UpdateProductAvailabilityUseCase>();

  SaveProductUseCase? get _saveProductUseCase =>
      widget.saveProductUseCase ??
      (sl.isRegistered<SaveProductUseCase>()
          ? sl.get<SaveProductUseCase>()
          : null);

  SaveStoreUseCase? get _saveStoreUseCase =>
      widget.saveStoreUseCase ??
      (sl.isRegistered<SaveStoreUseCase>() ? sl.get<SaveStoreUseCase>() : null);

  UserSession? get _session =>
      widget.session ??
      (sl.isRegistered<AuthController>()
          ? sl.get<AuthController>().session
          : null);

  @override
  void initState() {
    super.initState();
    _loadStores();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadStores() async {
    setState(() => _loading = true);
    final result = await _storeRepository.getStores();
    if (!mounted) return;

    await result.fold(
      onSuccess: (stores) async {
        final currentSessionId = _session?.userId;
        Store? nextSelected;
        if (stores.isNotEmpty) {
          if (_selectedStore != null) {
            nextSelected = stores.firstWhere(
              (s) => s.id == _selectedStore!.id,
              orElse: () => stores.first,
            );
          } else if (currentSessionId != null) {
            nextSelected = stores.firstWhere(
              (s) => s.ownerId == currentSessionId || s.id == currentSessionId,
              orElse: () => stores.first,
            );
          } else {
            nextSelected = stores.first;
          }
        }
        setState(() {
          _stores = stores;
          _selectedStore = nextSelected;
        });
        await _loadProducts();
      },
      onFailure: (failure) async {
        setState(() => _loading = false);
        _showFailure(failure);
      },
    );
  }

  Future<void> _loadProducts() async {
    final store = _selectedStore;
    if (store == null) {
      if (!mounted) return;
      setState(() {
        _products = const [];
        _loading = false;
      });
      return;
    }

    final result = await _productRepository.getProductsByStore(store.id);
    if (!mounted) return;
    result.fold(
      onSuccess: (products) => setState(() {
        _products = products;
        _loading = false;
      }),
      onFailure: (failure) {
        setState(() => _loading = false);
        _showFailure(failure);
      },
    );
  }

  Future<void> _toggleStoreStatus(bool value) async {
    final store = _selectedStore;
    if (store == null || _togglingStore) return;
    setState(() => _togglingStore = true);
    final result = await _updateStoreStatus(storeId: store.id, isOpen: value);
    if (!mounted) return;
    setState(() => _togglingStore = false);

    result.fold(
      onSuccess: (_) {
        final updatedStore = Store(
          id: store.id,
          ownerId: store.ownerId,
          name: store.name,
          description: store.description,
          address: store.address,
          phone: store.phone,
          openingHours: store.openingHours,
          latitude: store.latitude,
          longitude: store.longitude,
          imageUrl: store.imageUrl,
          isOpen: value,
          hasOwnDelivery: store.hasOwnDelivery,
          allowsExternalDelivery: store.allowsExternalDelivery,
          allowsPickup: store.allowsPickup,
        );
        setState(() {
          _selectedStore = updatedStore;
          _stores = _stores
              .map((item) => item.id == updatedStore.id ? updatedStore : item)
              .toList();
        });
        _showMessage(value ? 'Comercio abierto' : 'Comercio cerrado');
      },
      onFailure: _showFailure,
    );
  }

  Future<void> _toggleProduct(Product product, bool value) async {
    final result = await _updateProductAvailability(
      productId: product.id,
      isAvailable: value,
    );
    if (!mounted) return;
    result.fold(onSuccess: (_) => _loadProducts(), onFailure: _showFailure);
  }

  Future<void> _openConfig() async {
    final result = await Navigator.push<Store?>(
      context,
      MaterialPageRoute<Store?>(
        builder: (_) => StoreConfigPage(
          initialStore: _selectedStore,
          storeRepository: widget.storeRepository,
          saveStoreUseCase: _saveStoreUseCase,
        ),
      ),
    );
    if (!mounted) return;
    if (result != null) {
      setState(() => _selectedStore = result);
    }
    await _loadStores();
  }

  Future<void> _openProductEditor({Product? product}) async {
    final store = _selectedStore;
    if (store == null) return;

    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => ProductEditorPage(
          storeId: store.id,
          initialProduct: product,
          saveProductUseCase: _saveProductUseCase,
        ),
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      await _loadProducts();
    }
  }

  void _showFailure(Failure failure) => _showMessage(failure.message);

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<Product> get _filteredProducts {
    final query = _searchController.text.trim().toLowerCase();
    return _products.where((product) {
      if (_filter == _CatalogFilter.active && !product.isAvailable) {
        return false;
      }
      if (_filter == _CatalogFilter.outOfStock && product.isAvailable) {
        return false;
      }
      if (query.isEmpty) return true;
      return product.name.toLowerCase().contains(query) ||
          product.description.toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final activeCount = _products.where((p) => p.isAvailable).length;
    final outOfStockCount = _products.length - activeCount;
    final filtered = _filteredProducts;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'STORE-02 · BEBIDAS DELIVERY',
        title: 'Productos',
        extraActions: [
          const ChatInboxButton(),
          IconButton(
            key: const Key('store-management-config-icon'),
            tooltip: 'Configuración del comercio',
            icon: const Icon(Icons.tune_outlined, size: AppSizes.iconMd),
            onPressed: _openConfig,
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              AppSpacing.md,
              AppSpacing.screenMargin,
              AppSpacing.md,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: BdPrimaryButton(
                  key: const Key('store-add-product-button'),
                  label: 'Agregar producto',
                  icon: Icons.add,
                  onPressed: _selectedStore == null
                      ? null
                      : () => _openProductEditor(),
                ),
              ),
            ),
          ),
          if (session != null)
            RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.exploreOrCatalog,
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadStores,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: AppSpacing.screenPadding,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_selectedStore == null)
                            BdEmptyState(
                              icon: Icons.storefront_outlined,
                              title: 'Configura tu comercio',
                              message: 'Crea el perfil de tu tienda antes de agregar bebidas al catálogo.',
                              actionLabel: 'Configurar comercio',
                              onAction: _openConfig,
                            )
                          else ...[
                            _buildStoreHeader(_selectedStore!),
                            const SizedBox(height: AppSpacing.lg),
                            Text('Tu catálogo', style: AppTypography.title),
                            const SizedBox(height: AppSpacing.md),
                            BdTextField(
                              fieldKey: const Key('store-catalog-search-field'),
                              controller: _searchController,
                              label: 'Buscar producto',
                              hintText: 'Nombre o descripción',
                              prefixIcon: Icons.search,
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              children: [
                                _FilterChipButton(
                                  label: 'Todos (${_products.length})',
                                  selected: _filter == _CatalogFilter.all,
                                  onSelected: () => setState(
                                    () => _filter = _CatalogFilter.all,
                                  ),
                                ),
                                _FilterChipButton(
                                  label: 'Activos · $activeCount',
                                  selected: _filter == _CatalogFilter.active,
                                  onSelected: () => setState(
                                    () => _filter = _CatalogFilter.active,
                                  ),
                                ),
                                _FilterChipButton(
                                  label: 'Sin stock · $outOfStockCount',
                                  selected:
                                      _filter == _CatalogFilter.outOfStock,
                                  onSelected: () => setState(
                                    () => _filter = _CatalogFilter.outOfStock,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            if (filtered.isEmpty)
                              BdEmptyState(
                                icon: Icons.local_drink_outlined,
                                title: _products.isEmpty
                                    ? 'Catálogo vacío'
                                    : 'Sin coincidencias',
                                message: _products.isEmpty
                                    ? 'Agrega tu primer producto para que los clientes puedan hacer pedidos.'
                                    : 'Prueba ajustando el texto de búsqueda o el filtro.',
                                actionLabel: _products.isEmpty
                                    ? 'Agregar producto'
                                    : null,
                                onAction: _products.isEmpty
                                    ? () => _openProductEditor()
                                    : null,
                              )
                            else
                              for (final product in filtered) ...[
                                _buildProductCard(product),
                                const SizedBox(height: AppSpacing.md),
                              ],
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Editar o guardar solo cambia el catálogo. Nunca recalcula pedidos históricos.',
                              style: AppTypography.helper,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildStoreHeader(Store store) {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_stores.length > 1) ...[
            DropdownButtonFormField<Store>(
              isExpanded: true,
              initialValue: store,
              decoration: const InputDecoration(labelText: 'Comercio activo'),
              items: _stores
                  .map(
                    (item) => DropdownMenuItem<Store>(
                      value: item,
                      child: Text(item.name),
                    ),
                  )
                  .toList(),
              onChanged: (next) {
                if (next == null) return;
                setState(() => _selectedStore = next);
                _loadProducts();
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(store.name, style: AppTypography.subtitle),
                    if (store.address.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(store.address, style: AppTypography.helper),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    BdStatusBadge(
                      label: store.isOpen ? 'Abierto' : 'Cerrado',
                      tone: store.isOpen
                          ? BdStatusTone.delivered
                          : BdStatusTone.rejected,
                      compact: true,
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: store.isOpen,
                activeThumbColor: AppColors.primary,
                onChanged: _togglingStore ? null : _toggleStoreStatus,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              BdSecondaryButton(
                key: const Key('store-management-open-config'),
                label: 'Configurar comercio',
                icon: Icons.tune_outlined,
                fullWidth: false,
                onPressed: _openConfig,
              ),
              BdSecondaryButton(
                key: const Key('store-management-open-orders'),
                label: 'Pedidos recibidos',
                icon: Icons.receipt_long_outlined,
                fullWidth: false,
                onPressed: () =>
                    Navigator.pushNamed(context, StoresRoutes.orders),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(Product product) {
    final tiersCount = product.priceRules.length + product.quantityTiers.length;

    return BdCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
            ),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: product.imageUrl == null || product.imageUrl!.trim().isEmpty
                ? const Icon(
                    Icons.local_drink_outlined,
                    size: AppSizes.iconMd,
                    color: AppColors.primary,
                  )
                : Image.network(
                    product.imageUrl!,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => const Icon(
                      Icons.local_drink_outlined,
                      size: AppSizes.iconMd,
                      color: AppColors.primary,
                    ),
                  ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: AppTypography.bodySemibold,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '\$${product.basePrice.toStringAsFixed(2)} USD',
                  style: AppTypography.price.copyWith(color: AppColors.accent),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    BdStatusBadge(
                      label: product.isAvailable ? 'Disponible' : 'Sin stock',
                      tone: product.isAvailable
                          ? BdStatusTone.delivered
                          : BdStatusTone.rejected,
                      compact: true,
                    ),
                    if (product.isReturnableContainer)
                      Text(
                        '· Depósito \$${product.containerDepositPrice.toStringAsFixed(2)}',
                        style: AppTypography.helper,
                      ),
                    if (tiersCount > 0)
                      Text(
                        '· $tiersCount rango(s)',
                        style: AppTypography.helper,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        key: Key('store-edit-product-${product.id}'),
                        onPressed: () => _openProductEditor(product: product),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Editar'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                      Switch.adaptive(
                        key: Key('store-toggle-product-${product.id}'),
                        value: product.isAvailable,
                        activeThumbColor: AppColors.primary,
                        onChanged: (value) => _toggleProduct(product, value),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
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
