import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../chat/application/use_cases/list_conversations_use_case.dart';
import '../../../chat/domain/repositories/chat_repository.dart';
import '../../../delivery/domain/entities/delivery_request.dart';
import '../../../delivery/domain/entities/delivery_status.dart';
import '../../../delivery/domain/use_cases/get_delivery_history_use_case.dart';
import '../../../delivery/domain/use_cases/get_delivery_rating_use_case.dart';
import '../../../delivery/domain/use_cases/get_pending_delivery_requests_use_case.dart';
import '../../../event_services/domain/entities/consulta_servicio.dart';
import '../../../event_services/domain/usecases/obtener_consultas_servicio_use_case.dart';
import '../../../orders/domain/entities/order.dart';
import '../../../orders/domain/entities/order_status.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../stores/domain/entities/store.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../users/domain/entities/app_user.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../models/app_notification_item.dart';

/// Controlador de la bandeja de notificaciones (`NOTIF-01`).
///
/// Agrega avisos reales según el rol autenticado (mensajes sin leer, pedidos,
/// ofertas/entregas y consultas de eventos) sin generar datos simulados.
class NotificationsController extends ChangeNotifier {
  final AuthController? _authOverride;
  final ListConversationsUseCase? _listConversationsOverride;
  final ChatRepository? _chatRepoOverride;
  final OrderRepository? _orderRepoOverride;
  final StoreRepository? _storeRepoOverride;
  final GetPendingDeliveryRequestsUseCase? _pendingDeliveriesOverride;
  final GetDeliveryHistoryUseCase? _deliveryHistoryOverride;
  final GetDeliveryRatingUseCase? _deliveryRatingOverride;
  final ObtenerConsultasServicioUseCase? _consultasOverride;

  final Set<String> _readIds = <String>{};
  List<AppNotificationItem> _items = const [];
  bool _isLoading = false;
  String? _errorMessage;
  String? _lastUserId;

  AuthController? _watchedAuth;
  StreamSubscription<void>? _chatSub;

  NotificationsController({
    AuthController? authController,
    ListConversationsUseCase? listConversationsUseCase,
    ChatRepository? chatRepository,
    OrderRepository? orderRepository,
    StoreRepository? storeRepository,
    GetPendingDeliveryRequestsUseCase? getPendingDeliveryRequestsUseCase,
    GetDeliveryHistoryUseCase? getDeliveryHistoryUseCase,
    GetDeliveryRatingUseCase? getDeliveryRatingUseCase,
    ObtenerConsultasServicioUseCase? obtenerConsultasServicioUseCase,
  }) : _authOverride = authController,
       _listConversationsOverride = listConversationsUseCase,
       _chatRepoOverride = chatRepository,
       _orderRepoOverride = orderRepository,
       _storeRepoOverride = storeRepository,
       _pendingDeliveriesOverride = getPendingDeliveryRequestsUseCase,
       _deliveryHistoryOverride = getDeliveryHistoryUseCase,
       _deliveryRatingOverride = getDeliveryRatingUseCase,
       _consultasOverride = obtenerConsultasServicioUseCase;

  AuthController? get _auth =>
      _authOverride ??
      (sl.isRegistered<AuthController>() ? sl.get<AuthController>() : null);

  ListConversationsUseCase? get _listConversations =>
      _listConversationsOverride ??
      (sl.isRegistered<ListConversationsUseCase>()
          ? sl.get<ListConversationsUseCase>()
          : null);

  ChatRepository? get _chatRepo =>
      _chatRepoOverride ??
      (sl.isRegistered<ChatRepository>() ? sl.get<ChatRepository>() : null);

  OrderRepository? get _orderRepo =>
      _orderRepoOverride ??
      (sl.isRegistered<OrderRepository>() ? sl.get<OrderRepository>() : null);

  StoreRepository? get _storeRepo =>
      _storeRepoOverride ??
      (sl.isRegistered<StoreRepository>() ? sl.get<StoreRepository>() : null);

  GetPendingDeliveryRequestsUseCase? get _pendingDeliveries =>
      _pendingDeliveriesOverride ??
      (sl.isRegistered<GetPendingDeliveryRequestsUseCase>()
          ? sl.get<GetPendingDeliveryRequestsUseCase>()
          : null);

  GetDeliveryHistoryUseCase? get _deliveryHistory =>
      _deliveryHistoryOverride ??
      (sl.isRegistered<GetDeliveryHistoryUseCase>()
          ? sl.get<GetDeliveryHistoryUseCase>()
          : null);

  GetDeliveryRatingUseCase? get _deliveryRating =>
      _deliveryRatingOverride ??
      (sl.isRegistered<GetDeliveryRatingUseCase>()
          ? sl.get<GetDeliveryRatingUseCase>()
          : null);

  ObtenerConsultasServicioUseCase? get _consultas =>
      _consultasOverride ??
      (sl.isRegistered<ObtenerConsultasServicioUseCase>()
          ? sl.get<ObtenerConsultasServicioUseCase>()
          : null);

  List<AppNotificationItem> get items => List.unmodifiable(_items);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  int get unreadCount => _items.where((item) => item.isUnread).length;

  /// Comienza a observar cambios de sesión y chat para actualizar el conteo.
  void startObserving() {
    final auth = _auth;
    if (auth != null && _watchedAuth != auth) {
      _watchedAuth?.removeListener(_onSourceChanged);
      _watchedAuth = auth..addListener(_onSourceChanged);
    }
    final chatRepo = _chatRepo;
    if (chatRepo != null && _chatSub == null) {
      _chatSub = chatRepo.changes.listen((_) => load());
    }
    load();
  }

  void _onSourceChanged() {
    final currentUserId = _auth?.session?.userId;
    if (currentUserId != _lastUserId) {
      _readIds.clear();
      _lastUserId = currentUserId;
    }
    load();
  }

  Future<void> load() async {
    final session = _auth?.session;
    final identity = _auth?.identity;
    if (session == null || identity == null) {
      _items = const [];
      _isLoading = false;
      _errorMessage = null;
      notifyListeners();
      return;
    }

    _lastUserId = session.userId;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final collected = <AppNotificationItem>[];
      await _collectChatNotifications(identity, collected);
      await _collectOrderNotifications(session.user, collected);
      await _collectDeliveryNotifications(session.user, identity, collected);
      await _collectEventNotifications(session.user, collected);

      collected.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      _items = collected
          .map(
            (item) => _readIds.contains(item.id)
                ? item.copyWith(isUnread: false)
                : item,
          )
          .toList();
      _isLoading = false;
      notifyListeners();
    } catch (_) {
      _isLoading = false;
      _errorMessage = 'No se pudieron cargar las notificaciones.';
      notifyListeners();
    }
  }

  void markAsRead(String id) {
    if (!_readIds.add(id)) return;
    _items = _items
        .map((item) => item.id == id ? item.copyWith(isUnread: false) : item)
        .toList();
    notifyListeners();
  }

  void markAllAsRead() {
    var changed = false;
    for (final item in _items) {
      if (_readIds.add(item.id)) {
        changed = true;
      }
    }
    if (!changed) return;
    _items = _items.map((item) => item.copyWith(isUnread: false)).toList();
    notifyListeners();
  }

  Future<void> _collectChatNotifications(
    IdentityContract identity,
    List<AppNotificationItem> out,
  ) async {
    final listConversations = _listConversations;
    if (listConversations == null) return;
    final res = await listConversations(requester: identity);
    final summaries = res.dataOrNull ?? const [];
    for (final summary in summaries) {
      if (summary.unreadCount <= 0) continue;
      final last = summary.lastMessage;
      out.add(
        AppNotificationItem(
          id: 'chat-${summary.conversation.id}-${last?.id ?? summary.unreadCount}',
          kind: AppNotificationKind.chat,
          categoryLabel: 'Chat',
          title: 'Mensajes sin leer de ${summary.title}',
          message: last == null
              ? '${summary.unreadCount} mensaje(s) pendiente(s) por leer'
              : last.text,
          statusLabel: '${summary.unreadCount} nuevo(s)',
          tone: BdStatusTone.inTransit,
          timestamp: last?.sentAt ?? summary.conversation.createdAt,
          isUnread: true,
          target: AppNotificationTarget.chatRoom,
          targetId: summary.conversation.id,
          secondaryLabel: summary.title,
        ),
      );
    }
  }

  Future<void> _collectOrderNotifications(
    AppUser user,
    List<AppNotificationItem> out,
  ) async {
    final orderRepo = _orderRepo;
    if (orderRepo == null) return;

    if (user.isStore) {
      final storeId = await _resolveStoreId(user.id);
      if (storeId == null) return;
      final ordersRes = await orderRepo.getOrdersByStore(storeId);
      final orders = ordersRes.dataOrNull ?? const <Order>[];
      for (final order in orders) {
        if (order.status != OrderStatus.created &&
            order.status != OrderStatus.noDriversAvailable) {
          continue;
        }
        final isNoDrivers = order.status == OrderStatus.noDriversAvailable;
        out.add(
          AppNotificationItem(
            id: 'store-order-${order.id}-${order.status.name}',
            kind: AppNotificationKind.order,
            categoryLabel: 'Pedidos',
            title: isNoDrivers
                ? 'Pedido #${order.id} sin repartidor'
                : 'Nuevo pedido recibido #${order.id}',
            message: isNoDrivers
                ? 'Revisa la asignación de entrega o coordina con el cliente.'
                : 'Total \$${order.total.toStringAsFixed(2)} USD pendiente de confirmación.',
            statusLabel: order.status.displayName,
            tone: isNoDrivers ? BdStatusTone.rejected : BdStatusTone.pending,
            timestamp: order.createdAt,
            isUnread: true,
            target: AppNotificationTarget.storeOrders,
            targetId: order.id,
          ),
        );
      }
      return;
    }

    if (user.isClient) {
      final ordersRes = await orderRepo.getOrdersByCustomer(user.id);
      final orders = ordersRes.dataOrNull ?? const <Order>[];
      for (final order in orders) {
        if (order.status.isTerminal || order.status == OrderStatus.created) {
          continue;
        }
        out.add(
          AppNotificationItem(
            id: 'client-order-${order.id}-${order.status.name}',
            kind: AppNotificationKind.order,
            categoryLabel: 'Pedidos',
            title: 'Pedido #${order.id} actualizado',
            message:
                'Estado actual: ${order.status.displayName} · Total \$${order.total.toStringAsFixed(2)} USD.',
            statusLabel: order.status.displayName,
            tone: switch (order.status) {
              OrderStatus.noDriversAvailable => BdStatusTone.rejected,
              OrderStatus.confirmed ||
              OrderStatus.driverAssigned => BdStatusTone.accepted,
              OrderStatus.inDelivery ||
              OrderStatus.lookingForDriver => BdStatusTone.inTransit,
              _ => BdStatusTone.pending,
            },
            timestamp: order.createdAt,
            isUnread: true,
            target: AppNotificationTarget.orderDetail,
            targetId: order.id,
          ),
        );
      }
    }
  }

  Future<String?> _resolveStoreId(String userId) async {
    final storeRepo = _storeRepo;
    if (storeRepo == null) return userId;
    final res = await storeRepo.getStores();
    final stores = res.dataOrNull ?? const <Store>[];
    if (stores.isEmpty) return userId;
    final matched = stores.firstWhere(
      (s) => s.ownerId == userId || s.id == userId,
      orElse: () => stores.first,
    );
    return matched.id;
  }

  Future<void> _collectDeliveryNotifications(
    AppUser user,
    IdentityContract identity,
    List<AppNotificationItem> out,
  ) async {
    final seenRequestIds = <String>{};

    if (user.isDriver && _pendingDeliveries != null) {
      final pendingRes = await _pendingDeliveries!();
      final pending = pendingRes.dataOrNull ?? const <DeliveryRequest>[];
      for (final req in pending) {
        if (req.status != DeliveryStatus.pendingOffer) {
          continue;
        }
        seenRequestIds.add(req.id);
        out.add(
          AppNotificationItem(
            id: 'driver-offer-${req.id}-${req.status.name}',
            kind: AppNotificationKind.delivery,
            categoryLabel: 'Delivery',
            title: 'Solicitud de envío disponible #${req.id}',
            message:
                '${req.originAddress} → ${req.destinationAddress} · Tarifa ref. \$${req.referenceFare.toStringAsFixed(2)} USD.',
            statusLabel: 'Oferta abierta',
            tone: BdStatusTone.pending,
            timestamp: req.createdAt,
            isUnread: true,
            target: AppNotificationTarget.deliveryDetail,
            targetId: req.id,
            deliveryRequest: req,
          ),
        );
      }
    }

    if (_deliveryHistory != null && (user.isDriver || user.isClient)) {
      final historyRes = await _deliveryHistory!(identity: identity);
      final history = historyRes.dataOrNull ?? const <DeliveryRequest>[];
      for (final req in history) {
        if (user.isDriver && !seenRequestIds.contains(req.id)) {
          if (req.assignedDriverId == user.id &&
              req.status != DeliveryStatus.delivered &&
              req.status != DeliveryStatus.cancelled) {
            out.add(
              AppNotificationItem(
                id: 'driver-assigned-${req.id}-${req.status.name}',
                kind: AppNotificationKind.delivery,
                categoryLabel: 'Delivery',
                title: 'Entrega activa #${req.id}',
                message: '${req.originAddress} → ${req.destinationAddress}',
                statusLabel: req.status.label,
                tone: BdStatusTone.inTransit,
                timestamp: req.createdAt,
                isUnread: true,
                target: AppNotificationTarget.deliveryDetail,
                targetId: req.id,
                deliveryRequest: req,
              ),
            );
          }
        } else if (user.isClient) {
          if (req.status == DeliveryStatus.delivered &&
              req.assignedDriverId != null) {
            final ratingUseCase = _deliveryRating;
            final existingRating = ratingUseCase == null
                ? null
                : (await ratingUseCase(
                    deliveryRequestId: req.id,
                    requesterIdentity: identity,
                  )).dataOrNull;
            if (existingRating == null) {
              out.add(
                AppNotificationItem(
                  id: 'client-rate-${req.id}',
                  kind: AppNotificationKind.delivery,
                  categoryLabel: 'Calificación',
                  title: 'Califica tu entrega #${req.id}',
                  message:
                      'Tu pedido llegó a ${req.destinationAddress}. Comparte tu calificación.',
                  statusLabel: 'Pendiente',
                  tone: BdStatusTone.accepted,
                  timestamp: req.createdAt,
                  isUnread: true,
                  target: AppNotificationTarget.deliveryDetail,
                  targetId: req.id,
                  deliveryRequest: req,
                ),
              );
            }
          } else if (req.status == DeliveryStatus.pendingOffer ||
              req.status == DeliveryStatus.onTheWay ||
              req.status == DeliveryStatus.driverAssigned) {
            out.add(
              AppNotificationItem(
                id: 'client-delivery-${req.id}-${req.status.name}',
                kind: AppNotificationKind.delivery,
                categoryLabel: 'Delivery',
                title: 'Seguimiento de envío #${req.id}',
                message: '${req.originAddress} → ${req.destinationAddress}',
                statusLabel: req.status.label,
                tone: req.status == DeliveryStatus.pendingOffer
                    ? BdStatusTone.pending
                    : BdStatusTone.inTransit,
                timestamp: req.createdAt,
                isUnread: true,
                target: AppNotificationTarget.deliveryDetail,
                targetId: req.id,
                deliveryRequest: req,
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _collectEventNotifications(
    AppUser user,
    List<AppNotificationItem> out,
  ) async {
    final consultasUseCase = _consultas;
    if (consultasUseCase == null) return;
    if (!user.isClient && !user.isEventProvider) return;

    final res = user.isEventProvider
        ? await consultasUseCase(providerId: user.id)
        : await consultasUseCase(customerId: user.id);
    final consultas = res.dataOrNull ?? const <ConsultaServicio>[];
    for (final c in consultas) {
      final isRelevant = user.isEventProvider
          ? c.status == ConsultaServicioStatus.pendiente
          : (c.status == ConsultaServicioStatus.respondida ||
                c.status == ConsultaServicioStatus.aceptada);
      if (!isRelevant) continue;
      final parsedDate = DateTime.tryParse(c.createdAt) ?? DateTime.now();
      out.add(
        AppNotificationItem(
          id: 'event-${c.id}-${c.status.name}',
          kind: AppNotificationKind.eventService,
          categoryLabel: 'Eventos',
          title: user.isEventProvider
              ? 'Nueva consulta: ${c.serviceTitle}'
              : 'Actualización de evento: ${c.serviceTitle}',
          message: '${c.guestCount} invitados · ${c.location}',
          statusLabel: switch (c.status) {
            ConsultaServicioStatus.pendiente => 'Pendiente',
            ConsultaServicioStatus.respondida => 'Respondida',
            ConsultaServicioStatus.aceptada => 'Aceptada',
            ConsultaServicioStatus.rechazada => 'Rechazada',
            ConsultaServicioStatus.cancelada => 'Cancelada',
          },
          tone: c.status == ConsultaServicioStatus.aceptada
              ? BdStatusTone.accepted
              : (c.status == ConsultaServicioStatus.respondida
                    ? BdStatusTone.inTransit
                    : BdStatusTone.pending),
          timestamp: parsedDate,
          isUnread: true,
          target: AppNotificationTarget.eventConsultations,
          targetId: c.id,
        ),
      );
    }
  }

  @override
  void dispose() {
    _watchedAuth?.removeListener(_onSourceChanged);
    _chatSub?.cancel();
    super.dispose();
  }
}
