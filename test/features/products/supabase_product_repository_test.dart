import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/pricing/domain/entities/price_rule.dart';
import 'package:bebidas_delivery_app/features/pricing/domain/entities/quantity_pricing_tier.dart';
import 'package:bebidas_delivery_app/features/products/application/use_cases/get_store_catalog_use_case.dart';
import 'package:bebidas_delivery_app/features/products/application/use_cases/save_product_use_case.dart';
import 'package:bebidas_delivery_app/features/products/application/use_cases/update_product_availability_use_case.dart';
import 'package:bebidas_delivery_app/features/products/domain/entities/product.dart';
import 'package:bebidas_delivery_app/features/products/infrastructure/mappers/product_mapper.dart';
import 'package:bebidas_delivery_app/features/products/infrastructure/repositories/in_memory_product_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de Products — B.3.5
// Usan InMemoryProductRepository (sin red ni credenciales).
// Cubren:
//   - ProductMapper: fromJson, toInsertJson, toUpdateJson, toAvailabilityJson
//   - Serialización/deserialización de JSONB quantity_tiers y price_rules
//   - Precios decimales desde String y desde double (PostgREST)
//   - is_returnable_container y container_deposit_price
//   - Seguridad: toInsertJson no incluye id; toUpdateJson no incluye store_id
//   - SaveProductUseCase (create + update)
//   - UpdateProductAvailabilityUseCase
//   - GetStoreCatalogUseCase
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── ProductMapper.fromJson ─────────────────────────────────────────────────

  group('ProductMapper.fromJson — campos básicos', () {
    test('mapea todos los campos desde JSON de Supabase', () {
      final p = ProductMapper.fromJson(_fullJson());

      expect(p.id, 'uuid-prod-01');
      expect(p.storeId, 'uuid-store-01');
      expect(p.name, 'Cerveza Pilsen 330 ml');
      expect(p.description, 'Cerveza fría');
      expect(p.basePrice, 2.50);
      expect(p.imageUrl, 'https://cdn.example.com/cerveza.png');
      expect(p.isAvailable, isTrue);
      expect(p.isReturnableContainer, isTrue);
      expect(p.containerDepositPrice, 0.50);
    });

    test('is_available ausente usa true por defecto', () {
      final json = _fullJson()..remove('is_available');
      expect(ProductMapper.fromJson(json).isAvailable, isTrue);
    });

    test('is_returnable_container ausente usa false por defecto', () {
      final json = _fullJson()..remove('is_returnable_container');
      expect(ProductMapper.fromJson(json).isReturnableContainer, isFalse);
    });

    test('image_url nula se acepta', () {
      final json = _fullJson()..['image_url'] = null;
      expect(ProductMapper.fromJson(json).imageUrl, isNull);
    });
  });

  // ── ProductMapper — precios decimales (numeric PostgreSQL) ─────────────────

  group(
    'ProductMapper — precios decimales (numeric → String en PostgREST)',
    () {
      test('parsea base_price como String (formato PostgREST habitual)', () {
        final json = _fullJson()..['base_price'] = '2.50';
        expect(ProductMapper.fromJson(json).basePrice, 2.50);
      });

      test('parsea base_price como double', () {
        final json = _fullJson()..['base_price'] = 2.50;
        expect(ProductMapper.fromJson(json).basePrice, 2.50);
      });

      test('parsea base_price como int', () {
        final json = _fullJson()..['base_price'] = 3;
        expect(ProductMapper.fromJson(json).basePrice, 3.0);
      });

      test('base_price nulo devuelve 0.0', () {
        final json = _fullJson()..['base_price'] = null;
        expect(ProductMapper.fromJson(json).basePrice, 0.0);
      });

      test('container_deposit_price como String', () {
        final json = _fullJson()..['container_deposit_price'] = '0.50';
        expect(ProductMapper.fromJson(json).containerDepositPrice, 0.50);
      });
    },
  );

  // ── ProductMapper — JSONB quantity_tiers ──────────────────────────────────

  group('ProductMapper — quantity_tiers JSONB', () {
    test('deserializa lista de tramos correctamente', () {
      final json = _fullJson();
      json['quantity_tiers'] = [
        {'minQuantity': 6, 'unitPrice': 2.20},
        {'minQuantity': 12, 'unitPrice': 2.00},
      ];
      final tiers = ProductMapper.fromJson(json).quantityTiers;
      expect(tiers, hasLength(2));
      expect(tiers[0].minQuantity, 6);
      expect(tiers[0].unitPrice, 2.20);
      expect(tiers[1].minQuantity, 12);
      expect(tiers[1].unitPrice, 2.00);
    });

    test('lista vacía devuelve lista vacía', () {
      final json = _fullJson()..['quantity_tiers'] = <dynamic>[];
      expect(ProductMapper.fromJson(json).quantityTiers, isEmpty);
    });

    test('null devuelve lista vacía', () {
      final json = _fullJson()..['quantity_tiers'] = null;
      expect(ProductMapper.fromJson(json).quantityTiers, isEmpty);
    });

    test('tramo con minQuantity 0 se omite (inválido)', () {
      final json = _fullJson();
      json['quantity_tiers'] = [
        {'minQuantity': 0, 'unitPrice': 1.0},
      ];
      expect(ProductMapper.fromJson(json).quantityTiers, isEmpty);
    });

    test('tramo con precio negativo se omite', () {
      final json = _fullJson();
      json['quantity_tiers'] = [
        {'minQuantity': 6, 'unitPrice': -1.0},
      ];
      expect(ProductMapper.fromJson(json).quantityTiers, isEmpty);
    });

    test('unitPrice como String se parsea correctamente', () {
      final json = _fullJson();
      json['quantity_tiers'] = [
        {'minQuantity': 6, 'unitPrice': '2.20'},
      ];
      final tiers = ProductMapper.fromJson(json).quantityTiers;
      expect(tiers.first.unitPrice, 2.20);
    });

    test('serializa tramos a formato JSONB', () {
      final product = _sampleProductWithTiers();
      final payload = ProductMapper.toInsertJson(product);
      final tiers = payload['quantity_tiers'] as List;
      expect(tiers, hasLength(1));
      expect(tiers[0]['minQuantity'], 6);
      expect(tiers[0]['unitPrice'], 2.20);
    });
  });

  // ── ProductMapper — JSONB price_rules ─────────────────────────────────────

  group('ProductMapper — price_rules JSONB', () {
    test('deserializa reglas de precio correctamente', () {
      final json = _fullJson();
      json['price_rules'] = [
        {
          'id': 'rule-01',
          'productId': 'uuid-prod-01',
          'minQuantity': 12,
          'unitPrice': 1.80,
          'isActive': true,
        },
      ];
      final rules = ProductMapper.fromJson(json).priceRules;
      expect(rules, hasLength(1));
      expect(rules[0].id, 'rule-01');
      expect(rules[0].productId, 'uuid-prod-01');
      expect(rules[0].minQuantity, 12);
      expect(rules[0].unitPrice, 1.80);
      expect(rules[0].isActive, isTrue);
    });

    test('lista vacía devuelve lista vacía', () {
      final json = _fullJson()..['price_rules'] = <dynamic>[];
      expect(ProductMapper.fromJson(json).priceRules, isEmpty);
    });

    test('null devuelve lista vacía', () {
      final json = _fullJson()..['price_rules'] = null;
      expect(ProductMapper.fromJson(json).priceRules, isEmpty);
    });

    test('regla con id vacío se omite', () {
      final json = _fullJson();
      json['price_rules'] = [
        {
          'id': '',
          'productId': 'uuid-prod-01',
          'minQuantity': 6,
          'unitPrice': 2.0,
        },
      ];
      expect(ProductMapper.fromJson(json).priceRules, isEmpty);
    });

    test('isActive ausente usa true por defecto', () {
      final json = _fullJson();
      json['price_rules'] = [
        {
          'id': 'r1',
          'productId': 'uuid-prod-01',
          'minQuantity': 6,
          'unitPrice': 2.0,
        },
      ];
      final rules = ProductMapper.fromJson(json).priceRules;
      expect(rules.first.isActive, isTrue);
    });

    test('serializa reglas al formato JSONB con todos los campos', () {
      final product = _sampleProductWithRules();
      final payload = ProductMapper.toInsertJson(product);
      final rules = payload['price_rules'] as List;
      expect(rules, hasLength(1));
      expect(rules[0]['id'], 'rule-01');
      expect(rules[0]['productId'], 'uuid-prod-01');
      expect(rules[0]['isActive'], isTrue);
    });
  });

  // ── ProductMapper — toInsertJson ───────────────────────────────────────────

  group('ProductMapper.toInsertJson', () {
    test('no incluye id (lo genera PostgreSQL)', () {
      final payload = ProductMapper.toInsertJson(_sampleProduct());
      expect(
        payload.containsKey('id'),
        isFalse,
        reason: 'id lo genera gen_random_uuid() en Supabase',
      );
    });

    test('incluye store_id requerido para INSERT', () {
      final payload = ProductMapper.toInsertJson(_sampleProduct());
      expect(payload['store_id'], 'uuid-store-01');
    });

    test('image_url nula omite la clave del payload', () {
      final p = const Product(
        id: '',
        storeId: 'uuid-store-01',
        name: 'Sin imagen',
        basePrice: 1.0,
      );
      final payload = ProductMapper.toInsertJson(p);
      expect(payload.containsKey('image_url'), isFalse);
    });
  });

  // ── ProductMapper — toUpdateJson ───────────────────────────────────────────

  group('ProductMapper.toUpdateJson', () {
    test('no incluye id', () {
      expect(
        ProductMapper.toUpdateJson(_sampleProduct()).containsKey('id'),
        isFalse,
      );
    });

    test('no incluye store_id (protegido por RLS)', () {
      final payload = ProductMapper.toUpdateJson(_sampleProduct());
      expect(
        payload.containsKey('store_id'),
        isFalse,
        reason: 'store_id es inmutable en UPDATE por RLS',
      );
    });

    test('incluye todos los campos editables', () {
      final payload = ProductMapper.toUpdateJson(_sampleProduct());
      for (final key in [
        'name',
        'description',
        'base_price',
        'is_available',
        'is_returnable_container',
        'container_deposit_price',
        'quantity_tiers',
        'price_rules',
      ]) {
        expect(payload.containsKey(key), isTrue, reason: 'falta $key');
      }
    });

    test('image_url null limpia el valor en BD', () {
      final p = const Product(
        id: 'p1',
        storeId: 's1',
        name: 'X',
        basePrice: 1.0,
      );
      final payload = ProductMapper.toUpdateJson(p);
      // null en el payload le dice a Supabase que limpie la columna
      expect(payload['image_url'], isNull);
    });
  });

  // ── ProductMapper — toAvailabilityJson ────────────────────────────────────

  group('ProductMapper.toAvailabilityJson', () {
    test('solo contiene is_available', () {
      expect(
        ProductMapper.toAvailabilityJson(true),
        equals({'is_available': true}),
      );
      expect(
        ProductMapper.toAvailabilityJson(false),
        equals({'is_available': false}),
      );
    });
  });

  // ── Casos de uso con InMemory ─────────────────────────────────────────────

  group('SaveProductUseCase (InMemory)', () {
    late InMemoryProductRepository repo;
    late SaveProductUseCase save;

    setUp(() {
      repo = InMemoryProductRepository();
      save = SaveProductUseCase(repo);
    });

    test('crea producto básico', () async {
      final r = await save(_sampleProduct());
      expect(r.isSuccess, isTrue);
      expect(r.dataOrNull?.name, 'Cerveza Pilsen 330 ml');
    });

    test('actualiza producto existente', () async {
      await save(_sampleProduct());
      final r = await save(
        const Product(
          id: 'uuid-prod-01',
          storeId: 'uuid-store-01',
          name: 'Cerveza Pilsen 500 ml',
          basePrice: 3.00,
        ),
      );
      expect(r.dataOrNull?.name, 'Cerveza Pilsen 500 ml');
    });

    test('crea producto con tramos de precio', () async {
      final r = await save(_sampleProductWithTiers());
      expect(r.isSuccess, isTrue);
      expect(r.dataOrNull?.quantityTiers, hasLength(1));
    });

    test('crea producto con envase retornable', () async {
      final r = await save(
        const Product(
          id: 'uuid-prod-02',
          storeId: 'uuid-store-01',
          name: 'Botella retornable',
          basePrice: 2.0,
          isReturnableContainer: true,
          containerDepositPrice: 1.0,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.dataOrNull?.isReturnableContainer, isTrue);
      expect(r.dataOrNull?.containerDepositPrice, 1.0);
    });

    test('rechaza precio negativo', () async {
      final r = await save(
        const Product(id: 'p', storeId: 's', name: 'X', basePrice: -1.0),
      );
      expect(r.isFailure, isTrue);
    });

    test('rechaza storeId vacío', () async {
      final r = await save(
        const Product(id: 'p', storeId: '', name: 'X', basePrice: 1.0),
      );
      expect(r.isFailure, isTrue);
    });

    test('rechaza nombre vacío', () async {
      final r = await save(
        const Product(id: 'p', storeId: 's', name: '', basePrice: 1.0),
      );
      expect(r.isFailure, isTrue);
    });

    test('rechaza depósito cero para envase retornable', () async {
      final r = await save(
        const Product(
          id: 'p',
          storeId: 's',
          name: 'Botella',
          basePrice: 1.0,
          isReturnableContainer: true,
          containerDepositPrice: 0.0,
        ),
      );
      expect(r.isFailure, isTrue);
    });
  });

  group('UpdateProductAvailabilityUseCase (InMemory)', () {
    test('cambia is_available a false', () async {
      final repo = InMemoryProductRepository();
      await SaveProductUseCase(repo)(_sampleProduct());
      await UpdateProductAvailabilityUseCase(repo)(
        productId: 'uuid-prod-01',
        isAvailable: false,
      );
      final p = (await repo.getProductById('uuid-prod-01')).dataOrNull!;
      expect(p.isAvailable, isFalse);
    });

    test('falla con id vacío', () async {
      final repo = InMemoryProductRepository();
      final r = await UpdateProductAvailabilityUseCase(repo)(
        productId: '',
        isAvailable: true,
      );
      expect(r.isFailure, isTrue);
    });
  });

  group('GetStoreCatalogUseCase (InMemory)', () {
    test('devuelve solo productos disponibles por defecto', () async {
      final repo = InMemoryProductRepository();
      final save = SaveProductUseCase(repo);
      await save(_sampleProduct());
      await save(
        const Product(
          id: 'p2',
          storeId: 'uuid-store-01',
          name: 'No disponible',
          basePrice: 1.0,
          isAvailable: false,
        ),
      );
      final r = await GetStoreCatalogUseCase(repo)(storeId: 'uuid-store-01');
      expect(r.dataOrNull, hasLength(1));
      expect(r.dataOrNull!.first.name, 'Cerveza Pilsen 330 ml');
    });

    test('devuelve todos los productos con availableOnly=false', () async {
      final repo = InMemoryProductRepository();
      final save = SaveProductUseCase(repo);
      await save(_sampleProduct());
      await save(
        const Product(
          id: 'p2',
          storeId: 'uuid-store-01',
          name: 'No disponible',
          basePrice: 1.0,
          isAvailable: false,
        ),
      );
      final r = await GetStoreCatalogUseCase(repo)(
        storeId: 'uuid-store-01',
        availableOnly: false,
      );
      expect(r.dataOrNull, hasLength(2));
    });

    test('falla con storeId vacío', () async {
      final repo = InMemoryProductRepository();
      final r = await GetStoreCatalogUseCase(repo)(storeId: '');
      expect(r.isFailure, isTrue);
    });
  });
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Map<String, dynamic> _fullJson() => {
  'id': 'uuid-prod-01',
  'store_id': 'uuid-store-01',
  'name': 'Cerveza Pilsen 330 ml',
  'description': 'Cerveza fría',
  'base_price': 2.50,
  'image_url': 'https://cdn.example.com/cerveza.png',
  'is_available': true,
  'is_returnable_container': true,
  'container_deposit_price': 0.50,
  'quantity_tiers': <dynamic>[],
  'price_rules': <dynamic>[],
  'created_at': '2026-01-01T00:00:00.000Z',
  'updated_at': '2026-01-01T00:00:00.000Z',
};

Product _sampleProduct() => const Product(
  id: 'uuid-prod-01',
  storeId: 'uuid-store-01',
  name: 'Cerveza Pilsen 330 ml',
  description: 'Cerveza fría',
  basePrice: 2.50,
  imageUrl: 'https://cdn.example.com/cerveza.png',
  isAvailable: true,
  isReturnableContainer: false,
  containerDepositPrice: 0.0,
);

Product _sampleProductWithTiers() => const Product(
  id: 'uuid-prod-01',
  storeId: 'uuid-store-01',
  name: 'Cerveza 330 ml',
  basePrice: 2.50,
  quantityTiers: [QuantityPricingTier(minQuantity: 6, unitPrice: 2.20)],
);

Product _sampleProductWithRules() => const Product(
  id: 'uuid-prod-01',
  storeId: 'uuid-store-01',
  name: 'Cerveza 330 ml',
  basePrice: 2.50,
  priceRules: [
    PriceRule(
      id: 'rule-01',
      productId: 'uuid-prod-01',
      minQuantity: 12,
      unitPrice: 1.80,
    ),
  ],
);
