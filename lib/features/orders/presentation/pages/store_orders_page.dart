import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../delivery/presentation/routes/delivery_routes.dart';
import '../../../payments/presentation/routes/payments_routes.dart';
import '../../../stores/domain/entities/store.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../application/use_cases/confirm_order_use_case.dart';
import '../../application/use_cases/get_store_orders_use_case.dart';
import '../../application/use_cases/reject_order_use_case.dart';
import '../../application/use_cases/update_order_status_use_case.dart';
import '../../domain/entities/order.dart';
import '../../domain/entities/order_delivery_method.dart';
import '../../domain/entities/order_status.dart';
import '../widgets/store_order_detail_card.dart';

/// Gestión de pedidos recibidos por el comercio (`STORE-04`).
class StoreOrdersPage extends StatefulWidget {
  final UserSession session;
  final GetStoreOrdersUseCase? getStoreOrdersUseCase;
  final ConfirmOrderUseCase? confirmOrderUseCase;
  final RejectOrderUseCase? rejectOrderUseCase;
  final UpdateOrderStatusUseCase? updateOrderStatusUseCase;

  const StoreOrdersPage({
    super.key,
    required this.session,
    this.getStoreOrdersUseCase,
    this.confirmOrderUseCase,
    this.rejectOrderUseCase,
    this.updateOrderStatusUseCase,
  });

  @override
  State<StoreOrdersPage> createState() => _StoreOrdersPageState();
}

class _StoreOrdersPageState extends State<StoreOrdersPage> {
  bool _loading = true;
  List<Order> _orders = const [];
  String? _error;
  String? _workingOrderId;

  GetStoreOrdersUseCase get _getOrders =>
      widget.getStoreOrdersUseCase ?? sl.get<GetStoreOrdersUseCase>();
  ConfirmOrderUseCase get _confirmOrder =>
      widget.confirmOrderUseCase ?? sl.get<ConfirmOrderUseCase>();
  RejectOrderUseCase get _rejectOrder =>
      widget.rejectOrderUseCase ?? sl.get<RejectOrderUseCase>();
  UpdateOrderStatusUseCase get _updateStatus =>
      widget.updateOrderStatusUseCase ?? sl.get<UpdateOrderStatusUseCase>();

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  Future<void> _loadOrders() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    var result = await _getOrders(widget.session.userId);
    if (!mounted) return;

    // En sesión demo de comercio (`seed-store`), los pedidos semilla pertenecen
    // al comercio activo en StoreRepository (p. ej. `store-001`). Si no hay
    // override de prueba y la búsqueda por sesión viene vacía, consultamos
    // también el comercio registrado para mostrar pedidos reales en vivo.
    if (widget.getStoreOrdersUseCase == null &&
        result is Success<List<Order>, Failure> &&
        result.data.isEmpty &&
        sl.isRegistered<StoreRepository>()) {
      final storesRes = await sl.get<StoreRepository>().getStores();
      final stores = storesRes.dataOrNull ?? const <Store>[];
      if (stores.isNotEmpty) {
        final store = stores.firstWhere(
          (s) =>
              s.ownerId == widget.session.userId ||
              s.id == widget.session.userId,
          orElse: () => stores.first,
        );
        if (store.id != widget.session.userId) {
          result = await _getOrders(store.id);
        }
      }
      if (!mounted) return;
    }

    switch (result) {
      case Success(:final data):
        setState(() {
          _orders = data;
          _loading = false;
        });
      case FailureResult(:final failure):
        setState(() {
          _error = failure.message;
          _loading = false;
        });
    }
  }

  String _storeIdFor(Order order) => widget.getStoreOrdersUseCase == null
      ? order.storeId
      : widget.session.userId;

  Future<void> _reject(Order order) async {
    final reason = await showRejectOrderDialog(context);
    if (reason == null || !mounted) return;
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Indica el motivo del rechazo.')),
      );
      return;
    }

    await _runAction(
      order.id,
      () => _rejectOrder(
        RejectOrderInput(
          orderId: order.id,
          storeId: _storeIdFor(order),
          reason: reason,
        ),
      ),
    );
  }

  Future<void> _confirm(Order order) => _runAction(
    order.id,
    () => _confirmOrder(
      ConfirmOrderInput(orderId: order.id, storeId: _storeIdFor(order)),
    ),
  );

  Future<void> _advance(Order order, OrderStatus status) => _runAction(
    order.id,
    () => _updateStatus(
      UpdateOrderStatusInput(
        orderId: order.id,
        storeId: _storeIdFor(order),
        status: status,
      ),
    ),
  );

  Future<void> _openPayment(Order order) {
    return PaymentsRoutes.openStorePayment(
      context,
      orderId: order.id,
      identity: IdentityContract.fromUser(widget.session.user),
      orderStoreId: order.storeId,
      orderTotal: order.total,
      expectedMethod: order.paymentMethod,
    );
  }

  Future<void> _runAction(
    String orderId,
    Future<Result<Order, Failure>> Function() action,
  ) async {
    setState(() => _workingOrderId = orderId);
    final result = await action();
    if (!mounted) return;
    setState(() => _workingOrderId = null);
    switch (result) {
      case Success():
        await _loadOrders();
      case FailureResult(:final failure):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.session.user.isStore) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        appBar: BdTopBar(
          eyebrow: 'STORE-04 · BEBIDAS DELIVERY',
          title: 'Pedidos recibidos',
        ),
        body: Center(child: Text('Esta pantalla es solo para comercios.')),
      );
    }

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
      bottomNavigationBar: RoleBottomBar(
        session: widget.session,
        currentTab: RoleNavTab.ordersOrOffers,
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: AppSpacing.screenPadding,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: BdFeedbackBanner(
                      tone: BdFeedbackTone.error,
                      message: _error!,
                      action: BdPrimaryButton(
                        label: 'Reintentar',
                        fullWidth: false,
                        onPressed: _loadOrders,
                      ),
                    ),
                  ),
                ),
              )
            : _orders.isEmpty
            ? const BdEmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'No hay pedidos para este comercio.',
                message: 'Cuando un cliente confirme un pedido, aparecerá aquí para que puedas aceptarlo o rechazarlo.',
              )
            : RefreshIndicator(
                onRefresh: _loadOrders,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: AppSpacing.screenPadding,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: StoreOrdersQueueView(
                        orders: _orders,
                        workingOrderId: _workingOrderId,
                        actionsBuilder: _actions,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  List<Widget> _actions(Order order) {
    final baseActions = switch (order.status) {
      OrderStatus.created => [
        BdPrimaryButton(
          label: 'Aceptar pedido',
          icon: Icons.check_outlined,
          fullWidth: false,
          onPressed: () => _confirm(order),
        ),
        BdSecondaryButton(
          label: 'Rechazar',
          icon: Icons.close_outlined,
          foregroundColor: AppColors.error,
          fullWidth: false,
          onPressed: () => _reject(order),
        ),
      ],
      OrderStatus.confirmed => [
        BdPrimaryButton(
          label: 'Iniciar preparación',
          icon: Icons.local_drink_outlined,
          fullWidth: false,
          onPressed: () => _advance(order, OrderStatus.preparing),
        ),
        if (order.deliveryMethod == OrderDeliveryMethod.externalDelivery)
          BdSecondaryButton(
            label: 'Ver ofertas de delivery',
            icon: Icons.delivery_dining_outlined,
            fullWidth: false,
            onPressed: () =>
                Navigator.pushNamed(context, DeliveryRoutes.offers),
          ),
      ],
      OrderStatus.preparing => switch (order.deliveryMethod) {
        OrderDeliveryMethod.pickup => [
          BdPrimaryButton(
            label: 'Listo para retirar',
            icon: Icons.storefront_outlined,
            fullWidth: false,
            onPressed: () => _advance(order, OrderStatus.readyForPickup),
          ),
        ],
        OrderDeliveryMethod.storeDelivery => [
          BdPrimaryButton(
            label: 'Listo para entrega',
            icon: Icons.delivery_dining_outlined,
            fullWidth: false,
            onPressed: () => _advance(order, OrderStatus.readyForDelivery),
          ),
        ],
        OrderDeliveryMethod.externalDelivery => [
          const BdFeedbackBanner(
            tone: BdFeedbackTone.info,
            message: 'Despacho externo habilitado tras confirmación.',
          ),
        ],
      },
      OrderStatus.readyForPickup => [
        BdPrimaryButton(
          label: 'Registrar retiro',
          icon: Icons.inventory_2_outlined,
          fullWidth: false,
          onPressed: () => _advance(order, OrderStatus.pickedUp),
        ),
      ],
      OrderStatus.pickedUp => [
        BdPrimaryButton(
          label: 'Finalizar pedido',
          icon: Icons.check_circle_outline,
          fullWidth: false,
          onPressed: () => _advance(order, OrderStatus.delivered),
        ),
      ],
      OrderStatus.readyForDelivery => [
        BdPrimaryButton(
          label: 'Iniciar entrega',
          icon: Icons.local_shipping_outlined,
          fullWidth: false,
          onPressed: () => _advance(order, OrderStatus.inDelivery),
        ),
      ],
      OrderStatus.inDelivery
          when order.deliveryMethod == OrderDeliveryMethod.storeDelivery =>
        [
          BdPrimaryButton(
            label: 'Marcar entregado',
            icon: Icons.check_circle_outline,
            fullWidth: false,
            onPressed: () => _advance(order, OrderStatus.delivered),
          ),
        ],
      _ => const <Widget>[],
    };

    final canManagePayment =
        order.status != OrderStatus.created &&
        order.status != OrderStatus.rejected &&
        order.status != OrderStatus.cancelled;

    if (!canManagePayment) return baseActions;

    return [
      ...baseActions,
      BdSecondaryButton(
        key: Key('store-manage-payment-${order.id}'),
        label: 'Gestionar pago',
        icon: Icons.payments_outlined,
        fullWidth: false,
        onPressed: () => _openPayment(order),
      ),
    ];
  }
}
