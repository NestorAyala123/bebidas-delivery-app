import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';

/// Control de calificación (`Control/Rating`) de 1 a 5 estrellas, interactivo
/// o de solo lectura, adaptable a anchos pequeños.
class BdRatingControl extends StatelessWidget {
  final int score;
  final ValueChanged<int>? onChanged;
  final String? label;
  final double starSize;
  final MainAxisAlignment alignment;
  final bool useStarKeys;

  const BdRatingControl({
    super.key,
    required this.score,
    this.onChanged,
    this.label,
    this.starSize = 28,
    this.alignment = MainAxisAlignment.start,
    this.useStarKeys = false,
  });

  @override
  Widget build(BuildContext context) {
    final stars = Wrap(
      alignment: switch (alignment) {
        MainAxisAlignment.center => WrapAlignment.center,
        MainAxisAlignment.end => WrapAlignment.end,
        _ => WrapAlignment.start,
      },
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: List.generate(5, (index) {
        final value = index + 1;
        final isSelected = value <= score;
        final icon = Icon(
          isSelected ? Icons.star_rounded : Icons.star_outline_rounded,
          size: starSize,
          color: isSelected ? AppColors.accent : AppColors.starInactive,
        );

        if (onChanged == null) {
          return icon;
        }

        return InkResponse(
          key: useStarKeys ? Key('rating-star-$value') : null,
          onTap: () => onChanged!(value),
          radius: (starSize / 2) + 8,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: icon,
          ),
        );
      }),
    );

    if (label == null || label!.trim().isEmpty) {
      return stars;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label · $score de 5',
          style: AppTypography.helper.copyWith(color: AppColors.textPrimary),
        ),
        const SizedBox(height: AppSpacing.xs),
        stars,
      ],
    );
  }
}
