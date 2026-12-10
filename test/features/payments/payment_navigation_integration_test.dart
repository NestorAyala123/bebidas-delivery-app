import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/entities/user_session.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/delivery/di/delivery_di.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_request.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_status.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/repositories/delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/infrastructure/repositories/mock_delivery_repository.dart';
import 'package:bebidas_delivery_app/features/delivery/presentation/pages/delivery_request_detail_page.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/repositories/order_repository.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/pages/store_orders_page.dart'
    as orders_page;
import 'package:bebidas_delivery_app/features/payments/application/use_cases/submit_payment_use_case.dart';
import 'package:bebidas_delivery_app/features/payments/application/use_cases/verify_payment_use_case.dart';
import 'package:bebidas_delivery_app/features/payments/domain/entities/payment_record.dart';
import 'package:bebidas_delivery_app/features/payments/domain/repositories/payment_repository.dart';
import 'package:bebidas_delivery_app/features/payments/presentation/routes/payments_routes.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/domain/repositories/store_repository.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/store_orders_page.dart'
    as stores_orders_page;
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';

class _InMemoryPaymentRepo implements PaymentRepository {
  final Map<String, PaymentRecord> _byOrder = {};

  void seed(PaymentRecord record) {
    _byOrder[record.orderId] = record;
  }

  @override
  Future<Result<PaymentRecord?, Failure>> getPaymentByOrderId(
    String orderId,
  ) async => Success(_byOrder[orderId]);

  @override
  Future<Result<PaymentRecord, Failure>> submitCashPayment(
    CashPaymentInput input,
  ) async {
    final rec = PaymentRecord(
      id: 'pay-${input.orderId}',
      orderId: input.orderId,
      deliveryRequestId: input.deliveryRequestId,
      submittedBy: input.submittedBy,
      method: PaymentMethod.cash,
      amountCents: input.amountDueCents,
      changeDueCents: input.changeDueCents,
      status: PaymentStatus.submitted,
      createdAt: DateTime(2026, 12, 10),
    );
    _byOrder[input.orderId] = rec;
    return Success(rec);
  }

  @override
  Future<Result<PaymentRecord, Failure>> submitTransferPayment(
    TransferPaymentInput input,
  ) async {
    final rec = PaymentRecord(
      id: 'pay-${input.orderId}',
      orderId: input.orderId,
      deliveryRequestId: input.deliveryRequestId,
      submittedBy: input.submittedBy,
      method: PaymentMethod.transfer,
      amountCents: input.amountCents,
      bankName: input.bankName,
      referenceCode: input.referenceCode,
      status: PaymentStatus.submitted,
      createdAt: DateTime(2026, 12, 10),
    );
    _byOrder[input.orderId] = rec;
    return Success(rec);
  }

  @override
  Future<Result<PaymentRecord, Failure>> confirmPayment({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) async {
    final entry = _byOrder.values.firstWhere((p) => p.id == paymentId);
    final updated = PaymentRecord(
      id: entry.id,
      orderId: entry.orderId,
      deliveryRequestId: entry.deliveryRequestId,
      submittedBy: entry.submittedBy,
      method: entry.method,
      amountCents: entry.amountCents,
      changeDueCents: entry.changeDueCents,
      bankName: entry.bankName,
      referenceCode: entry.referenceCode,
      status: PaymentStatus.paid,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 12),
      notes: notes,
      createdAt: entry.createdAt,
    );
    _byOrder[entry.orderId] = updated;
    return Success(updated);
  }

  @override
  Future<Result<PaymentRecord, Failure>> markUnderReview({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) async {
    final entry = _byOrder.values.firstWhere((p) => p.id == paymentId);
    final updated = PaymentRecord(
      id: entry.id,
      orderId: entry.orderId,
      deliveryRequestId: entry.deliveryRequestId,
      submittedBy: entry.submittedBy,
      method: entry.method,
      amountCents: entry.amountCents,
      changeDueCents: entry.changeDueCents,
      bankName: entry.bankName,
      referenceCode: entry.referenceCode,
      status: PaymentStatus.underReview,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 11),
      notes: notes,
      createdAt: entry.createdAt,
    );
    _byOrder[entry.orderId] = updated;
    return Success(updated);
  }

  @override
  Future<Result<PaymentRecord, Failure>> rejectPayment({
    required String paymentId,
    required String verifiedBy,
    required String reason,
  }) async {
    final entry = _byOrder.values.firstWhere((p) => p.id == paymentId);
    final updated = PaymentRecord(
      id: entry.id,
      orderId: entry.orderId,
      deliveryRequestId: entry.deliveryRequestId,
      submittedBy: entry.submittedBy,
      method: entry.method,
      amountCents: entry.amountCents,
      changeDueCents: entry.changeDueCents,
      bankName: entry.bankName,
      referenceCode: entry.referenceCode,
      status: PaymentStatus.rejected,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 11),
      notes: reason,
      createdAt: entry.createdAt,
    );
    _byOrder[entry.orderId] = updated;
    return Success(updated);
  }
}

void main() {
  late _InMemoryPaymentRepo paymentRepo;

  final storeSession = UserSession(
    userId: 'seed-store',
    email: 'comercio@demo.com',
    token: 'token-store',
    user: AppUser(
      id: 'seed-store',
      email: 'comercio@demo.com',
      name: 'La Esquina Bebidas',
      role: UserRole.store,
      createdAt: DateTime(2026, 11, 1),
    ),
  );

  final driverIdentity = IdentityContract(
    id: 'seed-driver',
    email: 'repartidor@demo.com',
    displayName: 'Martín Repartidor',
    phoneNumber: null,
    role: UserRole.driver,
    isActive: true,
    createdAt: DateTime(2026, 11, 1),
  );

  setUp(() async {
    sl.reset();
    paymentRepo = _InMemoryPaymentRepo();
    sl.registerLazySingleton<DeliveryRepository>(
      () => MockDeliveryRepository(latency: Duration.zero),
    );
    AppRouter.registerModules([PaymentsRoutes()]);
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      OrdersDi(),
      DeliveryDi(),
    ]);
    sl.registerLazySingleton<PaymentRepository>(() => paymentRepo);
    sl.registerFactory(() => GetPaymentByOrderUseCase(paymentRepo));
    sl.registerFactory(() => SubmitCashPaymentUseCase(paymentRepo));
    sl.registerFactory(() => SubmitTransferPaymentUseCase(paymentRepo));
    sl.registerFactory(() => ConfirmPaymentUseCase(paymentRepo));
    sl.registerFactory(() => RejectPaymentUseCase(paymentRepo));
    sl.registerFactory(() => MarkUnderReviewUseCase(paymentRepo));
  });

  testWidgets(
    'DeliveryRequestDetailPage navega a DriverPaymentPage para repartidor asignado',
    (tester) async {
      final orderRepo = sl.get<OrderRepository>();
      await orderRepo.createOrder(
        Order(
          id: 'ord-pay-nav-1',
          customerId: 'seed-client',
          storeId: 'store-001',
          status: OrderStatus.driverAssigned,
          deliveryMode: DeliveryMode.externalDriver,
          deliveryMethod: OrderDeliveryMethod.externalDelivery,
          paymentMethod: PaymentMethod.cash,
          deliveryAddress: 'Calle 10',
          createdAt: DateTime(2026, 12, 10),
          items: const [
            OrderItem(
              productId: 'p1',
              productName: 'Cerveza Pack',
              frozenUnitPrice: 10.00,
              quantity: 2,
            ),
          ],
          deliveryFee: 2.50,
        ),
      );

      final request = DeliveryRequest(
        id: 'dr-pay-nav-1',
        orderId: 'ord-pay-nav-1',
        customerId: 'seed-client',
        storeId: 'seed-store',
        originAddress: 'Av. Colón 100',
        destinationAddress: 'Calle 10',
        referenceFare: 2.50,
        deliveryMode: DeliveryMode.externalDriver,
        isOrderConfirmedByStore: true,
        status: DeliveryStatus.driverAssigned,
        assignedDriverId: 'seed-driver',
        agreedFareInCents: 250,
        createdAt: DateTime(2026, 12, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: DeliveryRequestDetailPage(
            request: request,
            identity: driverIdentity,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final payBtn = find.byKey(const Key('btn-driver-payment'));
      expect(payBtn, findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(payBtn);
      await tester.tap(payBtn);
      await tester.pumpAndSettle();

      expect(find.text('Pedido #ord-pay-nav-1'), findsOneWidget);
      expect(find.text('Total a cobrar: \$22.50 USD'), findsOneWidget);
    },
  );

  testWidgets(
    'orders StoreOrdersPage navega a StorePaymentPage y confirma pago',
    (tester) async {
      await sl.get<StoreRepository>().createStore(
        const Store(
          id: 'store-001',
          ownerId: 'seed-store',
          name: 'La Esquina Bebidas',
          address: 'Av. Colón 1250',
          isOpen: true,
        ),
      );
      await sl.get<OrderRepository>().createOrder(
        Order(
          id: 'ORD-STORE-PAY-1',
          customerId: 'seed-client',
          storeId: 'store-001',
          status: OrderStatus.delivered,
          deliveryMode: DeliveryMode.externalDriver,
          deliveryMethod: OrderDeliveryMethod.externalDelivery,
          paymentMethod: PaymentMethod.transfer,
          deliveryAddress: 'San Martín 845',
          createdAt: DateTime(2026, 12, 10),
          items: const [
            OrderItem(
              productId: 'p1',
              productName: 'Vino Reserva',
              frozenUnitPrice: 18.00,
              quantity: 1,
            ),
          ],
          deliveryFee: 2.00,
        ),
      );
      paymentRepo.seed(
        PaymentRecord(
          id: 'pay-store-1',
          orderId: 'ORD-STORE-PAY-1',
          deliveryRequestId: 'dr-1',
          submittedBy: 'seed-driver',
          method: PaymentMethod.transfer,
          amountCents: 2000,
          bankName: 'Banco Pacífico',
          referenceCode: 'TRF-555',
          status: PaymentStatus.submitted,
          createdAt: DateTime(2026, 12, 10, 9),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: orders_page.StoreOrdersPage(session: storeSession),
        ),
      );
      await tester.pumpAndSettle();

      final manageBtn = find.byKey(
        const Key('store-manage-payment-ORD-STORE-PAY-1'),
      );
      expect(manageBtn, findsOneWidget);
      await tester.ensureVisible(manageBtn);
      await tester.tap(manageBtn);
      await tester.pumpAndSettle();

      expect(find.text('Verificación de pago'), findsOneWidget);
      expect(find.text('Banco Pacífico'), findsOneWidget);
      expect(find.text('TRF-555'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('store-confirm-payment')),
      );
      await tester.tap(find.byKey(const Key('store-confirm-payment')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-approve-payment')));
      await tester.pumpAndSettle();

      expect(find.text('Pagado'), findsOneWidget);
    },
  );

  testWidgets(
    'stores StoreOrdersPage expone Gestionar pago para pedidos confirmados',
    (tester) async {
      await sl.get<StoreRepository>().createStore(
        const Store(
          id: 'store-001',
          ownerId: 'seed-store',
          name: 'La Esquina Bebidas',
          address: 'Av. Colón 1250',
          isOpen: true,
        ),
      );
      await sl.get<OrderRepository>().createOrder(
        Order(
          id: 'ORD-STORES-PAY-1',
          customerId: 'seed-client',
          storeId: 'store-001',
          status: OrderStatus.confirmed,
          deliveryMode: DeliveryMode.externalDriver,
          deliveryMethod: OrderDeliveryMethod.externalDelivery,
          paymentMethod: PaymentMethod.cash,
          deliveryAddress: 'Av. 4 de Noviembre',
          createdAt: DateTime(2026, 12, 10),
          items: const [
            OrderItem(
              productId: 'p1',
              productName: 'Six pack',
              frozenUnitPrice: 9.00,
              quantity: 1,
            ),
          ],
          deliveryFee: 2.00,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: stores_orders_page.StoreOrdersPage(session: storeSession),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(
        const Key('stores-manage-payment-ORD-STORES-PAY-1'),
      );
      expect(btn, findsOneWidget);
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.text('Verificación de pago'), findsOneWidget);
      expect(find.text('Pendiente de pago'), findsOneWidget);
    },
  );

  testWidgets(
    'PaymentsRoutes bloquea acceso por RoleAccessGate si el rol no corresponde',
    (tester) async {
      await sl.get<AuthController>().login(
        LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.pushNamed(
                    context,
                    PaymentsRoutes.storePayment,
                    arguments: const StorePaymentRouteArgs(orderId: 'o1'),
                  ),
                  child: const Text('Abrir pago comercio'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir pago comercio'));
      await tester.pumpAndSettle();

      expect(
        find.text('No tienes permiso para acceder a esta pantalla.'),
        findsOneWidget,
      );
    },
  );
}
