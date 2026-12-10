import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../orders/domain/entities/payment_status.dart';
import '../../domain/entities/payment_record.dart';
import 'payment_status_chip.dart';

/// Tarjeta reutilizable para visualizar los detalles de un [PaymentRecord]
/// tanto para el repartidor como para el comercio.
class PaymentDetailsCard extends StatelessWidget {
  final PaymentRecord payment;
  final String helpText;
  final Widget? footer;

  const PaymentDetailsCard({
    super.key,
    required this.payment,
    required this.helpText,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final notes = payment.notes?.trim();
    final hasNotes = notes != null && notes.isNotEmpty;
    final voucher = payment.voucherUrl?.trim();
    final hasVoucher = voucher != null && voucher.isNotEmpty;

    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Pago del pedido', style: AppTypography.subtitle),
              PaymentStatusChip(status: payment.status),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _PaymentInfoRow(
            label: 'Método',
            value: payment.isCash ? 'Efectivo' : 'Transferencia bancaria',
          ),
          _PaymentInfoRow(
            label: 'Importe',
            value: '\$${payment.amount.toStringAsFixed(2)} USD',
          ),
          if (payment.isCash && payment.changeDueCents != null)
            _PaymentInfoRow(
              label: 'Vuelto entregado',
              value:
                  '\$${(payment.changeDueCents! / 100).toStringAsFixed(2)} USD',
            ),
          if (payment.isTransfer) ...[
            _PaymentInfoRow(label: 'Banco', value: payment.bankName ?? '—'),
            _PaymentInfoRow(
              label: 'Referencia',
              value: payment.referenceCode ?? '—',
            ),
            _PaymentInfoRow(
              label: 'Comprobante',
              value: hasVoucher
                  ? 'Registrado'
                  : 'Sin adjunto (Storage pendiente)',
            ),
          ],
          _PaymentInfoRow(
            label: 'Registrado',
            value: _formatTimestamp(payment.createdAt),
          ),
          if (payment.verifiedAt != null)
            _PaymentInfoRow(
              label: 'Verificado',
              value: _formatTimestamp(payment.verifiedAt!),
            ),
          const SizedBox(height: AppSpacing.md),
          Text(helpText, style: AppTypography.helper),
          if (hasNotes) ...[
            const SizedBox(height: AppSpacing.md),
            BdFeedbackBanner(
              key: const Key('payment-notes-banner'),
              tone: payment.status == PaymentStatus.rejected
                  ? BdFeedbackTone.error
                  : BdFeedbackTone.info,
              title: payment.status == PaymentStatus.rejected
                  ? 'Motivo del rechazo'
                  : 'Notas de verificación',
              message: notes,
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.md),
            footer!,
          ],
        ],
      ),
    );
  }

  static String _formatTimestamp(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _PaymentInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _PaymentInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.body.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTypography.bodySemibold,
            ),
          ),
        ],
      ),
    );
  }
}
