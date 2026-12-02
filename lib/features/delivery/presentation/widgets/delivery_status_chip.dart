import 'package:flutter/material.dart';

import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/entities/offer_status.dart';
import '../utils/delivery_formatters.dart';

/// Chip reutilizable que representa el estado de una solicitud de delivery.
class DeliveryStatusChip extends StatelessWidget {
  final DeliveryStatus status;

  const DeliveryStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    return BdStatusBadge(
      label: deliveryStatusLabel(status),
      tone: _tone(status),
      icon: _icon(status),
      compact: true,
    );
  }

  BdStatusTone _tone(DeliveryStatus status) => switch (status) {
    DeliveryStatus.pendingOffer => BdStatusTone.pending,
    DeliveryStatus.driverAssigned => BdStatusTone.accepted,
    DeliveryStatus.arrivedAtStore => BdStatusTone.accepted,
    DeliveryStatus.pickedUp => BdStatusTone.inTransit,
    DeliveryStatus.onTheWay => BdStatusTone.inTransit,
    DeliveryStatus.delivered => BdStatusTone.delivered,
    DeliveryStatus.cancelled => BdStatusTone.canceled,
  };

  IconData _icon(DeliveryStatus status) => switch (status) {
    DeliveryStatus.pendingOffer => Icons.schedule_outlined,
    DeliveryStatus.driverAssigned => Icons.check_outlined,
    DeliveryStatus.arrivedAtStore => Icons.storefront_outlined,
    DeliveryStatus.pickedUp => Icons.inventory_2_outlined,
    DeliveryStatus.onTheWay => Icons.arrow_forward_outlined,
    DeliveryStatus.delivered => Icons.check_circle_outline,
    DeliveryStatus.cancelled => Icons.close_outlined,
  };
}

/// Chip reutilizable que representa el estado de una oferta.
class OfferStatusChip extends StatelessWidget {
  final OfferStatus status;

  const OfferStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    return BdStatusBadge(
      label: offerStatusLabel(status),
      tone: _tone(status),
      compact: true,
    );
  }

  BdStatusTone _tone(OfferStatus status) => switch (status) {
    OfferStatus.pending => BdStatusTone.pending,
    OfferStatus.accepted => BdStatusTone.accepted,
    OfferStatus.rejected => BdStatusTone.rejected,
    OfferStatus.discarded => BdStatusTone.neutral,
    OfferStatus.expired => BdStatusTone.canceled,
  };
}
