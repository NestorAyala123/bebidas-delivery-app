import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../orders/domain/entities/order.dart';
import '../../../orders/domain/entities/order_status.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../orders/presentation/widgets/store_order_detail_card.dart';
import '../../../payments/presentation/routes/payments_routes.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';

/// Gestión de pedidos recibidos desde el módulo de comercios (`STORE-04`).
class StoreOrdersPage extends StatefulWidget {
  final UserSession? session;
  final StoreRepository? storeRepository;
  final OrderRepository? orderRepository;

  const StoreOrdersPage({
    super.key,
    this.session,
    this.storeRepository,
    this.orderRepository,
  });

  @override
  State<StoreOrdersPage> createState() => _StoreOrdersPageState();
}

class _StoreOrdersPageState extends State<StoreOrdersPage> {
  List<Store> _stores = const [];
  List<Order> _orders = const [];
  Store? _selectedStore;
  bool _loading = true;
  String? _workingOrderId;

  StoreRepository get _storeRepository =>
      widget.storeRepository ?? sl.get<StoreRepository>();

  OrderRepository get _orderRepository =>
      widget.orderRepository ?? sl.get<OrderRepository>();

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

  Future<void> _loadStores() async {
    final result = await _storeRepository.getStores();
    if (!mounted) return;

    result.fold(
      onSuccess: (stores) {
        final sessionId = _session?.userId;
        Store? nextSelected;
        if (stores.isNotEmpty) {
          if (_selectedStore != null) {
            nextSelected = stores.firstWhere(
              (s) => s.id == _selectedStore!.id,
              orElse: () => stores.first,
            );
          } else if (sessionId != null) {
            nextSelected = stores.firstWhere(
              (s) => s.ownerId == sessionId || s.id == sessionId,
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
        _loadOrders();
      },
      onFailure: (failure) {
        setState(() => _loading = false);
        _showFailure(failure);
      },
    );
  }

  Future<void> _loadOrders() async {
    final store = _selectedStore;
    if (store == null) {
      if (!mounted) return;
      setState(() {
        _orders = const [];
        _loading = false;
      });
      return;
    }

    setState(() => _loading = true);
    final result = await _orderRepository.getOrdersByStore(store.id);
    if (!mounted) return;

    result.fold(
      onSuccess: (orders) {
        setState(() {
          _orders = orders;
          _loading = false;
        });
      },
      onFailure: (failure) {
        setState(() => _loading = false);
        _showFailure(failure);
      },
    );
  }

  Future<void> _confirmOrder(Order order) async {
    final store = _selectedStore;
    if (store == null) return;
    setState(() => _workingOrderId = order.id);

    final result = await _orderRepository.confirmOrder(
      orderId: order.id,
      storeId: store.id,
    );
    if (!mounted) return;
    setState(() => _workingOrderId = null);

    result.fold(
      onSuccess: (_) {
        _showMessage('Pedido confirmado');
        _loadOrders();
      },
      onFailure: _showFailure,
    );
  }

  Future<void> _rejectOrder(Order order) async {
    final store = _selectedStore;
    if (store == null) return;

    final reason = await showRejectOrderDialog(
      context,
      cancelLabel: 'Cancelar',
      confirmLabel: 'Rechazar pedido',
      requireNonEmptyOnSubmit: true,
    );

    if (reason == null || !mounted) return;
    setState(() => _workingOrderId = order.id);

    final result = await _orderRepository.rejectOrder(
      orderId: order.id,
      storeId: store.id,
      reason: reason,
    );
    if (!mounted) return;
    setState(() => _workingOrderId = null);

    result.fold(
      onSuccess: (_) {
        _showMessage('Pedido rechazado');
        _loadOrders();
      },
      onFailure: _showFailure,
    );
  }

  void _showFailure(Failure failure) => _showMessage(failure.message);

  Future<void> _openPayment(Order order) {
    final session = _session;
    if (session == null) return Future.value();
    return PaymentsRoutes.openStorePayment(
      context,
      orderId: order.id,
      identity: IdentityContract.fromUser(session.user),
      orderStoreId: order.storeId,
      authorizedStoreId: _selectedStore?.id,
      orderTotal: order.total,
      expectedMethod: order.paymentMethod,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'STORE-04 · BEBIDAS DELIVERY',
        title: 'Pedidos recibidos',
        extraActions: [
          const ChatInboxButton(),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _loading ? null : _loadOrders,
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
          ),
        ],
      ),
      bottomNavigationBar: session != null
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.ordersOrOffers,
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadOrders,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screenPadding,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_stores.isNotEmpty) ...[
                      BdCard(
                        child: DropdownButtonFormField<Store>(
                          isExpanded: true,
                          initialValue: _selectedStore,
                          decoration: const InputDecoration(
                            labelText: 'Comercio',
                          ),
                          items: _stores
                              .map(
                                (store) => DropdownMenuItem<Store>(
                                  value: store,
                                  child: Text(store.name),
                                ),
                              )
                              .toList(),
                          onChanged: (store) {
                            setState(() => _selectedStore = store);
                            _loadOrders();
                          },
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.xl),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_orders.isEmpty)
                      const BdEmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'No hay pedidos para este comercio.',
                        message: 'Cuando lleguen nuevos pedidos, podrás aceptarlos o rechazarlos desde aquí.',
                      )
                    else
                      StoreOrdersQueueView(
                        orders: _orders,
                        workingOrderId: _workingOrderId,
                        statusLabelBuilder: _statusLabel,
                        actionsBuilder: (order) {
                          if (order.status == OrderStatus.created) {
                            return [
                              BdPrimaryButton(
                                label: 'Aceptar pedido',
                                icon: Icons.check_outlined,
                                fullWidth: false,
                                onPressed: () => _confirmOrder(order),
                              ),
                              BdSecondaryButton(
                                label: 'Rechazar',
                                icon: Icons.close_outlined,
                                foregroundColor: AppColors.error,
                                fullWidth: false,
                                onPressed: () => _rejectOrder(order),
                              ),
                            ];
                          }
                          if (order.status != OrderStatus.rejected &&
                              order.status != OrderStatus.cancelled &&
                              _session != null) {
                            return [
                              BdSecondaryButton(
                                key: Key('stores-manage-payment-${order.id}'),
                                label: 'Gestionar pago',
                                icon: Icons.payments_outlined,
                                fullWidth: false,
                                onPressed: () => _openPayment(order),
                              ),
                            ];
                          }
                          return const [];
                        },
                      ),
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

  String _statusLabel(OrderStatus status) => switch (status) {
    OrderStatus.created => 'Pendiente',
    OrderStatus.confirmed => 'Confirmado',
    OrderStatus.rejected => 'Rechazado',
    OrderStatus.preparing => 'En preparación',
    OrderStatus.readyForPickup => 'Listo para retirar',
    OrderStatus.pickedUp => 'Retirado',
    OrderStatus.readyForDelivery => 'Listo para entrega',
    OrderStatus.lookingForDriver => 'Buscando repartidor',
    OrderStatus.noDriversAvailable => 'Sin repartidores disponibles',
    OrderStatus.driverAssigned => 'Repartidor asignado',
    OrderStatus.inDelivery => 'En entrega',
    OrderStatus.delivered => 'Entregado',
    OrderStatus.cancelled => 'Cancelado',
  };
}
