import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/entities/user_session.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/home_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/store_orders_page.dart'
    as orders_page;
import 'package:bebidas_delivery_app/features/orders/presentation/routes/orders_routes.dart';
import 'package:bebidas_delivery_app/features/pricing/domain/entities/quantity_pricing_tier.dart';
import 'package:bebidas_delivery_app/features/products/domain/entities/product.dart';
import 'package:bebidas_delivery_app/features/products/domain/repositories/product_repository.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/domain/repositories/store_repository.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/product_editor_page.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/store_config_page.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/store_management_page.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/store_orders_page.dart'
    as stores_orders_page;
import 'package:bebidas_delivery_app/features/stores/presentation/routes/stores_routes.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';

void main() {
  final storeSession = UserSession(
    userId: 'seed-store',
    email: 'comercio@demo.com',
    token: 'token-stage4',
    user: AppUser(
      id: 'seed-store',
      email: 'comercio@demo.com',
      name: 'La Esquina Bebidas',
      role: UserRole.store,
      createdAt: DateTime(2026, 11, 1),
    ),
  );

  const sampleStore = Store(
    id: 'store-001',
    ownerId: 'seed-store',
    name: 'La Esquina Bebidas',
    description: 'Bebidas frías y retornables',
    address: 'Av. Colón 1250',
    phone: '+593 99 000 0120',
    isOpen: true,
    hasOwnDelivery: true,
    allowsExternalDelivery: true,
    allowsPickup: true,
    openingHours: {'monday': '10:00-23:00'},
  );

  const sampleProduct = Product(
    id: 'prod-cola-2l',
    storeId: 'store-001',
    name: 'Coca-Cola retornable 2 L',
    description: 'Botella retornable de 2 litros',
    basePrice: 2.80,
    isAvailable: true,
    isReturnableContainer: true,
    containerDepositPrice: 0.50,
    quantityTiers: [QuantityPricingTier(minQuantity: 6, unitPrice: 2.40)],
  );

  const outOfStockProduct = Product(
    id: 'prod-hielo-2kg',
    storeId: 'store-001',
    name: 'Hielo en bolsa 2 kg',
    basePrice: 1.80,
    isAvailable: false,
  );

  setUp(() async {
    sl.reset();
    AppRouter.registerModules([AuthRoutes(), StoresRoutes(), OrdersRoutes()]);
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      OrdersDi(),
    ]);
  });

  group('Stage 4 · Store Panel, Catalog, Product Editor, Config & Orders', () {
    testWidgets(
      'STORE-01 renders KPIs, toggles open status and opens catalog',
      (tester) async {
        final storeRepo = sl.get<StoreRepository>();
        final productRepo = sl.get<ProductRepository>();
        await storeRepo.createStore(sampleStore);
        await productRepo.createProduct(sampleProduct);
        await sl.get<AuthController>().login(
          LoginRequest(email: 'comercio@demo.com', password: 'comercio123'),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            routes: Map<String, WidgetBuilder>.from(AppRouter.routes)
              ..remove('/'),
            home: HomePage(session: storeSession),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('STORE-01 · PANEL DEL COMERCIO'), findsOneWidget);
        expect(find.text('La Esquina Bebidas'), findsOneWidget);
        expect(find.byKey(const Key('store-kpi-pending')), findsOneWidget);
        expect(find.byKey(const Key('store-kpi-in-progress')), findsOneWidget);

        final storeSwitch = find.byType(Switch);
        await tester.ensureVisible(storeSwitch);
        await tester.tap(storeSwitch);
        await tester.pumpAndSettle();
        final updatedStore = (await storeRepo.getStoreById('store-001'))
            .dataOrNull;
        expect(updatedStore?.isOpen, isFalse);

        final catalogBtn = find.byKey(
          const Key('store-dashboard-view-catalog'),
        );
        await tester.ensureVisible(catalogBtn);
        await tester.tap(catalogBtn);
        await tester.pumpAndSettle();

        expect(find.text('Tu catálogo'), findsOneWidget);
        expect(find.text('Coca-Cola retornable 2 L'), findsOneWidget);
      },
    );

    testWidgets(
      'STORE-02 configures missing store via STORE-05 and edits product via STORE-03',
      (tester) async {
        final storeRepo = sl.get<StoreRepository>();
        final productRepo = sl.get<ProductRepository>();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StoreManagementPage(session: storeSession),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Configura tu comercio'), findsOneWidget);
        await tester.tap(find.text('Configurar comercio'));
        await tester.pumpAndSettle();

        expect(find.text('STORE-05 · BEBIDAS DELIVERY'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('store-config-name-field')),
          'Bodega Central',
        );
        await tester.enterText(
          find.byKey(const Key('store-config-address-field')),
          'Av. 4 de Noviembre',
        );
        await tester.tap(find.byKey(const Key('store-config-save-button')));
        await tester.pumpAndSettle();

        expect(find.text('Bodega Central'), findsOneWidget);
        final stores = (await storeRepo.getStores()).dataOrNull ?? const [];
        expect(stores, hasLength(1));

        // Add a new product via STORE-03
        await tester.tap(find.byKey(const Key('store-add-product-button')));
        await tester.pumpAndSettle();

        expect(find.text('Nuevo producto'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('product-editor-name-field')),
          'Agua con Gas 1 L',
        );
        await tester.enterText(
          find.byKey(const Key('product-editor-price-field')),
          '1.50',
        );
        final returnableSwitch = find.byKey(
          const Key('product-editor-returnable-switch'),
        );
        await tester.ensureVisible(returnableSwitch);
        await tester.tap(returnableSwitch);
        await tester.pumpAndSettle();
        final depositField = find.byKey(
          const Key('product-editor-deposit-field'),
        );
        await tester.ensureVisible(depositField);
        await tester.enterText(depositField, '0.40');
        final tierQtyField = find.byKey(
          const Key('product-editor-tier-qty-field'),
        );
        await tester.ensureVisible(tierQtyField);
        await tester.enterText(tierQtyField, '6');
        final tierPriceField = find.byKey(
          const Key('product-editor-tier-price-field'),
        );
        await tester.ensureVisible(tierPriceField);
        await tester.enterText(tierPriceField, '1.25');
        await tester.tap(find.byKey(const Key('product-editor-save-button')));
        await tester.pumpAndSettle();

        expect(find.text('Agua con Gas 1 L'), findsOneWidget);
        final createdProducts = (await productRepo.getProductsByStore(
          stores.first.id,
        )).dataOrNull!;
        expect(createdProducts, hasLength(1));
        final createdId = createdProducts.single.id;
        expect(createdProducts.single.isReturnableContainer, isTrue);
        expect(createdProducts.single.containerDepositPrice, 0.40);
        expect(createdProducts.single.priceRules.single.minQuantity, 6);

        // Edit existing product and verify ID preservation
        final editFinder = find.byKey(Key('store-edit-product-$createdId'));
        await tester.ensureVisible(editFinder);
        await tester.tap(editFinder);
        await tester.pumpAndSettle();

        expect(find.text('Editar producto'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('product-editor-name-field')),
          'Agua con Gas 1 L Premium',
        );
        await tester.tap(find.byKey(const Key('product-editor-save-button')));
        await tester.pumpAndSettle();

        expect(find.text('Agua con Gas 1 L Premium'), findsOneWidget);
        final afterEdit = (await productRepo.getProductsByStore(
          stores.first.id,
        )).dataOrNull!;
        expect(afterEdit, hasLength(1));
        expect(afterEdit.single.id, createdId);
      },
    );

    testWidgets('STORE-03 keeps values on validation failure without popping', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProductEditorPage(storeId: 'store-001'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('product-editor-name-field')),
        'Producto Incompleto',
      );
      await tester.tap(find.byKey(const Key('product-editor-save-button')));
      await tester.pumpAndSettle();

      expect(find.text('Editar producto'), findsNothing);
      expect(find.text('Nuevo producto'), findsOneWidget);
      expect(
        find.text('Ingresa un precio base válido en USD.'),
        findsOneWidget,
      );
      expect(find.text('Producto Incompleto'), findsOneWidget);
    });

    testWidgets(
      'STORE-04 filters queue, shows breakdown and rejects with mandatory reason',
      (tester) async {
        final orderRepo = sl.get<OrderRepository>();
        await orderRepo.createOrder(
          Order(
            id: 'ORD-S4-1',
            customerId: 'Lucía Fernández',
            storeId: 'seed-store',
            status: OrderStatus.created,
            deliveryMethod: OrderDeliveryMethod.externalDelivery,
            deliveryMode: DeliveryMode.externalDriver,
            paymentMethod: PaymentMethod.cash,
            deliveryAddress: 'San Martín 845',
            createdAt: DateTime(2026, 11, 16, 18, 32),
            items: const [
              OrderItem(
                productId: 'prod-1',
                productName: 'Coca-Cola retornable 2 L',
                frozenUnitPrice: 2.80,
                quantity: 2,
              ),
            ],
            missingContainersFee: 1.00,
            deliveryFee: 1.50,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: orders_page.StoreOrdersPage(session: storeSession),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pedido #ORD-S4-1'), findsOneWidget);
        expect(
          find.text(
            'Después de aceptar: se habilita entrega externa. Nunca antes.',
          ),
          findsOneWidget,
        );
        expect(find.text('\$8.10 USD'), findsOneWidget);

        final rejectBtn = find.text('Rechazar');
        await tester.ensureVisible(rejectBtn);
        await tester.tap(rejectBtn);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Sin stock disponible');
        await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
        await tester.pumpAndSettle();

        expect(
          find.text('Motivo de rechazo: Sin stock disponible'),
          findsOneWidget,
        );
      },
    );
  });

  group('Stage 4 · Responsive 320px Validation', () {
    testWidgets('all store screens adapt to 320x568 with 1.35x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storeRepo = sl.get<StoreRepository>();
      final productRepo = sl.get<ProductRepository>();
      await storeRepo.createStore(sampleStore);
      await productRepo.createProduct(sampleProduct);
      await productRepo.createProduct(outOfStockProduct);

      final pages = <Widget>[
        HomePage(session: storeSession),
        StoreManagementPage(session: storeSession),
        const ProductEditorPage(
          storeId: 'store-001',
          initialProduct: sampleProduct,
        ),
        const StoreConfigPage(initialStore: sampleStore),
        orders_page.StoreOrdersPage(session: storeSession),
        stores_orders_page.StoreOrdersPage(session: storeSession),
      ];

      for (var i = 0; i < pages.length; i++) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('stage4-responsive-$i'),
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(1.35),
              ),
              child: pages[i],
            ),
          ),
        );
        await tester.pumpAndSettle();
        final err = tester.takeException();
        expect(
          err,
          isNull,
          reason: 'Unexpected exception on ${pages[i].runtimeType}: $err',
        );
      }
    });
  });
}
