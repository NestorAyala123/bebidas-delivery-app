import '../../domain/entities/rating.dart';

/// Mapper puro entre filas de la tabla `ratings` en Supabase y [Rating].
class RatingMapper {
  RatingMapper._();

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isValidUuid(String value) => _uuidPattern.hasMatch(value.trim());

  static Rating fromRow(Map<String, dynamic> row) {
    return Rating(
      id: row['id'] as String,
      deliveryRequestId: row['delivery_request_id'] as String,
      customerId: row['customer_id'] as String,
      driverId: row['driver_id'] as String,
      score: row['score'] as int,
      comment: row['comment'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  static Map<String, dynamic> toInsertMap(Rating rating) {
    return {
      if (isValidUuid(rating.id)) 'id': rating.id,
      'delivery_request_id': rating.deliveryRequestId,
      'customer_id': rating.customerId,
      'driver_id': rating.driverId,
      'score': rating.score,
      'comment': rating.normalizedComment,
    };
  }
}
