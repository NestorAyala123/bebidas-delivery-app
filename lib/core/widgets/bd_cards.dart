import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';
import 'bd_status_badge.dart';

/// Tarjeta base del sistema de diseño (superficie blanca, borde `#DCE3E0` y
/// radio de 12 px).
class BdCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;

  const BdCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = AppRadius.cardBorder;
    final content = Padding(
      padding: padding ?? AppSpacing.cardPadding,
      child: child,
    );

    return Card(
      margin: margin ?? EdgeInsets.zero,
      elevation: 0,
      color: backgroundColor ?? AppColors.surface,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(color: borderColor ?? AppColors.border),
      ),
      child: onTap != null
          ? InkWell(borderRadius: borderRadius, onTap: onTap, child: content)
          : content,
    );
  }
}

/// Tarjeta de comercio (`Card/Store`) con cabecera visual opcional, nombre,
/// dirección/distancia y estado de apertura.
class BdStoreCard extends StatelessWidget {
  final String name;
  final String subtitle;
  final String? metaText;
  final bool isOpen;
  final String? openLabel;
  final Widget? leadingGraphic;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const BdStoreCard({
    super.key,
    required this.name,
    required this.subtitle,
    this.metaText,
    required this.isOpen,
    this.openLabel,
    this.leadingGraphic,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: margin,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (leadingGraphic != null)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.card),
              ),
              child: Container(
                height: 88,
                color: AppColors.primarySoft,
                alignment: Alignment.center,
                child: leadingGraphic,
              ),
            ),
          Padding(
            padding: AppSpacing.cardPadding,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.subtitle,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.helper,
                      ),
                      if (metaText != null && metaText!.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          metaText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.label.copyWith(
                            color: isOpen ? AppColors.primary : AppColors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(
                  Icons.chevron_right,
                  size: AppSizes.iconMd,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta de producto (`Card/Product`) con miniatura, nombre, precio destacado
/// y estado de disponibilidad / depósito separado.
class BdProductCard extends StatelessWidget {
  final String name;
  final String priceText;
  final String? availabilityText;
  final String? depositText;
  final bool isAvailable;
  final Widget? thumbnail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const BdProductCard({
    super.key,
    required this.name,
    required this.priceText,
    this.availabilityText,
    this.depositText,
    this.isAvailable = true,
    this.thumbnail,
    this.trailing,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: margin,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
            ),
            alignment: Alignment.center,
            child:
                thumbnail ??
                const Icon(
                  Icons.local_drink_outlined,
                  size: AppSizes.iconMd,
                  color: AppColors.primary,
                ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySemibold,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(priceText, style: AppTypography.price),
                if (availabilityText != null || depositText != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    [?availabilityText, ?depositText].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.helper.copyWith(
                      color: isAvailable
                          ? AppColors.textSecondary
                          : AppColors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Tarjeta de pedido (`Card/Order`) con código, fecha, comercio, badge y total.
class BdOrderCard extends StatelessWidget {
  final String code;
  final String dateText;
  final String storeName;
  final String statusLabel;
  final BdStatusTone statusTone;
  final String totalLabel;
  final String totalText;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const BdOrderCard({
    super.key,
    required this.code,
    required this.dateText,
    required this.storeName,
    required this.statusLabel,
    required this.statusTone,
    required this.totalLabel,
    required this.totalText,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: margin,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  dateText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTypography.helper,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            storeName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.subtitle,
          ),
          const SizedBox(height: AppSpacing.sm),
          BdStatusBadge(label: statusLabel, tone: statusTone),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  totalLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  totalText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: AppTypography.priceSmall.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tarjeta de oferta de entrega (`Card/DeliveryOffer`).
class BdDeliveryOfferCard extends StatelessWidget {
  final String code;
  final String statusLabel;
  final BdStatusTone statusTone;
  final String title;
  final String routeText;
  final String? distanceText;
  final String fareText;
  final String? footnoteText;
  final Widget? action;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const BdDeliveryOfferCard({
    super.key,
    required this.code,
    required this.statusLabel,
    required this.statusTone,
    required this.title,
    required this.routeText,
    this.distanceText,
    required this.fareText,
    this.footnoteText,
    this.action,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: margin,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.subtitle,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              BdStatusBadge(
                label: statusLabel,
                tone: statusTone,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySemibold,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            routeText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              if (distanceText != null)
                Expanded(
                  child: Text(
                    distanceText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.helper,
                  ),
                )
              else
                const Spacer(),
              Text(fareText, style: AppTypography.price),
            ],
          ),
          if (footnoteText != null && footnoteText!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(footnoteText!, style: AppTypography.helper),
          ],
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Tarjeta de notificación (`Card/Notification` / `State/NotificationRead`).
class BdNotificationCard extends StatelessWidget {
  final String title;
  final String message;
  final String metadata;
  final bool isUnread;
  final IconData icon;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  const BdNotificationCard({
    super.key,
    required this.title,
    required this.message,
    required this.metadata,
    required this.isUnread,
    this.icon = Icons.notifications_outlined,
    this.onTap,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: margin,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: isUnread ? AppColors.primarySoft : AppColors.surfaceMuted,
              borderRadius: AppRadius.fieldBorder,
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: AppSizes.iconSm,
              color: isUnread ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (isUnread) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs + 2),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: isUnread
                            ? AppTypography.bodySemibold
                            : AppTypography.bodyMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(message, style: AppTypography.body),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  isUnread ? '$metadata · sin leer' : '$metadata · leída',
                  style: AppTypography.helper,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
