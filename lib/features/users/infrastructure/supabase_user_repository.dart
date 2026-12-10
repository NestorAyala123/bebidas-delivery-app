import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/failures.dart';
import '../../../core/result/result.dart';
import '../domain/entities/app_user.dart';
import '../domain/repositories/user_repository.dart';
import 'mappers/profile_mapper.dart';

/// Implementación de [UserRepository] sobre la tabla `profiles` de Supabase.
///
/// Restricciones RLS activas:
/// - SELECT: `id = auth.uid()` → solo el perfil propio es accesible.
/// - UPDATE: `id = auth.uid()` + trigger `enforce_profile_immutable_columns`
///   → solo columnas permitidas (name, phone_number, date_of_birth, avatar_url).
///
/// [getUserById] acepta cualquier [userId] pero solo devolverá datos si
/// [userId == auth.uid()]; de lo contrario Supabase devuelve 0 filas (RLS).
///
/// [listUsers] con RLS actual devuelve solo el propio perfil. Para un
/// directorio de contactos real se necesita una función SQL con
/// SECURITY DEFINER que exponga datos públicos — pendiente para B.3.x.
///
/// [updateProfile] envía únicamente las columnas modificables. Los campos
/// protegidos (role, is_active, etc.) se omiten en el payload; el trigger
/// de servidor los rechazaría igualmente si se enviaran.
class SupabaseUserRepository implements UserRepository {
  final SupabaseClient _client;

  const SupabaseUserRepository(this._client);

  static const _table = 'profiles';

  // ── Lectura ───────────────────────────────────────────────────────────────

  @override
  Future<Result<AppUser, Failure>> getUserById(String id) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('id', id)
          .maybeSingle();

      if (data == null) {
        return const FailureResult(NotFoundFailure('Perfil no encontrado.'));
      }
      return Success(ProfileMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  /// Devuelve la lista de usuarios visibles con la sesión actual.
  ///
  /// Con la RLS `profiles: leer propio` solo se devuelve el perfil propio.
  /// Para un directorio público se requiere una función SQL dedicada
  /// (fuera del alcance de esta subetapa).
  @override
  Future<Result<List<AppUser>, Failure>> listUsers() async {
    try {
      final data = await _client.from(_table).select().order('name');

      final users = (data as List)
          .map((row) => ProfileMapper.fromJson(row as Map<String, dynamic>))
          .toList(growable: false);
      return Success(users);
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
  Future<Result<void, Failure>> updateProfile(AppUser user) async {
    try {
      // Solo se envían los campos modificables. El mapper excluye los protegidos.
      final payload = ProfileMapper.toUpdateJson(
        name: user.name,
        phoneNumber: user.phoneNumber,
        dateOfBirth: user.dateOfBirth,
        avatarUrl: user.avatarUrl,
      );

      await _client.from(_table).update(payload).eq('id', user.id);

      return const Success(null);
    } on PostgrestException catch (e) {
      // El trigger enforce_profile_immutable_columns lanza una excepción
      // con mensaje 'immutable_column' si se intenta modificar un campo
      // protegido. Se convierte en BusinessRuleFailure.
      if (e.message.contains('immutable_column')) {
        return FailureResult(
          BusinessRuleFailure('No se puede modificar ese campo. ${e.message}'),
        );
      }
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Mapeo de errores ──────────────────────────────────────────────────────

  Failure _mapError(PostgrestException e) {
    return switch (e.code) {
      'PGRST116' => const NotFoundFailure('Perfil no encontrado.'),
      '42501' => const UnauthorizedFailure(
        'No tienes permiso para acceder a este perfil.',
      ),
      '23514' => ValidationFailure('Datos inválidos: ${e.message}'),
      _ => ServerFailure(e.message),
    };
  }
}
