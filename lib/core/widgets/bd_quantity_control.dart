import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';

/// Control de cantidad (`Control/Quantity`) con botones `-` y `+` y soporte
/// opcional para mostrar el desglose de precios y depósitos.
class BdQuantityControl extends StatelessWidget {
  final int quantity;
  final int minQuantity;
  final int? maxQuantity;
  final ValueChanged<int>? onChanged;
  final String? breakdownText;

  const BdQuantityControl({
    super.key,
    required this.quantity,
    this.minQuantity = 1,
    this.maxQuantity,
    this.onChanged,
    this.breakdownText,
  });

  bool get _canDecrement => onChanged != null && quantity > minQuantity;
  bool get _canIncrement =>
      onChanged != null && (maxQuantity == null || quantity < maxQuantity!);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.fieldBorder,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepButton(
                icon: Icons.remove,
                tooltip: 'Disminuir cantidad',
                enabled: _canDecrement,
                onTap: () => onChanged?.call(quantity - 1),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Text(
                  '$quantity',
                  style: AppTypography.bodySemibold.copyWith(fontSize: 15),
                ),
              ),
              _StepButton(
                icon: Icons.add,
                tooltip: 'Aumentar cantidad',
                enabled: _canIncrement,
                onTap: () => onChanged?.call(quantity + 1),
              ),
            ],
          ),
        ),
        if (breakdownText != null && breakdownText!.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(breakdownText!, style: AppTypography.helper),
        ],
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 36,
      child: IconButton(
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        onPressed: enabled ? onTap : null,
        icon: Icon(
          icon,
          size: 18,
          color: enabled ? AppColors.textPrimary : AppColors.textDisabled,
        ),
      ),
    );
  }
}
