import '../../domain/entities/delivery_mode.dart';
import '../../domain/entities/delivery_offer.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/entities/offer_status.dart';

/// Convierte entre el JSON de Supabase y las entidades del dominio Delivery.
///
/// Tablas mapeadas:
///   `delivery_requests` → [DeliveryRequest]
///   `delivery_offers`   → [DeliveryOffer]
///
/// Enums SQL → Dart (snake_case → camelCase):
///   delivery_status: pending_offer|driver_assigned|arrived_at_store|
///                    picked_up|on_the_way|delivered|cancelled
///   offer_status:    pending|accepted|rejected|discarded|expired
///
/// Importes monetarios: la tabla usa centavos enteros (integer). La entidad
/// [DeliveryOffer] también los usa (`referenceFareInCents`, `offeredFareInCents`).
/// [DeliveryRequest] usa `referenceFare` como double y `agreedFareInCents` int?.
class DeliveryMapper {
  DeliveryMapper._();

  // ── delivery_requests → DeliveryRequest ──────────────────────────────────

  static DeliveryRequest requestFromJson(Map<String, dynamic> json) {
    return DeliveryRequest(
      id: json['id'] as String,
      orderId: json['order_id'] as String,
      customerId: json['customer_id'] as String,
      storeId: json['store_id'] as String,
      originAddress: json['origin_address'] as String? ?? '',
      destinationAddress: json['destination_address'] as String? ?? '',
      distanceInKm: (json['distance_km'] as num?)?.toDouble(),
      referenceFare: _parseDouble(json['reference_fare']),
      deliveryMode:
          DeliveryMode.externalDriver, // delivery_requests siempre es externo
      status: _parseDeliveryStatus(
        json['status'] as String? ?? 'pending_offer',
      ),
      initialCustomerOffer: (json['initial_customer_offer'] as num?)
          ?.toDouble(),
      isOrderConfirmedByStore: true, // si existe en BD, el comercio ya confirmó
      assignedDriverId: json['assigned_driver_id'] as String?,
      agreedFareInCents: json['agreed_fare_cents'] as int?,
      createdAt: _parseTimestamp(json['created_at']),
    );
  }

  static Map<String, dynamic> requestToStatusJson(DeliveryStatus status) => {
    'status': _serializeDeliveryStatus(status),
  };

  // ── delivery_offers → DeliveryOffer ──────────────────────────────────────

  static DeliveryOffer offerFromJson(Map<String, dynamic> json) {
    return DeliveryOffer(
      id: json['id'] as String,
      deliveryRequestId: json['delivery_request_id'] as String,
      driverId: json['driver_id'] as String,
      driverName: json['driver_name'] as String? ?? '',
      referenceFareInCents: json['reference_fare_cents'] as int,
      offeredFareInCents: json['offered_fare_cents'] as int,
      comment: json['comment'] as String?,
      status: _parseOfferStatus(json['status'] as String? ?? 'pending'),
      createdAt: _parseTimestamp(json['created_at']),
      respondedAt: json['responded_at'] != null
          ? _parseTimestamp(json['responded_at'])
          : null,
      expiresAt: json['expires_at'] != null
          ? _parseTimestamp(json['expires_at'])
          : null,
    );
  }

  /// Payload para crear una oferta nueva en `delivery_offers`.
  /// Solo un repartidor puede insertar (RLS: `driver_id = auth.uid()`).
  /// No incluye `id` (lo genera PostgreSQL) ni `status` (DEFAULT 'pending').
  static Map<String, dynamic> offerToInsertJson({
    required String deliveryRequestId,
    required String driverId,
    required String driverName,
    required int referenceFareCents,
    required int offeredFareCents,
    String? comment,
    DateTime? expiresAt,
  }) => {
    'delivery_request_id': deliveryRequestId,
    'driver_id': driverId,
    'driver_name': driverName.trim(),
    'reference_fare_cents': referenceFareCents,
    'offered_fare_cents': offeredFareCents,
    if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
    if (expiresAt != null) 'expires_at': expiresAt.toUtc().toIso8601String(),
  };

  // ── Parsers de ENUMs ──────────────────────────────────────────────────────

  static DeliveryStatus _parseDeliveryStatus(String raw) => switch (raw) {
    'driver_assigned' => DeliveryStatus.driverAssigned,
    'arrived_at_store' => DeliveryStatus.arrivedAtStore,
    'picked_up' => DeliveryStatus.pickedUp,
    'on_the_way' => DeliveryStatus.onTheWay,
    'delivered' => DeliveryStatus.delivered,
    'cancelled' => DeliveryStatus.cancelled,
    _ => DeliveryStatus.pendingOffer,
  };

  static String _serializeDeliveryStatus(DeliveryStatus s) => switch (s) {
    DeliveryStatus.pendingOffer => 'pending_offer',
    DeliveryStatus.driverAssigned => 'driver_assigned',
    DeliveryStatus.arrivedAtStore => 'arrived_at_store',
    DeliveryStatus.pickedUp => 'picked_up',
    DeliveryStatus.onTheWay => 'on_the_way',
    DeliveryStatus.delivered => 'delivered',
    DeliveryStatus.cancelled => 'cancelled',
  };

  static OfferStatus _parseOfferStatus(String raw) => switch (raw) {
    'accepted' => OfferStatus.accepted,
    'rejected' => OfferStatus.rejected,
    'discarded' => OfferStatus.discarded,
    'expired' => OfferStatus.expired,
    _ => OfferStatus.pending,
  };

  // ── Tipos primitivos ──────────────────────────────────────────────────────

  static double _parseDouble(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0.0;
    return 0.0;
  }

  static DateTime _parseTimestamp(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is String) {
      try {
        return DateTime.parse(raw);
      } catch (_) {
        return DateTime.now();
      }
    }
    return DateTime.now();
  }
}
