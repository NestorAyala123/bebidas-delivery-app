import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../domain/entities/product.dart';
import '../../domain/errors/partial_product_save_failure.dart';
import '../../domain/repositories/product_repository.dart';
import '../mappers/product_mapper.dart';

/// Implementación de [ProductRepository] sobre la tabla `products` de Supabase.
///
/// Restricciones RLS activas:
/// - SELECT (público): `auth.uid() IS NOT NULL AND is_available = true`.
/// - SELECT (dueño):   el usuario con `stores.owner_id = auth.uid()` ve todos
///   sus productos, incluidos los no disponibles.
/// - INSERT: solo si `stores.owner_id = auth.uid()` para el `store_id`.
/// - UPDATE: solo si `stores.owner_id = auth.uid()` para el `store_id`.
///
/// [getProductsByStore] intenta listar todos los productos de una tienda.
/// Si el usuario autenticado es el dueño de la tienda verá todos; si es
/// cliente, solo verá los disponibles (política de lectura pública).
///
/// [getProductById] puede devolver `NotFoundFailure` si el producto existe
/// pero no es visible para el usuario actual (RLS lo filtra).
class SupabaseProductRepository implements ProductRepository {
  final SupabaseClient _client;

  const SupabaseProductRepository(this._client);

  static const _table = 'products';

  // ── Lectura ───────────────────────────────────────────────────────────────

  @override
  Future<Result<Product, Failure>> getProductById(String id) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('id', id)
          .maybeSingle();
      if (data == null) {
        return const FailureResult(NotFoundFailure('Producto no encontrado.'));
      }
      return Success(ProductMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<List<Product>, Failure>> getProductsByStore(
    String storeId,
  ) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('store_id', storeId)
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
  Future<Result<List<Product>, Failure>> getAvailableProducts(
    String storeId,
  ) async {
    try {
      final data = await _client
          .from(_table)
          .select()
          .eq('store_id', storeId)
          .eq('is_available', true)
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

  // ── Escritura ─────────────────────────────────────────────────────────────

  @override
  Future<Result<Product, Failure>> createProduct(Product product) async {
    try {
      final hasPendingRuleReference = product.priceRules.any(
        (rule) => rule.productId.trim().isEmpty,
      );
      final payload = ProductMapper.toInsertJson(product);
      final data = await _client.from(_table).insert(payload).select().single();

      final createdProduct = ProductMapper.fromJson(data);

      // Si había reglas pendientes de UUID real, las vinculamos ahora con el
      // id generado por PostgreSQL antes de devolver el producto creado.
      if (hasPendingRuleReference && product.priceRules.isNotEmpty) {
        final createdId = createdProduct.id;
        try {
          final updatedData = await _client
              .from(_table)
              .update(
                ProductMapper.toPriceRulesJson(
                  product.priceRules,
                  productId: createdId,
                ),
              )
              .eq('id', createdId)
              .select()
              .single();
          return Success(ProductMapper.fromJson(updatedData));
        } on PostgrestException catch (e) {
          final cause = _mapError(e);
          return FailureResult(_partialSaveFailure(createdProduct, cause));
        } on SocketException {
          return FailureResult(
            _partialSaveFailure(createdProduct, const NetworkFailure()),
          );
        } catch (e) {
          return FailureResult(
            _partialSaveFailure(createdProduct, ServerFailure(e.toString())),
          );
        }
      }

      return Success(createdProduct);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<Product, Failure>> updateProduct(Product product) async {
    try {
      final payload = ProductMapper.toUpdateJson(product);
      final data = await _client
          .from(_table)
          .update(payload)
          .eq('id', product.id)
          .select()
          .single();
      return Success(ProductMapper.fromJson(data));
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Result<void, Failure>> updateStockStatus(
    String productId,
    bool isAvailable,
  ) async {
    try {
      await _client
          .from(_table)
          .update(ProductMapper.toAvailabilityJson(isAvailable))
          .eq('id', productId);
      return const Success(null);
    } on PostgrestException catch (e) {
      return FailureResult(_mapError(e));
    } on SocketException {
      return const FailureResult(NetworkFailure());
    } catch (e) {
      return FailureResult(ServerFailure(e.toString()));
    }
  }

  // ── Utilidades ────────────────────────────────────────────────────────────

  PartialProductSaveFailure _partialSaveFailure(
    Product createdProduct,
    Failure cause,
  ) => PartialProductSaveFailure(
    createdProduct: createdProduct,
    cause: cause,
    message:
        'El producto se creó correctamente, pero falló el guardado de las '
        'reglas de precio (${cause.message}). Pulsa guardar nuevamente para '
        'reintentar sin crear duplicados.',
  );

  List<Product> _mapList(List<dynamic> data) => data
      .map((row) => ProductMapper.fromJson(row as Map<String, dynamic>))
      .toList(growable: false);

  Failure _mapError(PostgrestException e) => switch (e.code) {
    'PGRST116' => const NotFoundFailure('Producto no encontrado.'),
    '42501' => const UnauthorizedFailure(
      'No tienes permiso para esta operación.',
    ),
    '22P02' => const ValidationFailure(
      'El identificador del producto no tiene un formato UUID válido.',
    ),
    '23505' => const BusinessRuleFailure(
      'Ya existe un producto con ese identificador.',
    ),
    '23514' => ValidationFailure(
      'Los datos del producto no cumplen las restricciones: '
      '${e.message}',
    ),
    _ => ServerFailure(e.message),
  };
}
