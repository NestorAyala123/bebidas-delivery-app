import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';
import 'bd_buttons.dart';

/// Tonos de retroalimentación alineados con los componentes de estado del diseño.
enum BdFeedbackTone { info, success, warning, error }

/// Banner de estado reutilizable para mensajes de error, éxito, advertencia
/// o información (`Feedback/Error`, `State/RecoverySent`, `State/CounterofferSent`,
/// `State/RatingSent`, etc.).
class BdFeedbackBanner extends StatelessWidget {
  final String message;
  final String? title;
  final BdFeedbackTone tone;
  final IconData? icon;
  final Widget? action;

  const BdFeedbackBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = BdFeedbackTone.info,
    this.icon,
    this.action,
  });

  (Color bg, Color border, Color fg, IconData defaultIcon) get _style =>
      switch (tone) {
        BdFeedbackTone.info || BdFeedbackTone.success => (
          AppColors.primarySoft,
          AppColors.primaryBorder,
          AppColors.primary,
          tone == BdFeedbackTone.success
              ? Icons.check_circle_outline
              : Icons.info_outline,
        ),
        BdFeedbackTone.warning => (
          AppColors.accentSoft,
          AppColors.accentBorder,
          AppColors.accent,
          Icons.info_outline,
        ),
        BdFeedbackTone.error => (
          AppColors.errorSoft,
          AppColors.errorBorder,
          AppColors.error,
          Icons.error_outline,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg, defaultIcon) = _style;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? defaultIcon, size: AppSizes.iconSm, color: fg),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title!.trim().isNotEmpty) ...[
                  Text(
                    title!,
                    style: AppTypography.bodySemibold.copyWith(color: fg),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Text(
                  message,
                  style: AppTypography.helper.copyWith(
                    color: tone == BdFeedbackTone.error
                        ? AppColors.error
                        : AppColors.textPrimary,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Estado vacío estandarizado (`Feedback/Empty`) con icono, título, descripción
/// y acción secundaria opcional.
class BdEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const BdEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadius.cardBorder,
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: AppSizes.iconMd + 4,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                title,
                style: AppTypography.title,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                message,
                style: AppTypography.helper,
                textAlign: TextAlign.center,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AppSpacing.lg),
                BdSecondaryButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  fullWidth: false,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Diálogo de confirmación estandarizado (`Modal/Confirmation`).
class BdConfirmationDialog extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String? cancelLabel;
  final BdButtonTone confirmTone;

  const BdConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Entendido',
    this.cancelLabel,
    this.confirmTone = BdButtonTone.primary,
  });

  /// Muestra un diálogo de confirmación y devuelve `true` si fue aceptado.
  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Entendido',
    String? cancelLabel,
    BdButtonTone confirmTone = BdButtonTone.primary,
    bool barrierDismissible = true,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => BdConfirmationDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        confirmTone: confirmTone,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenMargin,
        vertical: AppSpacing.xl,
      ),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardBorder),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppTypography.title),
              const SizedBox(height: AppSpacing.sm),
              Text(
                message,
                style: AppTypography.body.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              BdPrimaryButton(
                label: confirmLabel,
                tone: confirmTone,
                onPressed: () => Navigator.of(context).pop(true),
              ),
              if (cancelLabel != null) ...[
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  label: cancelLabel!,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
