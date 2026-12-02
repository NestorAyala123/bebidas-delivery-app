import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/delivery_offer.dart';
import '../utils/delivery_formatters.dart';
import 'delivery_status_chip.dart';

/// Tarjeta reutilizable para comparar una oferta o contraoferta de repartidor.
class DeliveryOfferCard extends StatelessWidget {
  final DeliveryOffer offer;

  /// Indica si es la propuesta pendiente con la tarifa más baja.
  final bool isBestOffer;

  /// Indica si la identidad actual puede aceptar o rechazar esta oferta.
  final bool canRespond;

  /// Deshabilita los botones mientras hay una operación en curso.
  final bool isWorking;

  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  const DeliveryOfferCard({
    super.key,
    required this.offer,
    this.isBestOffer = false,
    this.canRespond = false,
    this.isWorking = false,
    this.onAccept,
    this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      key: Key('offer-${offer.id}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(offer.driverName, style: AppTypography.subtitle),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                formatCents(offer.offeredFareInCents),
                style: AppTypography.priceLarge,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OfferStatusChip(status: offer.status),
              if (isBestOffer && offer.isPending)
                const BdStatusBadge(
                  label: 'Mejor tarifa',
                  tone: BdStatusTone.accepted,
                  icon: Icons.verified_outlined,
                  compact: true,
                ),
              BdStatusBadge(
                label: offer.isCounterOffer ? 'Contraoferta' : 'Oferta directa',
                tone: offer.isCounterOffer
                    ? BdStatusTone.pending
                    : BdStatusTone.inTransit,
                icon: offer.isCounterOffer
                    ? Icons.swap_horiz_outlined
                    : Icons.local_offer_outlined,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Text(
            'Tarifa de referencia: ${formatCents(offer.referenceFareInCents)}',
            style: AppTypography.helper,
          ),
          if (offer.comment != null && offer.comment!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('“${offer.comment!.trim()}”', style: AppTypography.body),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(formatDateTime(offer.createdAt), style: AppTypography.helper),
          if (canRespond) ...[
            const Divider(height: AppSpacing.xl, color: AppColors.border),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TextButton(
                  key: Key('reject-offer-${offer.id}'),
                  onPressed: isWorking ? null : onReject,
                  child: const Text('Rechazar'),
                ),
                FilledButton(
                  key: Key('accept-offer-${offer.id}'),
                  onPressed: isWorking ? null : onAccept,
                  child: const Text('Aceptar'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
