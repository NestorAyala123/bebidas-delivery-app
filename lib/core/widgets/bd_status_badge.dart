import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';

/// Tonos semánticos para indicadores de estado.
///
/// Cada estado combina icono y texto legible, sin depender únicamente del color.
enum BdStatusTone {
  pending,
  accepted,
  inTransit,
  delivered,
  rejected,
  canceled,
  neutral,
}

/// Indicador de estado reutilizable (`Badge/Status`) con icono + texto.
class BdStatusBadge extends StatelessWidget {
  final String label;
  final BdStatusTone tone;
  final IconData? icon;
  final bool compact;

  const BdStatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.compact = false,
  });

  (Color bg, Color fg, IconData defaultIcon) get _style => switch (tone) {
    BdStatusTone.pending => (
      AppColors.accentSoft,
      AppColors.accent,
      Icons.schedule_outlined,
    ),
    BdStatusTone.accepted => (
      AppColors.primarySoft,
      AppColors.primary,
      Icons.check_outlined,
    ),
    BdStatusTone.inTransit => (
      AppColors.infoSoft,
      AppColors.info,
      Icons.arrow_forward_outlined,
    ),
    BdStatusTone.delivered => (
      AppColors.primarySoft,
      AppColors.primary,
      Icons.check_circle_outline,
    ),
    BdStatusTone.rejected || BdStatusTone.canceled => (
      AppColors.errorSoft,
      AppColors.error,
      Icons.close_outlined,
    ),
    BdStatusTone.neutral => (
      AppColors.surfaceMuted,
      AppColors.textSecondary,
      Icons.info_outline,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg, defaultIcon) = _style;
    final resolvedIcon = icon ?? defaultIcon;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? AppSpacing.sm : AppSpacing.sm + 2,
        vertical: compact ? 3 : AppSpacing.xs + 1,
      ),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.badgeBorder),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(resolvedIcon, size: compact ? 13 : 14, color: fg),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: AppTypography.label.copyWith(
                color: fg,
                fontSize: compact ? 11 : 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
