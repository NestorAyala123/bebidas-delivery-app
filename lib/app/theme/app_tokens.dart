import 'package:flutter/material.dart';

/// Escala de espaciado centralizada (4, 8, 12, 16, 20, 24 y 32 px).
class AppSpacing {
  AppSpacing._();

  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double screenMargin = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;

  static const EdgeInsets screenPadding = EdgeInsets.symmetric(
    horizontal: screenMargin,
    vertical: lg,
  );
  static const EdgeInsets cardPadding = EdgeInsets.all(lg);
  static const EdgeInsets compactCardPadding = EdgeInsets.all(md);
}

/// Radios de borde centralizados del sistema de diseño.
class AppRadius {
  AppRadius._();

  static const double field = 8.0;
  static const double badge = 8.0;
  static const double card = 12.0;
  static const double button = 12.0;
  static const double pill = 999.0;

  static const BorderRadius fieldBorder = BorderRadius.all(
    Radius.circular(field),
  );
  static const BorderRadius badgeBorder = BorderRadius.all(
    Radius.circular(badge),
  );
  static const BorderRadius cardBorder = BorderRadius.all(
    Radius.circular(card),
  );
  static const BorderRadius buttonBorder = BorderRadius.all(
    Radius.circular(button),
  );
  static const BorderRadius pillBorder = BorderRadius.all(
    Radius.circular(pill),
  );
}

/// Dimensiones mínimas y tamaños consistentes de controles e iconografía.
class AppSizes {
  AppSizes._();

  static const double buttonHeight = 48.0;
  static const double fieldHeight = 48.0;
  static const double iconSm = 20.0;
  static const double iconMd = 24.0;
  static const double avatarSm = 36.0;
  static const double avatarMd = 44.0;
  static const double avatarLg = 64.0;
  static const double topBarHeight = 56.0;
  static const double bottomBarHeight = 64.0;
}
