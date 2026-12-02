import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../app/theme/app_typography.dart';

/// Avatar circular con iniciales de respaldo para cliente, comercio o repartidor.
class BdAvatar extends StatelessWidget {
  final String name;
  final double size;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const BdAvatar({
    super.key,
    required this.name,
    this.size = AppSizes.avatarMd,
    this.backgroundColor,
    this.foregroundColor,
  });

  String get _initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? AppColors.primarySoft;
    final fg = foregroundColor ?? AppColors.primary;
    final fontSize = (size * 0.36).clamp(12.0, 24.0);

    return CircleAvatar(
      radius: size / 2,
      backgroundColor: bg,
      foregroundColor: fg,
      child: Text(
        _initials,
        style: AppTypography.bodySemibold.copyWith(
          color: fg,
          fontSize: fontSize,
        ),
      ),
    );
  }
}
