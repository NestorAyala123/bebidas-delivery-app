import '../../../../core/widgets/bd_status_badge.dart';
import '../../../delivery/domain/entities/delivery_request.dart';

/// Categoría funcional de una notificación en la bandeja `NOTIF-01`.
enum AppNotificationKind { chat, order, delivery, eventService }

/// Destino real de navegación al abrir una notificación.
enum AppNotificationTarget {
  chatRoom,
  chatInbox,
  storeOrders,
  orderDetail,
  deliveryOffers,
  deliveryDetail,
  eventConsultations,
}

/// Elemento de notificación construido a partir del estado real de los módulos.
class AppNotificationItem {
  final String id;
  final AppNotificationKind kind;
  final String categoryLabel;
  final String title;
  final String message;
  final String statusLabel;
  final BdStatusTone tone;
  final DateTime timestamp;
  final bool isUnread;
  final AppNotificationTarget target;
  final String? targetId;
  final String? secondaryLabel;
  final DeliveryRequest? deliveryRequest;

  const AppNotificationItem({
    required this.id,
    required this.kind,
    required this.categoryLabel,
    required this.title,
    required this.message,
    required this.statusLabel,
    required this.tone,
    required this.timestamp,
    required this.isUnread,
    required this.target,
    this.targetId,
    this.secondaryLabel,
    this.deliveryRequest,
  });

  AppNotificationItem copyWith({bool? isUnread}) {
    return AppNotificationItem(
      id: id,
      kind: kind,
      categoryLabel: categoryLabel,
      title: title,
      message: message,
      statusLabel: statusLabel,
      tone: tone,
      timestamp: timestamp,
      isUnread: isUnread ?? this.isUnread,
      target: target,
      targetId: targetId,
      secondaryLabel: secondaryLabel,
      deliveryRequest: deliveryRequest,
    );
  }
}
