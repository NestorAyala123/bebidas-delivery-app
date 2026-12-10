import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/orders/domain/entities/payment_status.dart';
import 'package:bebidas_delivery_app/features/payments/domain/entities/payment_record.dart';
import 'package:bebidas_delivery_app/features/payments/infrastructure/mappers/payment_record_mapper.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de Payments — B.3.8
// Cubren:
//   - PaymentRecordMapper: fromJson (todos los campos, enums, timestamps)
//   - cashToInsertJson (sin datos bancarios, con vuelto)
//   - transferToInsertJson (con banco, referencia; sin vuelto)
//   - verifyToUpdateJson (paid, rejected, under_review)
//   - CashPaymentInput: cálculo de vuelto, error si recibe menos
//   - TransferPaymentInput: asserts de banco y referencia
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── PaymentRecordMapper.fromJson ─────────────────────────────────────────

  group('PaymentRecordMapper.fromJson — efectivo', () {
    test('mapea todos los campos de un pago en efectivo', () {
      final rec = PaymentRecordMapper.fromJson(_cashJson());
      expect(rec.id, 'uuid-pay-01');
      expect(rec.orderId, 'uuid-order-01');
      expect(rec.deliveryRequestId, 'uuid-dr-01');
      expect(rec.submittedBy, 'uuid-driver-01');
      expect(rec.method.isCash, isTrue);
      expect(rec.amountCents, 1950);
      expect(rec.changeDueCents, 50);
      expect(rec.bankName, isNull);
      expect(rec.referenceCode, isNull);
      expect(rec.voucherUrl, isNull);
      expect(rec.status, PaymentStatus.submitted);
      expect(rec.verifiedBy, isNull);
      expect(rec.verifiedAt, isNull);
    });

    test('amount y changeDue en unidades monetarias', () {
      final rec = PaymentRecordMapper.fromJson(_cashJson());
      expect(rec.amount, closeTo(19.50, 0.001));
      expect(rec.changeDue, closeTo(0.50, 0.001));
    });
  });

  group('PaymentRecordMapper.fromJson — transferencia', () {
    test('mapea todos los campos de una transferencia', () {
      final rec = PaymentRecordMapper.fromJson(_transferJson());
      expect(rec.method.isTransfer, isTrue);
      expect(rec.bankName, 'Banco Pichincha');
      expect(rec.referenceCode, 'TRF-2026-001');
      expect(rec.voucherUrl, 'https://storage.supabase.co/voucher.png');
      expect(rec.changeDueCents, isNull);
      expect(rec.status, PaymentStatus.underReview);
    });

    test('verified_by/at se mapean cuando están presentes', () {
      final json = _transferJson()
        ..['status'] = 'paid'
        ..['verified_by'] = 'uuid-store-01'
        ..['verified_at'] = '2026-01-02T10:00:00Z';
      final rec = PaymentRecordMapper.fromJson(json);
      expect(rec.status, PaymentStatus.paid);
      expect(rec.verifiedBy, 'uuid-store-01');
      expect(rec.verifiedAt, isNotNull);
      expect(rec.isPaid, isTrue);
    });
  });

  group('PaymentRecordMapper.fromJson — enums payment_status', () {
    test('todos los valores snake_case se mapean', () {
      final cases = {
        'pending': PaymentStatus.pending,
        'submitted': PaymentStatus.submitted,
        'under_review': PaymentStatus.underReview,
        'paid': PaymentStatus.paid,
        'rejected': PaymentStatus.rejected,
        'refunded': PaymentStatus.refunded,
      };
      for (final entry in cases.entries) {
        final json = _cashJson()..['status'] = entry.key;
        expect(
          PaymentRecordMapper.fromJson(json).status,
          entry.value,
          reason: 'fallo para ${entry.key}',
        );
      }
    });
  });

  // ── cashToInsertJson ─────────────────────────────────────────────────────

  group('PaymentRecordMapper.cashToInsertJson', () {
    test('no incluye id ni status (defaults de BD)', () {
      final payload = PaymentRecordMapper.cashToInsertJson(_cashInput());
      expect(payload.containsKey('id'), isFalse);
      expect(payload.containsKey('status'), isFalse);
    });

    test('no incluye verified_by ni verified_at (los fija el comercio)', () {
      final payload = PaymentRecordMapper.cashToInsertJson(_cashInput());
      expect(payload.containsKey('verified_by'), isFalse);
      expect(payload.containsKey('verified_at'), isFalse);
    });

    test('no incluye datos bancarios (CHECK bank_data_only_for_transfer)', () {
      final payload = PaymentRecordMapper.cashToInsertJson(_cashInput());
      expect(payload.containsKey('bank_name'), isFalse);
      expect(payload.containsKey('reference_code'), isFalse);
      expect(payload.containsKey('voucher_url'), isFalse);
    });

    test('incluye method=cash, amount y vuelto', () {
      final payload = PaymentRecordMapper.cashToInsertJson(_cashInput());
      expect(payload['method'], 'cash');
      expect(payload['amount_cents'], 1950);
      expect(payload['change_due_cents'], 50);
    });
  });

  // ── transferToInsertJson ────────────────────────────────────────────────

  group('PaymentRecordMapper.transferToInsertJson', () {
    test('no incluye id ni status', () {
      final payload = PaymentRecordMapper.transferToInsertJson(
        _transferInput(),
      );
      expect(payload.containsKey('id'), isFalse);
      expect(payload.containsKey('status'), isFalse);
    });

    test('no incluye change_due_cents (CHECK change_only_for_cash)', () {
      final payload = PaymentRecordMapper.transferToInsertJson(
        _transferInput(),
      );
      expect(payload.containsKey('change_due_cents'), isFalse);
    });

    test('incluye method=transfer, banco, referencia y monto', () {
      final payload = PaymentRecordMapper.transferToInsertJson(
        _transferInput(),
      );
      expect(payload['method'], 'transfer');
      expect(payload['amount_cents'], 1950);
      expect(payload['bank_name'], 'Banco Pichincha');
      expect(payload['reference_code'], 'TRF-2026-001');
    });

    test('voucher_url se incluye cuando está presente', () {
      final payload = PaymentRecordMapper.transferToInsertJson(
        _transferInput(),
      );
      expect(payload['voucher_url'], 'https://storage.supabase.co/voucher.png');
    });
  });

  // ── verifyToUpdateJson ──────────────────────────────────────────────────

  group('PaymentRecordMapper.verifyToUpdateJson', () {
    test('confirmar: status=paid con verified_by y verified_at', () {
      final payload = PaymentRecordMapper.verifyToUpdateJson(
        verifiedBy: 'uuid-store-01',
        statusSql: 'paid',
      );
      expect(payload['status'], 'paid');
      expect(payload['verified_by'], 'uuid-store-01');
      expect(payload['verified_at'], isA<String>());
      expect(payload.containsKey('notes'), isFalse);
    });

    test('rechazar: status=rejected con notes como motivo', () {
      final payload = PaymentRecordMapper.verifyToUpdateJson(
        verifiedBy: 'uuid-store-01',
        statusSql: 'rejected',
        notes: 'Comprobante ilegible',
      );
      expect(payload['status'], 'rejected');
      expect(payload['notes'], 'Comprobante ilegible');
    });

    test('revisar: status=under_review', () {
      final payload = PaymentRecordMapper.verifyToUpdateJson(
        verifiedBy: 'uuid-store-01',
        statusSql: 'under_review',
        notes: 'Verificando con el banco',
      );
      expect(payload['status'], 'under_review');
      expect(payload['notes'], 'Verificando con el banco');
    });
  });

  // ── CashPaymentInput: vuelto ─────────────────────────────────────────────

  group('CashPaymentInput — cálculo de vuelto', () {
    test('vuelto correcto cuando recibe más de lo debido', () {
      const input = CashPaymentInput(
        orderId: 'ord-1',
        submittedBy: 'driver-1',
        amountDueCents: 1950,
        amountReceivedCents: 2000,
      );
      expect(input.changeDueCents, 50);
    });

    test('vuelto cero cuando recibe exacto', () {
      const input = CashPaymentInput(
        orderId: 'ord-1',
        submittedBy: 'driver-1',
        amountDueCents: 1950,
        amountReceivedCents: 1950,
      );
      expect(input.changeDueCents, 0);
    });

    test('lanza ArgumentError cuando recibe menos de lo debido', () {
      const input = CashPaymentInput(
        orderId: 'ord-1',
        submittedBy: 'driver-1',
        amountDueCents: 1950,
        amountReceivedCents: 1500,
      );
      expect(() => input.changeDueCents, throwsArgumentError);
    });
  });

  // ── TransferPaymentInput: asserts ────────────────────────────────────────

  group('TransferPaymentInput — asserts', () {
    test('crea correctamente con banco y referencia', () {
      const input = TransferPaymentInput(
        orderId: 'ord-1',
        submittedBy: 'driver-1',
        amountCents: 1950,
        bankName: 'Banco Pichincha',
        referenceCode: 'TRF-2026-001',
      );
      expect(input.bankName, 'Banco Pichincha');
      expect(input.referenceCode, 'TRF-2026-001');
      expect(input.voucherUrl, isNull);
    });
  });

  // ── Serialización de PaymentStatus ───────────────────────────────────────

  group('PaymentRecordMapper.serializeStatus', () {
    test('todos los estados Dart → SQL snake_case', () {
      final cases = {
        PaymentStatus.pending: 'pending',
        PaymentStatus.submitted: 'submitted',
        PaymentStatus.underReview: 'under_review',
        PaymentStatus.paid: 'paid',
        PaymentStatus.rejected: 'rejected',
        PaymentStatus.refunded: 'refunded',
      };
      for (final entry in cases.entries) {
        expect(PaymentRecordMapper.serializeStatus(entry.key), entry.value);
      }
    });
  });

  // ── Estados de PaymentRecord ────────────────────────────────────────────

  group('PaymentRecord — estados derivados', () {
    test('isResolved cubre paid, rejected y refunded', () {
      final paid = PaymentRecordMapper.fromJson(
        _cashJson()..['status'] = 'paid',
      );
      final rejected = PaymentRecordMapper.fromJson(
        _cashJson()..['status'] = 'rejected',
      );
      final refunded = PaymentRecordMapper.fromJson(
        _cashJson()..['status'] = 'refunded',
      );
      expect(paid.isResolved, isTrue);
      expect(rejected.isResolved, isTrue);
      expect(refunded.isResolved, isTrue);
    });

    test('isEditableByDriver solo en submitted', () {
      final submitted = PaymentRecordMapper.fromJson(_cashJson());
      final underReview = PaymentRecordMapper.fromJson(
        _cashJson()..['status'] = 'under_review',
      );
      expect(submitted.isEditableByDriver, isTrue);
      expect(underReview.isEditableByDriver, isFalse);
    });
  });
}

// ── Helpers ──────────────────────────────────────────────────────────────────

Map<String, dynamic> _cashJson() => {
  'id': 'uuid-pay-01',
  'order_id': 'uuid-order-01',
  'delivery_request_id': 'uuid-dr-01',
  'submitted_by': 'uuid-driver-01',
  'method': 'cash',
  'amount_cents': 1950,
  'change_due_cents': 50,
  'bank_name': null,
  'reference_code': null,
  'voucher_url': null,
  'status': 'submitted',
  'verified_by': null,
  'verified_at': null,
  'notes': null,
  'created_at': '2026-01-01T10:00:00Z',
  'updated_at': '2026-01-01T10:00:00Z',
};

Map<String, dynamic> _transferJson() => {
  'id': 'uuid-pay-02',
  'order_id': 'uuid-order-01',
  'delivery_request_id': 'uuid-dr-01',
  'submitted_by': 'uuid-driver-01',
  'method': 'transfer',
  'amount_cents': 1950,
  'change_due_cents': null,
  'bank_name': 'Banco Pichincha',
  'reference_code': 'TRF-2026-001',
  'voucher_url': 'https://storage.supabase.co/voucher.png',
  'status': 'under_review',
  'verified_by': null,
  'verified_at': null,
  'notes': null,
  'created_at': '2026-01-01T10:00:00Z',
  'updated_at': '2026-01-01T10:00:00Z',
};

CashPaymentInput _cashInput() => const CashPaymentInput(
  orderId: 'uuid-order-01',
  deliveryRequestId: 'uuid-dr-01',
  submittedBy: 'uuid-driver-01',
  amountDueCents: 1950,
  amountReceivedCents: 2000,
);

TransferPaymentInput _transferInput() => const TransferPaymentInput(
  orderId: 'uuid-order-01',
  deliveryRequestId: 'uuid-dr-01',
  submittedBy: 'uuid-driver-01',
  amountCents: 1950,
  bankName: 'Banco Pichincha',
  referenceCode: 'TRF-2026-001',
  voucherUrl: 'https://storage.supabase.co/voucher.png',
);
