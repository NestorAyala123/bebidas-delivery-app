import 'package:flutter/material.dart';

/// Paleta de colores centralizada del sistema de diseño Bebidas Delivery.
///
/// Basada en los tokens de color definidos en la referencia visual:
/// - Principal: `#124D3B`
/// - Acento: `#B94A16`
/// - Fondo: `#F4F6F5`
/// - Superficie: `#FFFFFF`
/// - Texto principal: `#172C25`
class AppColors {
  AppColors._();

  // Colores base del sistema
  static const Color primary = Color(0xFF124D3B);
  static const Color accent = Color(0xFFB94A16);
  static const Color background = Color(0xFFF4F6F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF172C25);

  // Contrastes sobre base
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onAccent = Color(0xFFFFFFFF);

  // Neutrales y textos secundarios
  static const Color textSecondary = Color(0xFF5B6B65);
  static const Color textDisabled = Color(0xFF8C9B95);
  static const Color border = Color(0xFFDCE3E0);
  static const Color borderStrong = Color(0xFFC5D0CC);
  static const Color surfaceMuted = Color(0xFFEEF2F0);

  // Colores semánticos coherentes con la biblioteca de componentes
  static const Color primarySoft = Color(0xFFEAF2EF);
  static const Color primaryBorder = Color(0xFFC5DDD4);

  static const Color accentSoft = Color(0xFFFDF3EB);
  static const Color accentBorder = Color(0xFFF3D5C0);

  static const Color info = Color(0xFF1E5C8A);
  static const Color infoSoft = Color(0xFFEEF4FA);
  static const Color infoBorder = Color(0xFFC8DCEE);

  static const Color error = Color(0xFFB9382C);
  static const Color errorSoft = Color(0xFFFCECEB);
  static const Color errorBorder = Color(0xFFF2C8C4);

  static const Color starInactive = Color(0xFFD5DDD9);
}
