import '../../../pricing/domain/entities/price_rule.dart';
import '../../../pricing/domain/entities/quantity_pricing_tier.dart';
import '../../domain/entities/product.dart';

/// Convierte entre el JSON de Supabase (tabla `products`) y la entidad [Product].
///
/// Columnas SQL: id, store_id, name, description, base_price, image_url,
///   is_available, is_returnable_container, container_deposit_price,
///   quantity_tiers (jsonb), price_rules (jsonb), created_at, updated_at.
///
/// JSONB quantity_tiers: `[{"minQuantity": 6, "unitPrice": 2.00}, ...]`
/// JSONB price_rules:    `[{"id":"..","productId":"..","minQuantity":12,"unitPrice":1.80,"isActive":true}]`
///
/// Valores monetarios: PostgreSQL `numeric(10,2)` llega como String en el JSON
/// de PostgREST. Se parsea con `double.parse()` en lugar de castear directamente.
class ProductMapper {
  ProductMapper._();

  // ── Nombres de columnas SQL ──────────────────────────────────────────────
  static const _id = 'id';
  static const _storeId = 'store_id';
  static const _name = 'name';
  static const _description = 'description';
  static const _basePrice = 'base_price';
  static const _imageUrl = 'image_url';
  static const _isAvailable = 'is_available';
  static const _isReturnableContainer = 'is_returnable_container';
  static const _containerDepositPrice = 'container_deposit_price';
  static const _quantityTiers = 'quantity_tiers';
  static const _priceRules = 'price_rules';

  // ── Supabase → Dart ──────────────────────────────────────────────────────

  static Product fromJson(Map<String, dynamic> json) => Product(
    id: json[_id] as String,
    storeId: json[_storeId] as String,
    name: json[_name] as String? ?? '',
    description: json[_description] as String? ?? '',
    basePrice: _parseDouble(json[_basePrice]),
    imageUrl: json[_imageUrl] as String?,
    isAvailable: json[_isAvailable] as bool? ?? true,
    isReturnableContainer: json[_isReturnableContainer] as bool? ?? false,
    containerDepositPrice: _parseDouble(json[_containerDepositPrice]),
    quantityTiers: _parseTiers(json[_quantityTiers]),
    priceRules: _parseRules(json[_priceRules], json[_id] as String),
    // returnableContainer no se persiste como tabla separada; es parte del producto.
  );

  // ── Dart → Supabase (INSERT) ──────────────────────────────────────────────

  /// Payload para insertar un producto nuevo.
  /// No incluye `id` (lo genera PostgreSQL).
  ///
  /// Si alguna regla de precio todavía no tiene `productId` real (producto
  /// nuevo), se envía `price_rules` vacío en el INSERT para no persistir
  /// referencias temporales antes de obtener el UUID generado por PostgreSQL.
  static Map<String, dynamic> toInsertJson(Product product) {
    final hasPendingRuleReference = product.priceRules.any(
      (r) => r.productId.trim().isEmpty,
    );
    return {
      _storeId: product.storeId,
      _name: product.name.trim(),
      _description: product.description.trim(),
      _basePrice: product.basePrice,
      if (product.imageUrl != null) _imageUrl: product.imageUrl,
      _isAvailable: product.isAvailable,
      _isReturnableContainer: product.isReturnableContainer,
      _containerDepositPrice: product.containerDepositPrice,
      _quantityTiers: _serializeTiers(product.quantityTiers),
      _priceRules: hasPendingRuleReference
          ? const <Map<String, dynamic>>[]
          : _serializeRules(product.priceRules),
    };
  }

  // ── Dart → Supabase (UPDATE) ──────────────────────────────────────────────

  /// Payload para actualizar un producto existente.
  /// No incluye `id` ni `store_id` (inmutables; RLS lo verifica igualmente).
  static Map<String, dynamic> toUpdateJson(Product product) => {
    _name: product.name.trim(),
    _description: product.description.trim(),
    _basePrice: product.basePrice,
    _imageUrl: product.imageUrl, // null limpia el valor
    _isAvailable: product.isAvailable,
    _isReturnableContainer: product.isReturnableContainer,
    _containerDepositPrice: product.containerDepositPrice,
    _quantityTiers: _serializeTiers(product.quantityTiers),
    _priceRules: _serializeRules(product.priceRules),
  };

  // ── Payload de solo disponibilidad ───────────────────────────────────────

  static Map<String, dynamic> toAvailabilityJson(bool isAvailable) => {
    _isAvailable: isAvailable,
  };

  // ── Payload de solo reglas de precio (con UUID real) ─────────────────────

  /// Serializa las reglas de precio vinculándolas al UUID real generado por
  /// PostgreSQL tras el INSERT del producto.
  static Map<String, dynamic> toPriceRulesJson(
    List<PriceRule> rules, {
    required String productId,
  }) => {_priceRules: _serializeRules(rules, overrideProductId: productId)};

  // ── Conversores de JSONB ──────────────────────────────────────────────────

  /// Parsea la columna `quantity_tiers` (JSONB) a `List<QuantityPricingTier>`.
  ///
  /// Formato esperado: `[{"minQuantity": 6, "unitPrice": 2.00}, ...]`
  /// PostgREST puede devolver el JSONB como `List<dynamic>` cuyos elementos
  /// son `Map<String, dynamic>`.
  static List<QuantityPricingTier> _parseTiers(dynamic raw) {
    if (raw == null) return const [];
    if (raw is! List) return const [];
    final result = <QuantityPricingTier>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final minQty = item['minQuantity'];
      final price = item['unitPrice'];
      if (minQty == null || price == null) continue;
      final minInt = minQty is int ? minQty : int.tryParse(minQty.toString());
      final priceDbl = _parseDouble(price);
      if (minInt == null || minInt <= 0 || !priceDbl.isFinite || priceDbl < 0) {
        continue;
      }
      result.add(QuantityPricingTier(minQuantity: minInt, unitPrice: priceDbl));
    }
    return List.unmodifiable(result);
  }

  /// Parsea la columna `price_rules` (JSONB) a `List<PriceRule>`.
  ///
  /// Formato esperado:
  /// `[{"id":"..","productId":"..","minQuantity":12,"unitPrice":1.80,"isActive":true}]`
  /// Si algún campo requerido falta o es inválido, la regla se omite (tolerante).
  static List<PriceRule> _parseRules(dynamic raw, String productId) {
    if (raw == null) return const [];
    if (raw is! List) return const [];
    final result = <PriceRule>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final id = item['id']?.toString();
      final minQty = item['minQuantity'];
      final price = item['unitPrice'];
      final isActive = item['isActive'] as bool? ?? true;
      if (id == null || id.isEmpty || minQty == null || price == null) continue;
      final minInt = minQty is int ? minQty : int.tryParse(minQty.toString());
      final priceDbl = _parseDouble(price);
      if (minInt == null || minInt <= 0 || !priceDbl.isFinite || priceDbl < 0) {
        continue;
      }
      result.add(
        PriceRule(
          id: id,
          productId: productId,
          minQuantity: minInt,
          unitPrice: priceDbl,
          isActive: isActive,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  /// Serializa `List<QuantityPricingTier>` al formato JSONB esperado por SQL.
  static List<Map<String, dynamic>> _serializeTiers(
    List<QuantityPricingTier> tiers,
  ) => tiers
      .map((t) => {'minQuantity': t.minQuantity, 'unitPrice': t.unitPrice})
      .toList(growable: false);

  /// Serializa `List<PriceRule>` al formato JSONB esperado por SQL.
  static List<Map<String, dynamic>> _serializeRules(
    List<PriceRule> rules, {
    String? overrideProductId,
  }) => rules
      .map(
        (r) => {
          'id': r.id,
          'productId': overrideProductId ?? r.productId,
          'minQuantity': r.minQuantity,
          'unitPrice': r.unitPrice,
          'isActive': r.isActive,
        },
      )
      .toList(growable: false);

  // ── Conversores de tipos primitivos ──────────────────────────────────────

  /// Parsea un valor numérico de SQL `numeric(10,2)`.
  ///
  /// PostgREST puede devolver `numeric` como:
  /// - `String` (caso habitual con tipos estrictos)
  /// - `int` (para valores enteros como 0, 1, 2...)
  /// - `double` (si el driver los convierte)
  /// Devuelve 0.0 en caso de valor nulo o no parseable.
  static double _parseDouble(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? 0.0;
    return 0.0;
  }
}
