import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Jerarquía tipográfica centralizada con fuente Inter.
///
/// - Títulos: 20 px, semibold.
/// - Texto general: 14 px, regular.
/// - Texto de ayuda: 12 px, regular.
/// - Precios: 14–18 px, bold.
class AppTypography {
  AppTypography._();

  static const String fontFamily = 'Inter';
  static const List<String> fontFamilyFallback = ['Roboto', 'sans-serif'];

  static TextStyle _base({
    required double fontSize,
    required FontWeight fontWeight,
    Color color = AppColors.textPrimary,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );
  }

  static final TextStyle title = _base(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );

  static final TextStyle subtitle = _base(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  static final TextStyle body = _base(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  static final TextStyle bodyMedium = _base(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static final TextStyle bodySemibold = _base(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  static final TextStyle helper = _base(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
    height: 1.35,
  );

  static final TextStyle label = _base(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );

  static final TextStyle priceSmall = _base(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: AppColors.accent,
    height: 1.2,
  );

  static final TextStyle price = _base(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.accent,
    height: 1.2,
  );

  static final TextStyle priceLarge = _base(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.accent,
    height: 1.2,
  );

  static TextTheme get textTheme => TextTheme(
    headlineSmall: title,
    titleLarge: title,
    titleMedium: subtitle,
    titleSmall: bodySemibold,
    bodyLarge: body,
    bodyMedium: body,
    bodySmall: helper,
    labelLarge: bodySemibold,
    labelMedium: label,
    labelSmall: helper,
  );
}
