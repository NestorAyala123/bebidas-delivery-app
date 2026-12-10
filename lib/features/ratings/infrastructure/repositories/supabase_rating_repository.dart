import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/rating.dart';
import '../../domain/repositories/rating_repository.dart';
import '../mappers/rating_mapper.dart';

/// Implementación de [RatingRepository] sobre Supabase (`public.ratings`).
///
/// Restricciones RLS y constraints activas:
///   - `one_rating_per_delivery`: UNIQUE (`delivery_request_id`) → `23505`.
///   - `customer_differs_from_driver`: `customer_id <> driver_id` → `23514`.
///   - `ratings: solo cliente crea`: `customer_id = auth.uid()`, rol `client`,
///     y `delivery_requests.status = 'delivered'` → `42501`.
class SupabaseRatingRepository implements RatingRepository {
  final SupabaseClient _client;

  const SupabaseRatingRepository(this._client);

  static const _table = 'ratings';

  @override
  Future<Result<void, Failure>> submitRating(Rating rating) async {
    try {
      await _client.from(_table).insert(RatingMapper.toInsertMap(rating));
      return const Success<void, Failure>(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(
        ServerFailure('Error al registrar calificación: $e'),
      );
    }
  }

  @override
  Future<Result<List<Rating>, Failure>> getRatingsForUser(String userId) async {
    try {
      final rows = await _client
          .from(_table)
          .select()
          .eq('driver_id', userId)
          .order('created_at', ascending: false);

      return Success<List<Rating>, Failure>(
        rows.map(RatingMapper.fromRow).toList(),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(
        ServerFailure('Error al consultar calificaciones: $e'),
      );
    }
  }

  @override
  Future<Result<Rating?, Failure>> getRatingByDeliveryRequestId(
    String deliveryRequestId,
  ) async {
    try {
      final row = await _client
          .from(_table)
          .select()
          .eq('delivery_request_id', deliveryRequestId)
          .maybeSingle();

      return Success<Rating?, Failure>(
        row == null ? null : RatingMapper.fromRow(row),
      );
    } on PostgrestException catch (e) {
      return FailureResult(_mapPostgrestError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(
        ServerFailure('Error al buscar calificación de entrega: $e'),
      );
    }
  }

  Failure _mapPostgrestError(PostgrestException e) {
    return switch (e.code) {
      '23505' => const BusinessRuleFailure(
        'RN-RATING: La solicitud ya fue calificada.',
      ),
      '23514' => ValidationFailure(e.message),
      '42501' => const UnauthorizedFailure(
        'Solo el cliente de una entrega completada puede calificar al repartidor.',
      ),
      '23503' => const NotFoundFailure(
        'La solicitud de entrega o el usuario indicado no existe.',
      ),
      _ => ServerFailure('Error de calificaciones en servidor: ${e.message}'),
    };
  }
}
