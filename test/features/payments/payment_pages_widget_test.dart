import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/delivery/domain/entities/delivery_mode.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_delivery_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_item.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/order_status.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_method.dart';
import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_status.dart';
import 'package:bebidas_delivery_app/features/orders/infrastructure/repositories/in_memory_order_repository.dart';
import 'package:bebidas_delivery_app/features/payments/application/use_cases/submit_payment_use_case.dart';
import 'package:bebidas_delivery_app/features/payments/application/use_cases/verify_payment_use_case.dart';
import 'package:bebidas_delivery_app/features/payments/domain/entities/payment_record.dart';
import 'package:bebidas_delivery_app/features/payments/domain/repositories/payment_repository.dart';
import 'package:bebidas_delivery_app/features/payments/presentation/pages/driver_payment_page.dart';
import 'package:bebidas_delivery_app/features/payments/presentation/pages/store_payment_page.dart';
import 'package:bebidas_delivery_app/features/payments/presentation/widgets/payment_status_chip.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/repositories/in_memory_store_repository.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';

class _FakePaymentRepository implements PaymentRepository {
  PaymentRecord? stored;
  Failure? loadFailure;
  Failure? actionFailure;
  Completer<void>? loadGate;

  _FakePaymentRepository({this.stored, this.loadFailure, this.actionFailure});

  @override
  Future<Result<PaymentRecord?, Failure>> getPaymentByOrderId(
    String orderId,
  ) async {
    if (loadGate != null) {
      await loadGate!.future;
    }
    if (loadFailure != null) {
      return FailureResult(loadFailure!);
    }
    if (stored != null && stored!.orderId == orderId) {
      return Success(stored);
    }
    return const Success(null);
  }

  @override
  Future<Result<PaymentRecord, Failure>> submitCashPayment(
    CashPaymentInput input,
  ) async {
    if (actionFailure != null) return FailureResult(actionFailure!);
    final record = PaymentRecord(
      id: 'pay-cash-1',
      orderId: input.orderId,
      deliveryRequestId: input.deliveryRequestId,
      submittedBy: input.submittedBy,
      method: PaymentMethod.cash,
      amountCents: input.amountDueCents,
      changeDueCents: input.changeDueCents,
      status: PaymentStatus.submitted,
      createdAt: DateTime(2026, 12, 10, 10),
    );
    stored = record;
    return Success(record);
  }

  @override
  Future<Result<PaymentRecord, Failure>> submitTransferPayment(
    TransferPaymentInput input,
  ) async {
    if (actionFailure != null) return FailureResult(actionFailure!);
    final record = PaymentRecord(
      id: 'pay-trf-1',
      orderId: input.orderId,
      deliveryRequestId: input.deliveryRequestId,
      submittedBy: input.submittedBy,
      method: PaymentMethod.transfer,
      amountCents: input.amountCents,
      bankName: input.bankName.trim(),
      referenceCode: input.referenceCode.trim(),
      voucherUrl: input.voucherUrl,
      status: PaymentStatus.submitted,
      createdAt: DateTime(2026, 12, 10, 10),
    );
    stored = record;
    return Success(record);
  }

  @override
  Future<Result<PaymentRecord, Failure>> confirmPayment({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) async {
    if (actionFailure != null) return FailureResult(actionFailure!);
    final current = stored;
    if (current == null || current.id != paymentId) {
      return const FailureResult(NotFoundFailure('Pago no encontrado.'));
    }
    final updated = PaymentRecord(
      id: current.id,
      orderId: current.orderId,
      deliveryRequestId: current.deliveryRequestId,
      submittedBy: current.submittedBy,
      method: current.method,
      amountCents: current.amountCents,
      changeDueCents: current.changeDueCents,
      bankName: current.bankName,
      referenceCode: current.referenceCode,
      voucherUrl: current.voucherUrl,
      status: PaymentStatus.paid,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 10, 15),
      notes: notes,
      createdAt: current.createdAt,
      updatedAt: DateTime(2026, 12, 10, 10, 15),
    );
    stored = updated;
    return Success(updated);
  }

  @override
  Future<Result<PaymentRecord, Failure>> markUnderReview({
    required String paymentId,
    required String verifiedBy,
    String? notes,
  }) async {
    if (actionFailure != null) return FailureResult(actionFailure!);
    final current = stored;
    if (current == null || current.id != paymentId) {
      return const FailureResult(NotFoundFailure('Pago no encontrado.'));
    }
    final updated = PaymentRecord(
      id: current.id,
      orderId: current.orderId,
      deliveryRequestId: current.deliveryRequestId,
      submittedBy: current.submittedBy,
      method: current.method,
      amountCents: current.amountCents,
      changeDueCents: current.changeDueCents,
      bankName: current.bankName,
      referenceCode: current.referenceCode,
      voucherUrl: current.voucherUrl,
      status: PaymentStatus.underReview,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 10, 10),
      notes: notes,
      createdAt: current.createdAt,
      updatedAt: DateTime(2026, 12, 10, 10, 10),
    );
    stored = updated;
    return Success(updated);
  }

  @override
  Future<Result<PaymentRecord, Failure>> rejectPayment({
    required String paymentId,
    required String verifiedBy,
    required String reason,
  }) async {
    if (actionFailure != null) return FailureResult(actionFailure!);
    final current = stored;
    if (current == null || current.id != paymentId) {
      return const FailureResult(NotFoundFailure('Pago no encontrado.'));
    }
    final updated = PaymentRecord(
      id: current.id,
      orderId: current.orderId,
      deliveryRequestId: current.deliveryRequestId,
      submittedBy: current.submittedBy,
      method: current.method,
      amountCents: current.amountCents,
      changeDueCents: current.changeDueCents,
      bankName: current.bankName,
      referenceCode: current.referenceCode,
      voucherUrl: current.voucherUrl,
      status: PaymentStatus.rejected,
      verifiedBy: verifiedBy,
      verifiedAt: DateTime(2026, 12, 10, 10, 12),
      notes: reason,
      createdAt: current.createdAt,
      updatedAt: DateTime(2026, 12, 10, 10, 12),
    );
    stored = updated;
    return Success(updated);
  }
}

IdentityContract _identity(String id, UserRole role) {
  return IdentityContract(
    id: id,
    email: '$id@demo.com',
    displayName: 'Usuario $id',
    phoneNumber: null,
    role: role,
    isActive: true,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

PaymentRecord _buildRecord({
  PaymentStatus status = PaymentStatus.submitted,
  PaymentMethod method = PaymentMethod.cash,
  int amountCents = 1950,
  int? changeDueCents = 50,
  String? bankName,
  String? referenceCode,
  String? notes,
}) {
  return PaymentRecord(
    id: 'p1',
    orderId: 'o1',
    deliveryRequestId: 'dr1',
    submittedBy: 'd1',
    method: method,
    amountCents: amountCents,
    changeDueCents: method == PaymentMethod.cash ? changeDueCents : null,
    bankName: method == PaymentMethod.transfer
        ? (bankName ?? 'Banco Pichincha')
        : null,
    referenceCode: method == PaymentMethod.transfer
        ? (referenceCode ?? 'TRF-001')
        : null,
    status: status,
    notes: notes,
    createdAt: DateTime(2026, 12, 10, 9, 30),
  );
}

void main() {
  group('PaymentStatusChip', () {
    testWidgets('pendiente muestra etiqueta correcta', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PaymentStatusChip(status: PaymentStatus.pending),
          ),
        ),
      );
      expect(find.text('Pendiente de pago'), findsOneWidget);
    });

    testWidgets('submitted muestra "Pago registrado"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PaymentStatusChip(status: PaymentStatus.submitted),
          ),
        ),
      );
      expect(find.text('Pago registrado'), findsOneWidget);
    });

    testWidgets('underReview muestra "En verificación"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PaymentStatusChip(status: PaymentStatus.underReview),
          ),
        ),
      );
      expect(find.text('En verificación'), findsOneWidget);
    });

    testWidgets('paid muestra "Pagado"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PaymentStatusChip(status: PaymentStatus.paid)),
        ),
      );
      expect(find.text('Pagado'), findsOneWidget);
    });

    testWidgets('rejected muestra "Pago rechazado"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PaymentStatusChip(status: PaymentStatus.rejected),
          ),
        ),
      );
      expect(find.text('Pago rechazado'), findsOneWidget);
    });

    testWidgets('refunded muestra "Reembolsado"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PaymentStatusChip(status: PaymentStatus.refunded),
          ),
        ),
      );
      expect(find.text('Reembolsado'), findsOneWidget);
    });
  });

  group('Textos de ayuda', () {
    test('helpText para repartidor: submitted menciona al comercio', () {
      final text = paymentStatusHelpText(PaymentStatus.submitted);
      expect(text, contains('comercio'));
    });

    test('helpText para repartidor: paid menciona confirmación', () {
      final text = paymentStatusHelpText(PaymentStatus.paid);
      expect(
        text.toLowerCase(),
        anyOf(contains('confirm'), contains('completado')),
      );
    });

    test('helpText para repartidor: rejected menciona rechazo', () {
      final text = paymentStatusHelpText(PaymentStatus.rejected);
      expect(text.toLowerCase(), contains('rechaz'));
    });

    test('helpText para comercio: submitted menciona al repartidor', () {
      final text = paymentStatusStoreHelpText(PaymentStatus.submitted);
      expect(text, contains('repartidor'));
    });

    test('helpText para comercio: paid menciona confirmación', () {
      final text = paymentStatusStoreHelpText(PaymentStatus.paid);
      expect(
        text.toLowerCase(),
        anyOf(contains('confirm'), contains('completado')),
      );
    });
  });

  group('PaymentRecord — reglas de UI', () {
    test('isEditableByDriver: false cuando está underReview', () {
      final rec = _buildRecord(status: PaymentStatus.underReview);
      expect(rec.isEditableByDriver, isFalse);
    });

    test('isEditableByDriver: true cuando está submitted', () {
      final rec = _buildRecord(status: PaymentStatus.submitted);
      expect(rec.isEditableByDriver, isTrue);
    });

    test('isEditableByDriver: false cuando está paid', () {
      final rec = _buildRecord(status: PaymentStatus.paid);
      expect(rec.isEditableByDriver, isFalse);
    });
  });

  group('DriverPaymentPage — flujo del repartidor', () {
    Widget buildDriverPage(
      _FakePaymentRepository repo, {
      IdentityContract? identity,
      String driverId = 'd1',
      String? assignedDriverId = 'd1',
      double? orderTotal = 19.50,
      PaymentMethod? expectedMethod,
      InMemoryOrderRepository? orderRepo,
    }) {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        home: DriverPaymentPage(
          orderId: 'o1',
          driverId: driverId,
          deliveryRequestId: 'dr1',
          assignedDriverId: assignedDriverId,
          orderTotal: orderTotal,
          expectedMethod: expectedMethod,
          identity: identity ?? _identity(driverId, UserRole.driver),
          getPaymentByOrderUseCase: GetPaymentByOrderUseCase(repo),
          submitCashPaymentUseCase: SubmitCashPaymentUseCase(repo),
          submitTransferPaymentUseCase: SubmitTransferPaymentUseCase(repo),
          orderRepository: orderRepo,
        ),
      );
    }

    testWidgets('muestra estado de carga y luego formulario de efectivo', (
      tester,
    ) async {
      final repo = _FakePaymentRepository()..loadGate = Completer<void>();

      await tester.pumpWidget(buildDriverPage(repo));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      repo.loadGate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Pedido #o1'), findsOneWidget);
      expect(find.text('Total a cobrar: \$19.50 USD'), findsOneWidget);
      expect(find.byKey(const Key('cash-amount-received')), findsOneWidget);
    });

    testWidgets('muestra estado de error y permite reintentar', (tester) async {
      final repo = _FakePaymentRepository(
        loadFailure: const NetworkFailure('Sin conexión al servidor.'),
      );

      await tester.pumpWidget(buildDriverPage(repo));
      await tester.pumpAndSettle();

      expect(find.text('Sin conexión al servidor.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);

      repo.loadFailure = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cash-amount-received')), findsOneWidget);
    });

    testWidgets(
      'calcula vuelto en tiempo real, valida monto insuficiente y registra efectivo',
      (tester) async {
        final repo = _FakePaymentRepository();
        await tester.pumpWidget(buildDriverPage(repo));
        await tester.pumpAndSettle();

        // Monto menor al total
        await tester.enterText(
          find.byKey(const Key('cash-amount-received')),
          '15.00',
        );
        await tester.pump();
        expect(
          find.text('Faltan \$4.50 USD para cubrir el total.'),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('submit-cash-payment')),
        );
        await tester.tap(find.byKey(const Key('submit-cash-payment')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'El monto recibido debe cubrir el total del pedido (\$19.50).',
          ),
          findsOneWidget,
        );
        expect(repo.stored, isNull);

        // Monto mayor con cálculo de vuelto en vivo
        await tester.enterText(
          find.byKey(const Key('cash-amount-received')),
          '20.00',
        );
        await tester.pump();
        expect(
          find.byKey(const Key('cash-change-due-summary')),
          findsOneWidget,
        );
        expect(find.text('\$0.50 USD'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('submit-cash-payment')),
        );
        await tester.tap(find.byKey(const Key('submit-cash-payment')));
        await tester.pumpAndSettle();

        expect(repo.stored, isNotNull);
        expect(repo.stored!.status, PaymentStatus.submitted);
        expect(repo.stored!.changeDueCents, 50);
        expect(find.text('Pago registrado'), findsOneWidget);
        expect(
          find.text('Pago en efectivo registrado. Vuelto: \$0.50 USD.'),
          findsOneWidget,
        );
        expect(find.text('\$0.50 USD'), findsOneWidget);
      },
    );

    testWidgets(
      'valida campos obligatorios de transferencia, no muestra subida funcional ni confirma pago',
      (tester) async {
        final repo = _FakePaymentRepository();
        await tester.pumpWidget(buildDriverPage(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('payment-method-transfer')));
        await tester.pumpAndSettle();

        // No debe mostrar botón funcional de subida de comprobante ni botones de comercio
        expect(find.textContaining('Subir comprobante'), findsNothing);
        expect(find.byKey(const Key('store-confirm-payment')), findsNothing);
        expect(find.byKey(const Key('store-reject-payment')), findsNothing);

        // Validación banco obligatorio
        await tester.ensureVisible(
          find.byKey(const Key('submit-transfer-payment')),
        );
        await tester.tap(find.byKey(const Key('submit-transfer-payment')));
        await tester.pumpAndSettle();
        expect(
          find.text('Ingresa el banco de la transferencia.'),
          findsOneWidget,
        );

        // Validación referencia obligatoria
        await tester.enterText(
          find.byKey(const Key('transfer-bank')),
          'Banco Pichincha',
        );
        await tester.tap(find.byKey(const Key('submit-transfer-payment')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Ingresa el código o número de referencia de la transferencia.',
          ),
          findsOneWidget,
        );

        // Envío válido: nace en submitted, nunca paid
        await tester.enterText(
          find.byKey(const Key('transfer-reference')),
          'TRF-2026-999',
        );
        await tester.tap(find.byKey(const Key('submit-transfer-payment')));
        await tester.pumpAndSettle();

        expect(repo.stored, isNotNull);
        expect(repo.stored!.status, PaymentStatus.submitted);
        expect(repo.stored!.bankName, 'Banco Pichincha');
        expect(repo.stored!.referenceCode, 'TRF-2026-999');
        expect(find.text('Pago registrado'), findsOneWidget);
        expect(find.text('Pagado'), findsNothing);
      },
    );

    testWidgets(
      'muestra estado rechazado y motivo del rechazo sin acciones de aprobación',
      (tester) async {
        final repo = _FakePaymentRepository(
          stored: _buildRecord(
            status: PaymentStatus.rejected,
            method: PaymentMethod.transfer,
            notes: 'Referencia no coincide con el estado de cuenta.',
          ),
        );

        await tester.pumpWidget(buildDriverPage(repo));
        await tester.pumpAndSettle();

        expect(find.text('Pago rechazado'), findsOneWidget);
        expect(find.byKey(const Key('payment-notes-banner')), findsOneWidget);
        expect(
          find.text('Referencia no coincide con el estado de cuenta.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('store-confirm-payment')), findsNothing);
        expect(find.byKey(const Key('store-reject-payment')), findsNothing);
      },
    );

    testWidgets('obtiene el total desde OrderRepository cuando no se pasa', (
      tester,
    ) async {
      final repo = _FakePaymentRepository();
      final orderRepo = InMemoryOrderRepository(
        initialOrders: [
          Order(
            id: 'o1',
            customerId: 'c1',
            storeId: 's1',
            status: OrderStatus.driverAssigned,
            deliveryMode: DeliveryMode.externalDriver,
            deliveryMethod: OrderDeliveryMethod.externalDelivery,
            paymentMethod: PaymentMethod.transfer,
            deliveryAddress: 'Av. Principal 100',
            createdAt: DateTime(2026, 12, 10),
            items: const [
              OrderItem(
                productId: 'prod-1',
                productName: 'Bebida 1L',
                frozenUnitPrice: 12.25,
                quantity: 2,
              ),
            ],
            deliveryFee: 2.00,
          ),
        ],
      );

      await tester.pumpWidget(
        buildDriverPage(repo, orderTotal: null, orderRepo: orderRepo),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total a cobrar: \$26.50 USD'), findsOneWidget);
      expect(
        find.text('Método seleccionado por el cliente: Transferencia bancaria'),
        findsOneWidget,
      );
      // Preselecciona transferencia según el pedido
      expect(find.byKey(const Key('transfer-bank')), findsOneWidget);
    });

    testWidgets('deniega acceso si el rol no es driver o no está asignado', (
      tester,
    ) async {
      final repo = _FakePaymentRepository();

      // Cliente intentando abrir pantalla de repartidor
      await tester.pumpWidget(
        buildDriverPage(
          repo,
          identity: _identity('c1', UserRole.client),
          driverId: 'c1',
          assignedDriverId: 'd1',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('driver-payment-access-denied')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cash-amount-received')), findsNothing);

      // Otro repartidor no asignado
      await tester.pumpWidget(
        buildDriverPage(
          repo,
          identity: _identity('d2', UserRole.driver),
          driverId: 'd2',
          assignedDriverId: 'd1',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('driver-payment-access-denied')),
        findsOneWidget,
      );
    });
  });

  group('StorePaymentPage — flujo del comercio', () {
    Widget buildStorePage(
      _FakePaymentRepository repo, {
      Key? pageKey,
      IdentityContract? identity,
      String storeOwnerId = 'owner-1',
      String? orderStoreId = 'store-1',
      String? authorizedStoreId,
      double? orderTotal = 19.50,
      InMemoryStoreRepository? storeRepo,
    }) {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        home: StorePaymentPage(
          key: pageKey,
          orderId: 'o1',
          storeOwnerId: storeOwnerId,
          orderStoreId: orderStoreId,
          authorizedStoreId: authorizedStoreId,
          orderTotal: orderTotal,
          identity: identity ?? _identity(storeOwnerId, UserRole.store),
          getPaymentByOrderUseCase: GetPaymentByOrderUseCase(repo),
          confirmPaymentUseCase: ConfirmPaymentUseCase(repo),
          rejectPaymentUseCase: RejectPaymentUseCase(repo),
          markUnderReviewUseCase: MarkUnderReviewUseCase(repo),
          storeRepository: storeRepo,
        ),
      );
    }

    testWidgets(
      'muestra estado pendiente cuando el repartidor aún no registra',
      (tester) async {
        final repo = _FakePaymentRepository();
        await tester.pumpWidget(buildStorePage(repo));
        await tester.pumpAndSettle();

        expect(find.text('Pendiente de pago'), findsOneWidget);
        expect(
          find.text('El repartidor aún no registra el pago.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('store-confirm-payment')), findsNothing);
      },
    );

    testWidgets(
      'muestra transferencia, marca en revisión y aprueba pago con ConfirmPaymentUseCase',
      (tester) async {
        final repo = _FakePaymentRepository(
          stored: _buildRecord(
            status: PaymentStatus.submitted,
            method: PaymentMethod.transfer,
            bankName: 'Banco Guayaquil',
            referenceCode: 'REF-8877',
          ),
        );

        await tester.pumpWidget(buildStorePage(repo));
        await tester.pumpAndSettle();

        expect(find.text('Pago registrado'), findsOneWidget);
        expect(find.text('Transferencia bancaria'), findsOneWidget);
        expect(find.text('Banco Guayaquil'), findsOneWidget);
        expect(find.text('REF-8877'), findsOneWidget);

        // Marcar en revisión
        await tester.ensureVisible(
          find.byKey(const Key('store-mark-under-review')),
        );
        await tester.tap(find.byKey(const Key('store-mark-under-review')));
        await tester.pumpAndSettle();

        expect(repo.stored!.status, PaymentStatus.underReview);
        expect(find.text('En verificación'), findsOneWidget);
        expect(find.text('Pago marcado en revisión.'), findsOneWidget);

        // Aprobar pago
        await tester.ensureVisible(
          find.byKey(const Key('store-confirm-payment')),
        );
        await tester.tap(find.byKey(const Key('store-confirm-payment')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('confirm-payment-notes')),
          'Acreditado en cuenta',
        );
        await tester.tap(find.byKey(const Key('confirm-approve-payment')));
        await tester.pumpAndSettle();

        expect(repo.stored!.status, PaymentStatus.paid);
        expect(repo.stored!.verifiedBy, 'owner-1');
        expect(repo.stored!.notes, 'Acreditado en cuenta');
        expect(find.text('Pagado'), findsOneWidget);
        expect(
          find.text('Pago aprobado y confirmado correctamente.'),
          findsOneWidget,
        );
        // Al quedar pagado, ya no muestra botones de verificación
        expect(find.byKey(const Key('store-confirm-payment')), findsNothing);
      },
    );

    testWidgets(
      'rechaza pago exigiendo motivo obligatorio y actualiza estado a rechazado',
      (tester) async {
        final repo = _FakePaymentRepository(
          stored: _buildRecord(status: PaymentStatus.submitted),
        );

        await tester.pumpWidget(buildStorePage(repo));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('store-reject-payment')),
        );
        await tester.tap(find.byKey(const Key('store-reject-payment')));
        await tester.pumpAndSettle();

        // No debe cerrar si el motivo está vacío
        await tester.tap(find.byKey(const Key('confirm-reject-payment')));
        await tester.pumpAndSettle();
        expect(find.text('Indica el motivo del rechazo.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('reject-payment-reason')),
          'Comprobante inválido',
        );
        await tester.tap(find.byKey(const Key('confirm-reject-payment')));
        await tester.pumpAndSettle();

        expect(repo.stored!.status, PaymentStatus.rejected);
        expect(repo.stored!.notes, 'Comprobante inválido');
        expect(find.text('Pago rechazado'), findsOneWidget);
        expect(find.text('Comprobante inválido'), findsOneWidget);
      },
    );

    testWidgets(
      'deniega acceso por rol y bloquea gestión de pagos de otro comercio',
      (tester) async {
        final repo = _FakePaymentRepository(
          stored: _buildRecord(status: PaymentStatus.submitted),
        );

        // Repartidor intentando abrir pantalla de comercio
        await tester.pumpWidget(
          buildStorePage(
            repo,
            pageKey: const ValueKey('store-deny-role'),
            identity: _identity('owner-1', UserRole.driver),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('store-payment-access-denied')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('store-confirm-payment')), findsNothing);

        // Comercio distinto por tienda autorizada
        await tester.pumpWidget(
          buildStorePage(
            repo,
            pageKey: const ValueKey('store-deny-authorized-store'),
            orderStoreId: 'store-other',
            authorizedStoreId: 'store-1',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('store-payment-access-denied')),
          findsOneWidget,
        );

        // Comercio distinto validado contra StoreRepository
        final storeRepo = InMemoryStoreRepository();
        await storeRepo.createStore(
          const Store(
            id: 'store-other',
            ownerId: 'owner-2',
            name: 'Otro Comercio',
            address: 'Av. 2',
            isOpen: true,
          ),
        );
        await tester.pumpWidget(
          buildStorePage(
            repo,
            pageKey: const ValueKey('store-deny-owner-mismatch'),
            storeOwnerId: 'owner-1',
            orderStoreId: 'store-other',
            storeRepo: storeRepo,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('store-payment-access-denied')),
          findsOneWidget,
        );
      },
    );

    testWidgets('propaga error de autorización del backend sin simular éxito', (
      tester,
    ) async {
      final repo = _FakePaymentRepository(
        stored: _buildRecord(status: PaymentStatus.submitted),
        actionFailure: const UnauthorizedFailure(
          'No tienes permiso para verificar este pago o no existe.',
        ),
      );

      await tester.pumpWidget(buildStorePage(repo));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('store-confirm-payment')),
      );
      await tester.tap(find.byKey(const Key('store-confirm-payment')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-approve-payment')));
      await tester.pumpAndSettle();

      expect(repo.stored!.status, PaymentStatus.submitted);
      expect(
        find.text('No tienes permiso para verificar este pago o no existe.'),
        findsOneWidget,
      );
    });
  });

  group('Payments — validación responsive 320px', () {
    testWidgets('DriverPaymentPage y StorePaymentPage se adaptan a 320x568', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repo = _FakePaymentRepository(
        stored: _buildRecord(
          status: PaymentStatus.submitted,
          method: PaymentMethod.transfer,
        ),
      );

      final pages = <Widget>[
        DriverPaymentPage(
          orderId: 'o1',
          driverId: 'd1',
          assignedDriverId: 'd1',
          orderTotal: 19.50,
          identity: _identity('d1', UserRole.driver),
          getPaymentByOrderUseCase: GetPaymentByOrderUseCase(
            _FakePaymentRepository(),
          ),
          submitCashPaymentUseCase: SubmitCashPaymentUseCase(repo),
          submitTransferPaymentUseCase: SubmitTransferPaymentUseCase(repo),
        ),
        StorePaymentPage(
          orderId: 'o1',
          storeOwnerId: 'owner-1',
          orderStoreId: 'store-1',
          orderTotal: 19.50,
          identity: _identity('owner-1', UserRole.store),
          getPaymentByOrderUseCase: GetPaymentByOrderUseCase(repo),
          confirmPaymentUseCase: ConfirmPaymentUseCase(repo),
          rejectPaymentUseCase: RejectPaymentUseCase(repo),
          markUnderReviewUseCase: MarkUnderReviewUseCase(repo),
        ),
      ];

      for (var i = 0; i < pages.length; i++) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('payment-responsive-$i'),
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
        expect(err, isNull, reason: 'Overflow o error en ${pages[i]}: $err');
      }
    });
  });
}
