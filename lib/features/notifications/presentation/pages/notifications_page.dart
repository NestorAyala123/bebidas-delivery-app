import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../chat/presentation/pages/chat_page.dart';
import '../../../chat/presentation/routes/chat_routes.dart';
import '../../../delivery/presentation/pages/delivery_request_detail_page.dart';
import '../../../delivery/presentation/routes/delivery_routes.dart';
import '../../../event_services/presentation/pages/mis_consultas_page.dart';
import '../../../event_services/presentation/routes/event_services_routes.dart';
import '../../../orders/presentation/pages/pedido_estado_page.dart';
import '../../../stores/presentation/routes/stores_routes.dart';
import '../../../users/domain/entities/role.dart' as rbac;
import '../controllers/notifications_controller.dart';
import '../models/app_notification_item.dart';

enum _NotificationFilter { todas, sinLeer, chat, pedidos, delivery, eventos }

/// Pantalla `NOTIF-01`: centro de notificaciones in-app filtrado por rol.
class NotificationsPage extends StatefulWidget {
  final NotificationsController? controller;

  const NotificationsPage({super.key, this.controller});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final NotificationsController _controller;
  late final bool _ownsController;
  _NotificationFilter _filter = _NotificationFilter.todas;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? NotificationsController();
    _controller.addListener(_onUpdate);
    _controller.startObserving();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onUpdate);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  List<AppNotificationItem> get _filteredItems {
    return switch (_filter) {
      _NotificationFilter.todas => _controller.items,
      _NotificationFilter.sinLeer =>
        _controller.items.where((item) => item.isUnread).toList(),
      _NotificationFilter.chat =>
        _controller.items
            .where((item) => item.kind == AppNotificationKind.chat)
            .toList(),
      _NotificationFilter.pedidos =>
        _controller.items
            .where((item) => item.kind == AppNotificationKind.order)
            .toList(),
      _NotificationFilter.delivery =>
        _controller.items
            .where((item) => item.kind == AppNotificationKind.delivery)
            .toList(),
      _NotificationFilter.eventos =>
        _controller.items
            .where((item) => item.kind == AppNotificationKind.eventService)
            .toList(),
    };
  }

  Future<void> _openTarget(AppNotificationItem item) async {
    _controller.markAsRead(item.id);
    final identity = sl.isRegistered<AuthController>()
        ? sl.get<AuthController>().identity
        : null;

    switch (item.target) {
      case AppNotificationTarget.chatRoom:
        if (item.targetId != null &&
            AppRouter.routes.containsKey(ChatRoutes.conversations)) {
          await Navigator.pushNamed(
            context,
            ChatRoutes.room,
            arguments: ChatPageArguments(
              conversationId: item.targetId!,
              title: item.secondaryLabel ?? 'Conversación',
            ),
          );
          return;
        }
        if (AppRouter.routes.containsKey(ChatRoutes.conversations)) {
          await Navigator.pushNamed(context, ChatRoutes.conversations);
        }
      case AppNotificationTarget.chatInbox:
        if (AppRouter.routes.containsKey(ChatRoutes.conversations)) {
          await Navigator.pushNamed(context, ChatRoutes.conversations);
        }
      case AppNotificationTarget.storeOrders:
        if (AppRouter.routes.containsKey(StoresRoutes.orders)) {
          await Navigator.pushNamed(context, StoresRoutes.orders);
        }
      case AppNotificationTarget.orderDetail:
        if (item.targetId != null) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => RoleAccessGate(
                title: 'Estado del pedido',
                allowedRoles: const {rbac.Role.client},
                child: PedidoEstadoPage(orderId: item.targetId!),
              ),
            ),
          );
        }
      case AppNotificationTarget.deliveryOffers:
        if (AppRouter.routes.containsKey(DeliveryRoutes.offers)) {
          await Navigator.pushNamed(context, DeliveryRoutes.offers);
        }
      case AppNotificationTarget.deliveryDetail:
        if (item.deliveryRequest != null && identity != null) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => DeliveryRequestDetailPage(
                request: item.deliveryRequest!,
                identity: identity,
              ),
            ),
          );
        } else if (AppRouter.routes.containsKey(DeliveryRoutes.offers)) {
          await Navigator.pushNamed(context, DeliveryRoutes.offers);
        }
      case AppNotificationTarget.eventConsultations:
        if (AppRouter.routes.containsKey(EventServicesRoutes.misConsultas)) {
          await Navigator.pushNamed(context, EventServicesRoutes.misConsultas);
        } else if (identity != null) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => MisConsultasPage(customerId: identity.id),
            ),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredItems;
    final unread = _controller.unreadCount;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'NOTIF-01 · CENTRO DE AVISOS',
        title: 'Notificaciones',
        extraActions: [
          if (unread > 0)
            IconButton(
              icon: const Icon(Icons.done_all, size: AppSizes.iconMd),
              tooltip: 'Marcar todo leído',
              onPressed: _controller.markAllAsRead,
            ),
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Actualizar',
            onPressed: _controller.isLoading ? null : _controller.load,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildFilterBar(unread),
            Expanded(child: _buildBody(items)),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(int unread) {
    final filters = <(_NotificationFilter, String)>[
      (_NotificationFilter.todas, 'Todas (${_controller.items.length})'),
      (_NotificationFilter.sinLeer, 'Sin leer ($unread)'),
      (_NotificationFilter.chat, 'Chat'),
      (_NotificationFilter.pedidos, 'Pedidos'),
      (_NotificationFilter.delivery, 'Delivery'),
      (_NotificationFilter.eventos, 'Eventos'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenMargin,
        AppSpacing.md,
        AppSpacing.screenMargin,
        AppSpacing.xs,
      ),
      child: Row(
        children: filters.map((entry) {
          final (filter, label) = entry;
          return Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: ChoiceChip(
              label: Text(label),
              selected: _filter == filter,
              onSelected: (_) => setState(() => _filter = filter),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBody(List<AppNotificationItem> items) {
    if (_controller.isLoading && _controller.items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_controller.errorMessage != null && _controller.items.isEmpty) {
      return Center(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: BdFeedbackBanner(
              tone: BdFeedbackTone.error,
              message: _controller.errorMessage!,
              action: BdPrimaryButton(
                onPressed: _controller.load,
                icon: Icons.refresh,
                label: 'Reintentar',
                fullWidth: false,
              ),
            ),
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: BdEmptyState(
            icon: Icons.notifications_none_outlined,
            title: _filter == _NotificationFilter.sinLeer
                ? 'Todo al día'
                : 'Sin notificaciones',
            message: _filter == _NotificationFilter.sinLeer
                ? 'No tienes notificaciones sin leer en este momento.'
                : 'Cuando recibas mensajes, cambios en pedidos o nuevas '
                      'ofertas de entrega, aparecerán aquí.',
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _controller.load,
      child: ListView.separated(
        padding: AppSpacing.screenPadding,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          final item = items[index];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: _NotificationCard(
                item: item,
                onTap: () => _openTarget(item),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final AppNotificationItem item;
  final VoidCallback onTap;

  const _NotificationCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final (icon, iconBg, iconColor) = switch (item.kind) {
      AppNotificationKind.chat => (
        Icons.chat_bubble_outline,
        AppColors.infoSoft,
        AppColors.info,
      ),
      AppNotificationKind.order => (
        Icons.receipt_long_outlined,
        AppColors.accentSoft,
        AppColors.accent,
      ),
      AppNotificationKind.delivery => (
        Icons.local_shipping_outlined,
        AppColors.primarySoft,
        AppColors.primary,
      ),
      AppNotificationKind.eventService => (
        Icons.celebration_outlined,
        AppColors.primarySoft,
        AppColors.primary,
      ),
    };

    return BdCard(
      key: Key('notif-item-${item.id}'),
      backgroundColor: item.isUnread
          ? AppColors.primarySoft
          : AppColors.surface,
      borderColor: item.isUnread ? AppColors.primaryBorder : AppColors.border,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: AppRadius.fieldBorder,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: AppSizes.iconSm, color: iconColor),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.categoryLabel.toUpperCase(),
                      style: AppTypography.label.copyWith(
                        fontSize: 10,
                        color: iconColor,
                      ),
                    ),
                    BdStatusBadge(
                      label: item.statusLabel,
                      tone: item.tone,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  item.title,
                  style: item.isUnread
                      ? AppTypography.bodySemibold
                      : AppTypography.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  item.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _formatTimestamp(item.timestamp),
                  style: AppTypography.helper,
                ),
              ],
            ),
          ),
          if (item.isUnread) ...[
            const SizedBox(width: AppSpacing.sm),
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatTimestamp(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final min = date.minute.toString().padLeft(2, '0');
    return '$day/$month/${date.year} · $hour:$min';
  }
}
