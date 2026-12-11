import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';
import '../mappers/store_mapper.dart';

/// Implementación de [StoreRepository] sobre la tabla `stores` de Supabase.
///
/// Restricciones RLS activas:
/// - SELECT: usuarios autenticados ven tiendas con `is_active = true`;
///   el dueño además ve las inactivas.
/// - INSERT: solo con `owner_id = auth.uid()` y `role = 'store'`.
/// - UPDATE: solo el dueño (`owner_id = auth.uid()`).
///
/// [getNearbyStores]: sin PostGIS instalado en el proyecto, el filtro por
/// distancia se aplica en el cliente mediante la fórmula de Haversine sobre
/// el resultado del SELECT. Esto es aceptable para un piloto con pocas tiendas
/// (< 1 000 registros). Se documenta como pendiente de optimización SQL.
class SupabaseStoreRepository implements StoreRepository {
  final SupabaseClient _client;

  const SupabaseStoreRepository(this._client);

  static const _table = 'stores';

  // ── Lectura ───────────────────────────────────────────────────────────────

  @override
  Future<Result<List<Store>, Failure>> getStores() async {
    try {
      final data = await _client.from(_table).select().order('name');
      return Success(_mapList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Store>, Failure>> getOpenStores() async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('is_open', true)
          .order('name');
      return Success(_mapList(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<Store, Failure>> getStoreById(String id) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('id', id)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(NotFoundFailure('Comercio no encontrado.'));
      }
      return Success(StoreMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Store>, Failure>> getNearbyStores({
    required double latitude,
    required double longitude,
    double radiusInKm = 10.0,
  }) async {
    // Estrategia: recuperar todas las tiendas con coordenadas y filtrar
    // en el cliente con Haversine. Para el piloto esto es aceptable;
    // en producción se recomienda una función SQL con cálculo en servidor.
    try {
      final data = await _client
          .from(_table)
          .select()
          .not('latitude', 'is', null)
          .not('longitude', 'is', null)
          .eq('is_open', true)
          .order('name');

      final nearby = _mapList(data)
          .where((store) {
            if (store.latitude == null || store.longitude == null) return false;
            final dist = _haversineKm(
              latitude,
              longitude,
              store.latitude!,
              store.longitude!,
            );
            return dist <= radiusInKm;
          })
          .toList(growable: false);

      return Success(nearby);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Escritura ─────────────────────────────────────────────────────────────

  @override
  Future<Result<Store, Failure>> createStore(Store store) async {
    try {
      final payload = StoreMapper.toInsertJson(store);
      final data = await _client.from(_table).insert(payload).select().single();
      return Success(StoreMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<Store, Failure>> updateStore(Store store) async {
    try {
      final payload = StoreMapper.toUpdateJson(store);
      final data = await _client
          .from(_table)
          .update(payload)
          .eq('id', store.id)
          .select()
          .single();
      return Success(StoreMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> updateStoreStatus(
    String storeId,
    bool isOpen,
  ) async {
    try {
      await _client
          .from(_table)
          .update(StoreMapper.toStatusJson(isOpen))
          .eq('id', storeId);
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<Store, Failure>> updateStoreLocation({
    required String storeId,
    required String ownerId,
    required double latitude,
    required double longitude,
  }) async {
    try {
      final currentUserId = _client.auth.currentUser?.id;
      if (currentUserId == null || currentUserId.isEmpty) {
        return const FailureResult(
          UnauthorizedFailure(
            'Debes iniciar sesión para actualizar la ubicación del comercio.',
          ),
        );
      }
      if (currentUserId != ownerId) {
        return const FailureResult(
          UnauthorizedFailure(
            'No tienes permiso para modificar la ubicación de otro comercio.',
          ),
        );
      }
      final data = await _client
          .from(_table)
          .update(
            StoreMapper.toLocationJson(
              latitude: latitude,
              longitude: longitude,
            ),
          )
          .eq('id', storeId)
          .eq('owner_id', currentUserId)
          .select()
          .single();
      return Success(StoreMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Utilidades ────────────────────────────────────────────────────────────

  List<Store> _mapList(List<dynamic> data) => data
      .map((row) => StoreMapper.fromJson(row as Map<String, dynamic>))
      .toList(growable: false);

  /// Distancia en km entre dos puntos geográficos (fórmula de Haversine).
  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const earthRadiusKm = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLon = _toRad(lon2 - lon1);
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLon / 2) * sin(dLon / 2);
    return earthRadiusKm * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  double _toRad(double degrees) => degrees * pi / 180;

  Failure _mapError(PostgrestException e) => switch (e.code) {
    'PGRST116' => const NotFoundFailure('Comercio no encontrado.'),
    '42501' => const UnauthorizedFailure(
      'No tienes permiso para esta operación.',
    ),
    '22P02' => const ValidationFailure(
      'El identificador del comercio no tiene un formato UUID válido.',
    ),
    '23505' => const BusinessRuleFailure(
      'Ya existe un comercio con ese identificador.',
    ),
    '23514' => ValidationFailure(
      'Los datos del comercio no cumplen las restricciones: '
      '${e.message}',
    ),
    _ => ServerFailure(e.message),
  };
}
