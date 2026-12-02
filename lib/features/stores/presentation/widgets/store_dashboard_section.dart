import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../orders/domain/entities/order.dart';
import '../../../orders/domain/entities/order_status.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../orders/presentation/pages/store_orders_page.dart'
    as orders_page;
import '../../../products/domain/entities/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../application/use_cases/update_store_status_use_case.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';
import '../pages/store_config_page.dart';
import '../pages/store_management_page.dart';
import '../routes/stores_routes.dart';

/// Panel resumen del rol Comercio (`STORE-01`) integrado en el inicio.
///
/// Lee comercios, productos y pedidos reales desde los repositorios registrados
/// en `sl` sin alterar reglas de negocio ni inventar métricas ficticias.
class StoreDashboardSection extends StatefulWidget {
  final UserSession session;
  final StoreRepository? storeRepository;
  final ProductRepository? productRepository;
  final OrderRepository? orderRepository;
  final UpdateStoreStatusUseCase? updateStoreStatusUseCase;

  const StoreDashboardSection({
    super.key,
    required this.session,
    this.storeRepository,
    this.productRepository,
    this.orderRepository,
    this.updateStoreStatusUseCase,
  });

  @override
  State<StoreDashboardSection> createState() => _StoreDashboardSectionState();
}

class _StoreDashboardSectionState extends State<StoreDashboardSection> {
  bool _loading = true;
  bool _togglingStatus = false;
  Store? _store;
  List<Product> _products = const [];
  List<Order> _orders = const [];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  StoreRepository? get _storeRepo =>
      widget.storeRepository ??
      (sl.isRegistered<StoreRepository>() ? sl.get<StoreRepository>() : null);

  ProductRepository? get _productRepo =>
      widget.productRepository ??
      (sl.isRegistered<ProductRepository>()
          ? sl.get<ProductRepository>()
          : null);

  OrderRepository? get _orderRepo =>
      widget.orderRepository ??
      (sl.isRegistered<OrderRepository>() ? sl.get<OrderRepository>() : null);

  UpdateStoreStatusUseCase? get _updateStatusUseCase =>
      widget.updateStoreStatusUseCase ??
      (sl.isRegistered<UpdateStoreStatusUseCase>()
          ? sl.get<UpdateStoreStatusUseCase>()
          : null);

  Future<void> _loadDashboard() async {
    Store? activeStore;
    var products = const <Product>[];
    var orders = const <Order>[];

    final storeRepo = _storeRepo;
    if (storeRepo != null) {
      final storesRes = await storeRepo.getStores();
      final stores = storesRes.dataOrNull ?? const <Store>[];
      if (stores.isNotEmpty) {
        activeStore = stores.firstWhere(
          (s) =>
              s.ownerId == widget.session.userId ||
              s.id == widget.session.userId,
          orElse: () => stores.first,
        );
      }
    }

    final productRepo = _productRepo;
    if (productRepo != null && activeStore != null) {
      final prodRes = await productRepo.getProductsByStore(activeStore.id);
      products = prodRes.dataOrNull ?? const <Product>[];
    }

    final orderRepo = _orderRepo;
    if (orderRepo != null) {
      final bySession = await orderRepo.getOrdersByStore(widget.session.userId);
      final sessionOrders = bySession.dataOrNull ?? const <Order>[];
      if (sessionOrders.isNotEmpty || activeStore == null) {
        orders = sessionOrders;
      } else {
        final byStore = await orderRepo.getOrdersByStore(activeStore.id);
        orders = byStore.dataOrNull ?? const <Order>[];
      }
    }

    if (!mounted) return;
    setState(() {
      _store = activeStore;
      _products = products;
      _orders = orders;
      _loading = false;
    });
  }

  Future<void> _toggleStoreOpen(bool nextValue) async {
    final store = _store;
    final useCase = _updateStatusUseCase;
    if (store == null || useCase == null || _togglingStatus) return;

    setState(() => _togglingStatus = true);
    final res = await useCase(storeId: store.id, isOpen: nextValue);
    if (!mounted) return;
    setState(() => _togglingStatus = false);

    res.fold(
      onSuccess: (_) {
        setState(() {
          _store = Store(
            id: store.id,
            ownerId: store.ownerId,
            name: store.name,
            description: store.description,
            address: store.address,
            latitude: store.latitude,
            longitude: store.longitude,
            openingHours: store.openingHours,
            phone: store.phone,
            imageUrl: store.imageUrl,
            isOpen: nextValue,
            hasOwnDelivery: store.hasOwnDelivery,
            allowsExternalDelivery: store.allowsExternalDelivery,
            allowsPickup: store.allowsPickup,
          );
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(nextValue ? 'Comercio abierto' : 'Comercio cerrado'),
          ),
        );
      },
      onFailure: (failure) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }

  void _openCatalog() {
    if (AppRouter.routes.containsKey(StoresRoutes.management)) {
      Navigator.pushNamed(context, StoresRoutes.management).then((_) {
        if (mounted) _loadDashboard();
      });
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const StoreManagementPage()),
    ).then((_) {
      if (mounted) _loadDashboard();
    });
  }

  void _openConfig() {
    if (AppRouter.routes.containsKey(StoresRoutes.config)) {
      Navigator.pushNamed(context, StoresRoutes.config).then((_) {
        if (mounted) _loadDashboard();
      });
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StoreConfigPage(initialStore: _store),
      ),
    ).then((_) {
      if (mounted) _loadDashboard();
    });
  }

  void _openOrders() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => orders_page.StoreOrdersPage(session: widget.session),
      ),
    ).then((_) {
      if (mounted) _loadDashboard();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pendingOrders = _orders
        .where((o) => o.status == OrderStatus.created)
        .toList();
    final inProgressOrders = _orders
        .where(
          (o) =>
              o.status == OrderStatus.confirmed ||
              o.status == OrderStatus.preparing ||
              o.status == OrderStatus.readyForPickup ||
              o.status == OrderStatus.readyForDelivery ||
              o.status == OrderStatus.lookingForDriver ||
              o.status == OrderStatus.driverAssigned ||
              o.status == OrderStatus.inDelivery,
        )
        .toList();
    final deliveredOrders = _orders
        .where((o) => o.status == OrderStatus.delivered)
        .toList();
    final deliveredAmount = deliveredOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.total,
    );
    final activeProductsCount = _products.where((p) => p.isAvailable).length;
    final storeTitle = _store?.name.trim().isNotEmpty == true
        ? _store!.name
        : (widget.session.user.name.trim().isNotEmpty
              ? widget.session.user.name
              : 'Mi Comercio');
    final isOpen = _store?.isOpen ?? true;
    final attentionOrder = pendingOrders.isNotEmpty
        ? pendingOrders.first
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'STORE-01 · PANEL DEL COMERCIO',
                          style: AppTypography.label.copyWith(
                            color: AppColors.primary,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(storeTitle, style: AppTypography.title),
                        if (_store != null && _store!.address.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Text(
                              _store!.address,
                              style: AppTypography.helper,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_store != null)
                    Switch.adaptive(
                      value: isOpen,
                      activeThumbColor: AppColors.primary,
                      onChanged: _togglingStatus ? null : _toggleStoreOpen,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  BdStatusBadge(
                    label: _store == null
                        ? 'Sin tienda configurada'
                        : (isOpen ? 'Abierto' : 'Cerrado'),
                    tone: _store == null
                        ? BdStatusTone.neutral
                        : (isOpen
                              ? BdStatusTone.delivered
                              : BdStatusTone.rejected),
                    compact: true,
                  ),
                  if (_loading)
                    Text('Actualizando...', style: AppTypography.helper),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final pendingTile = _KpiCard(
              key: const Key('store-kpi-pending'),
              icon: Icons.schedule_outlined,
              value: pendingOrders.length.toString().padLeft(2, '0'),
              label: 'Pedidos pendientes',
              highlighted: pendingOrders.isNotEmpty,
            );
            final inProgressTile = _KpiCard(
              key: const Key('store-kpi-in-progress'),
              icon: Icons.inventory_2_outlined,
              value: inProgressOrders.length.toString().padLeft(2, '0'),
              label: 'En proceso',
            );

            if (constraints.maxWidth < 290) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pendingTile,
                  const SizedBox(height: AppSpacing.sm),
                  inProgressTile,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: pendingTile),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: inProgressTile),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        BdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Resumen operativo', style: AppTypography.subtitle),
              const SizedBox(height: AppSpacing.sm),
              _MetricRow(
                label: 'Pedidos completados',
                value: '${deliveredOrders.length}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _MetricRow(
                label: 'Importe entregado (USD)',
                value: '\$${deliveredAmount.toStringAsFixed(2)}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _MetricRow(
                label: 'Productos activos',
                value: '$activeProductsCount / ${_products.length}',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Necesita tu atención', style: AppTypography.subtitle),
        const SizedBox(height: AppSpacing.sm),
        BdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (attentionOrder != null) ...[
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '#${attentionOrder.id} · ${attentionOrder.customerId}',
                      style: AppTypography.bodySemibold,
                    ),
                    const BdStatusBadge(
                      label: 'Solicitud pendiente',
                      tone: BdStatusTone.pending,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${attentionOrder.items.fold<int>(0, (s, i) => s + i.quantity)} unidades · Total referencia \$${attentionOrder.total.toStringAsFixed(2)}',
                  style: AppTypography.helper,
                ),
              ] else ...[
                Text(
                  'Sin solicitudes pendientes por confirmar',
                  style: AppTypography.bodySemibold,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Revisa el listado completo para gestionar pedidos en curso o historial.',
                  style: AppTypography.helper,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              BdPrimaryButton(
                key: const Key('store-dashboard-review-orders'),
                label: 'Revisar pedidos',
                icon: Icons.receipt_long_outlined,
                onPressed: _openOrders,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final catalogBtn = BdSecondaryButton(
              key: const Key('store-dashboard-view-catalog'),
              label: 'Ver catálogo',
              icon: Icons.inventory_2_outlined,
              onPressed: _openCatalog,
            );
            final configBtn = BdSecondaryButton(
              key: const Key('store-dashboard-open-config'),
              label: 'Configuración',
              icon: Icons.tune_outlined,
              onPressed: _openConfig,
            );

            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  catalogBtn,
                  const SizedBox(height: AppSpacing.sm),
                  configBtn,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: catalogBtn),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: configBtn),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final bool highlighted;

  const _KpiCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      backgroundColor: highlighted ? AppColors.primarySoft : AppColors.surface,
      borderColor: highlighted
          ? AppColors.primary.withValues(alpha: 0.25)
          : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: AppSizes.iconMd,
            color: highlighted ? AppColors.primary : AppColors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            value,
            style: AppTypography.title.copyWith(
              fontSize: 24,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(label, style: AppTypography.helper),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  final String label;
  final String value;

  const _MetricRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppTypography.body)),
        Text(value, style: AppTypography.bodySemibold),
      ],
    );
  }
}
