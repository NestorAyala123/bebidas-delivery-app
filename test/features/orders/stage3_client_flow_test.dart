import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/entities/user_session.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/home_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/cart/di/cart_di.dart';
import 'package:bebidas_delivery_app/features/cart/domain/entities/cart.dart';
import 'package:bebidas_delivery_app/features/cart/domain/entities/cart_item.dart';
import 'package:bebidas_delivery_app/features/cart/domain/repositories/cart_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/controllers/order_flow_controller.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/checkout_page.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/mis_pedidos_page.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/order_summary_page.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/orders_history_page.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/pedido_estado_page.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/routes/orders_routes.dart';
import 'package:bebidas_delivery_app/features/pricing/domain/entities/quantity_pricing_tier.dart';
import 'package:bebidas_delivery_app/features/products/domain/entities/product.dart';
import 'package:bebidas_delivery_app/features/products/domain/repositories/product_repository.dart';
import 'package:bebidas_delivery_app/features/products/presentation/pages/product_detail_page.dart';
import 'package:bebidas_delivery_app/features/products/presentation/pages/store_catalog_page.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/domain/repositories/store_repository.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/client_stores_page.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/routes/stores_routes.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';

void main() {
  final clientSession = UserSession(
    userId: 'customer-demo',
    email: 'cliente@demo.com',
    token: 'token-stage3',
    user: AppUser(
      id: 'customer-demo',
      email: 'cliente@demo.com',
      name: 'Lucía Cliente',
      role: UserRole.client,
      createdAt: DateTime(2026, 11, 1),
    ),
  );

  const sampleStore = Store(
    id: 'store-001',
    name: 'Licorera El Barril',
    description: 'Vinos y cervezas frías',
    address: 'Av. Flavio Reyes, Manta',
    isOpen: true,
    hasOwnDelivery: true,
    allowsExternalDelivery: true,
    allowsPickup: true,
  );

  const otherStore = Store(
    id: 'store-002',
    name: 'Distribuidora La Copa',
    description: 'Cervezas artesanales',
    address: 'Calle 13, Manta',
    isOpen: true,
  );

  const sampleProduct = Product(
    id: 'prod-club-330',
    storeId: 'store-001',
    name: 'Cerveza Club Premium 330 ml',
    description: 'Retornable con descuento por volumen.',
    basePrice: 3.00,
    isAvailable: true,
    isReturnableContainer: true,
    containerDepositPrice: 0.50,
    quantityTiers: [QuantityPricingTier(minQuantity: 6, unitPrice: 2.40)],
  );

  const otherProduct = Product(
    id: 'prod-hielo',
    storeId: 'store-002',
    name: 'Hielo en Cubos 2 kg',
    basePrice: 1.80,
    isAvailable: true,
  );

  Order makeSampleOrder({
    OrderStatus status = OrderStatus.created,
    PaymentMethod? paymentMethod,
  }) {
    return Order(
      id: 'ORD-STAGE3-1',
      customerId: 'customer-demo',
      storeId: 'store-001',
      status: status,
      deliveryMethod: OrderDeliveryMethod.externalDelivery,
      deliveryMode: DeliveryMode.externalDriver,
      paymentMethod: paymentMethod,
      deliveryAddress: 'Av. 4 de Noviembre, Manta',
      createdAt: DateTime(2026, 11, 15, 18, 30),
      items: const [
        OrderItem(
          productId: 'prod-club-330',
          productName: 'Cerveza Club Premium 330 ml',
          frozenUnitPrice: 2.40,
          quantity: 6,
          isReturnable: true,
          containerDepositPrice: 0.50,
        ),
      ],
      missingContainersFee: 1.00,
      deliveryFee: 2.50,
    );
  }

  setUp(() async {
    sl.reset();
    AppRouter.registerModules([AuthRoutes(), StoresRoutes(), OrdersRoutes()]);
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      CartDi(),
      OrdersDi(),
    ]);
  });

  group('Stage 3 · Client Discovery, Catalog, Cart & Tracking', () {
    testWidgets(
      'navigates CLIENT-01 -> CLIENT-02 -> CLIENT-03 -> CLIENT-04 and applies tier + RN07',
      (tester) async {
        final storeRepo = sl.get<StoreRepository>();
        final productRepo = sl.get<ProductRepository>();
        final cartRepo = sl.get<CartRepository>();

        await storeRepo.createStore(sampleStore);
        await storeRepo.createStore(otherStore);
        await productRepo.createProduct(sampleProduct);
        await productRepo.createProduct(otherProduct);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: HomePage(session: clientSession),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('client-home-explore-stores')));
        await tester.pumpAndSettle();

        expect(find.text('Comercios cercanos'), findsOneWidget);
        expect(find.text('Licorera El Barril'), findsOneWidget);

        await tester.tap(find.text('Licorera El Barril'));
        await tester.pumpAndSettle();

        expect(find.text('Catálogo'), findsOneWidget);
        expect(find.text('Cerveza Club Premium 330 ml'), findsOneWidget);

        await tester.tap(find.text('Cerveza Club Premium 330 ml'));
        await tester.pumpAndSettle();

        expect(find.text('\$3.00 USD'), findsOneWidget);
        for (var i = 0; i < 5; i++) {
          await tester.tap(find.byTooltip('Aumentar cantidad'));
          await tester.pump();
        }

        expect(find.text('\$2.40 USD'), findsOneWidget);
        expect(find.text('Precio por volumen aplicado'), findsOneWidget);

        await tester.tap(find.byKey(const Key('product-detail-add-button')));
        await tester.pumpAndSettle();

        final cartRes = await cartRepo.getCart();
        expect(cartRes.dataOrNull?.storeId, 'store-001');
        expect(cartRes.dataOrNull?.totalItemCount, 6);

        // RN07 conflict confirmation when adding from a second store
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.lightTheme,
            home: ProductDetailPage(
              store: otherStore,
              product: otherProduct,
              session: clientSession,
              cartRepository: cartRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('product-detail-add-button')));
        await tester.pumpAndSettle();

        expect(find.text('Cambiar de comercio'), findsOneWidget);
        await tester.tap(find.text('Reemplazar carrito'));
        await tester.pumpAndSettle();

        final replacedCart = (await cartRepo.getCart()).dataOrNull;
        expect(replacedCart?.storeId, 'store-002');
        expect(replacedCart?.totalItemCount, 1);
      },
    );

    testWidgets('CheckoutPage and PedidoEstadoPage update order flow cleanly', (
      tester,
    ) async {
      final orderRepo = sl.get<OrderRepository>();
      final order = makeSampleOrder();
      await orderRepo.createOrder(order);

      final controller = OrderFlowController(orderRepository: orderRepo);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: PedidoEstadoPage(orderId: order.id, controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pedido ORD-STAGE3-1'), findsOneWidget);
      expect(find.text('Seguimiento'), findsOneWidget);

      final editCheckoutButton = find.text('Editar modalidad y método de pago');
      await tester.ensureVisible(editCheckoutButton);
      await tester.tap(editCheckoutButton);
      await tester.pumpAndSettle();

      expect(find.text('Confirmación'), findsOneWidget);
      await tester.ensureVisible(find.text('Efectivo'));
      await tester.tap(find.text('Efectivo'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Confirmar checkout'));
      await tester.tap(find.text('Confirmar checkout'));
      await tester.pumpAndSettle();

      expect(find.text('Checkout completo'), findsOneWidget);
    });
  });

  group('Stage 3 · Responsive 320px Validation', () {
    testWidgets('all client screens adapt to 320x568 with 1.35x text', (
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
      final cartRepo = sl.get<CartRepository>();
      final orderRepo = sl.get<OrderRepository>();

      await storeRepo.createStore(sampleStore);
      await productRepo.createProduct(sampleProduct);

      final populatedCart = const Cart().addItem(
        targetStoreId: sampleStore.id,
        item: CartItem.fromProduct(sampleProduct, quantity: 6),
      );
      await cartRepo.saveCart(populatedCart);

      final sampleOrder = makeSampleOrder(
        status: OrderStatus.inDelivery,
        paymentMethod: PaymentMethod.cash,
      );
      await orderRepo.createOrder(sampleOrder);

      final pages = <Widget>[
        HomePage(session: clientSession),
        ClientStoresPage(session: clientSession),
        StoreCatalogPage(store: sampleStore, session: clientSession),
        ProductDetailPage(
          store: sampleStore,
          product: sampleProduct,
          session: clientSession,
        ),
        OrderSummaryPage(session: clientSession),
        CheckoutPage(order: sampleOrder),
        PedidoEstadoPage(orderId: sampleOrder.id),
        OrdersHistoryPage(session: clientSession),
        const MisPedidosPage(),
      ];

      for (final page in pages) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(1.35),
              ),
              child: page,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });
}
