import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/pricing/domain/entities/price_rule.dart';
import 'package:bebidas_delivery_app/features/products/application/use_cases/save_product_use_case.dart';
import 'package:bebidas_delivery_app/features/products/domain/entities/product.dart';
import 'package:bebidas_delivery_app/features/products/domain/errors/partial_product_save_failure.dart';
import 'package:bebidas_delivery_app/features/products/domain/repositories/product_repository.dart';
import 'package:bebidas_delivery_app/features/products/infrastructure/mappers/product_mapper.dart';
import 'package:bebidas_delivery_app/features/products/infrastructure/repositories/in_memory_product_repository.dart';
import 'package:bebidas_delivery_app/features/returnable_containers/domain/entities/returnable_container.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/product_editor_page.dart';

class _SpyProductRepository implements ProductRepository {
  int getByIdCalls = 0;
  int createCalls = 0;
  int updateCalls = 0;
  Product? lastCreated;

  @override
  Future<Result<Product, Failure>> getProductById(String id) async {
    getByIdCalls++;
    return const FailureResult(NotFoundFailure('No encontrado'));
  }

  @override
  Future<Result<Product, Failure>> createProduct(Product product) async {
    createCalls++;
    lastCreated = product;
    const generatedId = '11111111-2222-4333-8444-555555555555';
    return Success(
      Product(
        id: generatedId,
        storeId: product.storeId,
        name: product.name,
        description: product.description,
        basePrice: product.basePrice,
        isAvailable: product.isAvailable,
        imageUrl: product.imageUrl,
        isReturnableContainer: product.isReturnableContainer,
        containerDepositPrice: product.containerDepositPrice,
        quantityTiers: product.quantityTiers,
        priceRules: product.priceRules
            .map(
              (r) => PriceRule(
                id: r.id,
                productId: generatedId,
                minQuantity: r.minQuantity,
                unitPrice: r.unitPrice,
                isActive: r.isActive,
              ),
            )
            .toList(growable: false),
      ),
    );
  }

  @override
  Future<Result<Product, Failure>> updateProduct(Product product) async {
    updateCalls++;
    return Success(product);
  }

  @override
  Future<Result<List<Product>, Failure>> getAvailableProducts(
    String storeId,
  ) async => const Success([]);

  @override
  Future<Result<List<Product>, Failure>> getProductsByStore(
    String storeId,
  ) async => const Success([]);

  @override
  Future<Result<void, Failure>> updateStockStatus(
    String productId,
    bool isAvailable,
  ) async => const Success(null);
}

void main() {
  group('Creación de productos sin UUID temporal', () {
    test('toInsertJson omite id y evita enviar price_rules sin UUID real', () {
      const product = Product(
        id: '',
        storeId: 'store-uuid-01',
        name: 'Cerveza artesanal',
        basePrice: 3.5,
        priceRules: [
          PriceRule(
            id: 'rule-1',
            productId: '',
            minQuantity: 6,
            unitPrice: 3.0,
          ),
        ],
      );

      final payload = ProductMapper.toInsertJson(product);

      expect(payload.containsKey('id'), isFalse);
      expect(payload['price_rules'], isEmpty);
    });

    test('toPriceRulesJson vincula las reglas al UUID real generado', () {
      const realUuid = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
      const rules = [
        PriceRule(id: 'rule-1', productId: '', minQuantity: 6, unitPrice: 3.0),
        PriceRule(id: 'rule-2', productId: '', minQuantity: 12, unitPrice: 2.5),
      ];

      final payload = ProductMapper.toPriceRulesJson(
        rules,
        productId: realUuid,
      );
      final serialized = payload['price_rules'] as List<Map<String, dynamic>>;

      expect(serialized, hasLength(2));
      expect(serialized[0]['productId'], realUuid);
      expect(serialized[1]['productId'], realUuid);
    });

    test('SaveProductUseCase llama createProduct directamente sin getProductById cuando id está vacío', () async {
      final spy = _SpyProductRepository();
      final useCase = SaveProductUseCase(spy);

      final result = await useCase(
        const Product(
          id: '',
          storeId: 'store-uuid-01',
          name: 'Agua mineral 1L',
          basePrice: 1.25,
          priceRules: [
            PriceRule(
              id: 'rule-1',
              productId: '',
              minQuantity: 6,
              unitPrice: 1.0,
            ),
          ],
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(spy.getByIdCalls, 0);
      expect(spy.createCalls, 1);
      expect(spy.updateCalls, 0);
      expect(result.dataOrNull!.id, '11111111-2222-4333-8444-555555555555');
      expect(
        result.dataOrNull!.priceRules.single.productId,
        '11111111-2222-4333-8444-555555555555',
      );
    });

    test('InMemoryProductRepository genera UUIDs distintos y vincula relaciones al crear productos nuevos', () async {
      final repo = InMemoryProductRepository();
      final useCase = SaveProductUseCase(repo);

      final first = await useCase(
        const Product(
          id: '',
          storeId: 'store-uuid-01',
          name: 'Producto 1',
          basePrice: 2.0,
          isReturnableContainer: true,
          containerDepositPrice: 0.5,
          priceRules: [
            PriceRule(
              id: 'rule-1',
              productId: '',
              minQuantity: 6,
              unitPrice: 1.8,
            ),
          ],
          returnableContainer: ReturnableContainer(
            id: '',
            productId: '',
            isReturnable: true,
            depositPrice: 0.5,
          ),
        ),
      );
      final second = await useCase(
        const Product(
          id: '',
          storeId: 'store-uuid-01',
          name: 'Producto 2',
          basePrice: 4.0,
        ),
      );

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      final p1 = first.dataOrNull!;
      final p2 = second.dataOrNull!;
      expect(p1.id, isNotEmpty);
      expect(p2.id, isNotEmpty);
      expect(p1.id, isNot(equals(p2.id)));
      expect(p1.id.startsWith('product-'), isFalse);
      expect(p1.priceRules.single.productId, p1.id);
      expect(p1.returnableContainer!.productId, p1.id);
    });

    testWidgets(
      'ProductEditorPage conserva el UUID real tras PartialProductSaveFailure y reintenta con UPDATE sin duplicar',
      (tester) async {
        final repo = _PartialFailureProductRepository();
        final useCase = SaveProductUseCase(repo);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ProductEditorPage(
              storeId: 'store-uuid-01',
              saveProductUseCase: useCase,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('product-editor-name-field')),
          'Cerveza Pack',
        );
        await tester.enterText(
          find.byKey(const Key('product-editor-price-field')),
          '2.50',
        );
        await tester.enterText(
          find.byKey(const Key('product-editor-tier-qty-field')),
          '6',
        );
        await tester.enterText(
          find.byKey(const Key('product-editor-tier-price-field')),
          '2.10',
        );

        final saveButton = find.byKey(const Key('product-editor-save-button'));
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(repo.createCalls, 1);
        expect(repo.updateCalls, 0);
        expect(find.textContaining('sin duplicarlo'), findsOneWidget);
        expect(find.text('Guardar cambios'), findsOneWidget);

        // Reintento: debe actualizar usando el UUID real sin repetir INSERT.
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(repo.createCalls, 1);
        expect(repo.updateCalls, 1);
        expect(
          repo.lastUpdated!.id,
          _PartialFailureProductRepository.generatedId,
        );
        expect(
          repo.lastUpdated!.priceRules.single.productId,
          _PartialFailureProductRepository.generatedId,
        );
      },
    );
  });
}

class _PartialFailureProductRepository implements ProductRepository {
  static const generatedId = '99999999-8888-4777-8666-555555555555';

  int createCalls = 0;
  int updateCalls = 0;
  Product? _stored;
  Product? lastUpdated;

  @override
  Future<Result<Product, Failure>> getProductById(String id) async {
    if (_stored != null && _stored!.id == id) {
      return Success(_stored!);
    }
    return const FailureResult(NotFoundFailure('No encontrado'));
  }

  @override
  Future<Result<Product, Failure>> createProduct(Product product) async {
    createCalls++;
    _stored = Product(
      id: generatedId,
      storeId: product.storeId,
      name: product.name,
      description: product.description,
      basePrice: product.basePrice,
      isAvailable: product.isAvailable,
      imageUrl: product.imageUrl,
      isReturnableContainer: product.isReturnableContainer,
      containerDepositPrice: product.containerDepositPrice,
    );
    return FailureResult(
      PartialProductSaveFailure(
        createdProduct: _stored!,
        cause: const NetworkFailure(),
      ),
    );
  }

  @override
  Future<Result<Product, Failure>> updateProduct(Product product) async {
    updateCalls++;
    lastUpdated = product;
    _stored = product;
    return Success(product);
  }

  @override
  Future<Result<List<Product>, Failure>> getAvailableProducts(
    String storeId,
  ) async => Success(_stored == null ? const [] : [_stored!]);

  @override
  Future<Result<List<Product>, Failure>> getProductsByStore(
    String storeId,
  ) async => Success(_stored == null ? const [] : [_stored!]);

  @override
  Future<Result<void, Failure>> updateStockStatus(
    String productId,
    bool isAvailable,
  ) async => const Success(null);
}
