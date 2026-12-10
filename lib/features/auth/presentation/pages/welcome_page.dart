import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../location/presentation/routes/location_routes.dart';
import '../routes/auth_routes.dart';

class WelcomePage extends StatelessWidget {
  /// Permite controlar la visibilidad de los accesos directos de exploración;
  /// por defecto se ocultan en builds release (`!kReleaseMode`).
  final bool? showDemoShortcuts;

  const WelcomePage({super.key, this.showDemoShortcuts});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'BD · BEBIDAS DELIVERY',
        title: 'Bebidas Delivery',
        showBack: false,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: EdgeInsets.all(
                        constraints.maxWidth >= 600
                            ? AppSpacing.xxl
                            : AppSpacing.xl,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: AppRadius.cardBorder,
                      ),
                      child: LayoutBuilder(
                        builder: (context, heroConstraints) {
                          final isWide = heroConstraints.maxWidth >= 520;
                          final copy = Column(
                            crossAxisAlignment: isWide
                                ? CrossAxisAlignment.start
                                : CrossAxisAlignment.center,
                            children: [
                              Text(
                                'BEBIDAS · COMERCIOS · EVENTOS',
                                style: AppTypography.label.copyWith(
                                  color: AppColors.onPrimary.withValues(
                                    alpha: 0.85,
                                  ),
                                  letterSpacing: 1.1,
                                ),
                                textAlign: isWide
                                    ? TextAlign.left
                                    : TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'Todo para brindar, en un solo lugar.',
                                style: AppTypography.title.copyWith(
                                  fontSize: 24,
                                  height: 1.2,
                                  color: AppColors.onPrimary,
                                ),
                                textAlign: isWide
                                    ? TextAlign.left
                                    : TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'Encuentra comercios, coordina tu entrega y '
                                'conecta con servicios para tus eventos.',
                                style: AppTypography.body.copyWith(
                                  color: AppColors.onPrimary.withValues(
                                    alpha: 0.9,
                                  ),
                                ),
                                textAlign: isWide
                                    ? TextAlign.left
                                    : TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.xl),
                              Wrap(
                                alignment: isWide
                                    ? WrapAlignment.start
                                    : WrapAlignment.center,
                                spacing: AppSpacing.md,
                                runSpacing: AppSpacing.sm,
                                children: [
                                  BdAccentButton(
                                    label: 'Iniciar Sesión',
                                    icon: Icons.login,
                                    fullWidth: false,
                                    onPressed: () => Navigator.pushNamed(
                                      context,
                                      AuthRoutes.login,
                                    ),
                                  ),
                                  BdSecondaryButton(
                                    label: 'Crear cuenta',
                                    icon: Icons.person_add_alt_1,
                                    fullWidth: false,
                                    onPressed: () => Navigator.pushNamed(
                                      context,
                                      AuthRoutes.register,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );

                          final illustration = const _HeroIllustration();

                          return isWide
                              ? Row(
                                  children: [
                                    Expanded(flex: 6, child: copy),
                                    const SizedBox(width: AppSpacing.lg),
                                    Expanded(flex: 4, child: illustration),
                                  ],
                                )
                              : Column(
                                  children: [
                                    illustration,
                                    const SizedBox(height: AppSpacing.md),
                                    copy,
                                  ],
                                );
                        },
                      ),
                    ),
                    if (showDemoShortcuts ??
                        (!kReleaseMode && !SupabaseConfig.isConfigured)) ...[
                      const SizedBox(height: AppSpacing.xl),
                      Text('Explora la plataforma', style: AppTypography.title),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Elige una sección para conocer sus herramientas.',
                        style: AppTypography.helper,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      LayoutBuilder(
                        builder: (context, gridConstraints) {
                          final columns = gridConstraints.maxWidth >= 560
                              ? 2
                              : 1;
                          final itemWidth = columns == 2
                              ? (gridConstraints.maxWidth - AppSpacing.md) / 2
                              : gridConstraints.maxWidth;
                          final shortcuts = [
                            _ShortcutData(
                              icon: Icons.storefront_outlined,
                              title: 'Administrar comercios',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/stores'),
                            ),
                            _ShortcutData(
                              icon: Icons.map_outlined,
                              title: 'Ver mapa de comercios cercanos',
                              onTap: () => Navigator.pushNamed(
                                context,
                                LocationRoutes.mapa,
                              ),
                            ),
                            _ShortcutData(
                              icon: Icons.celebration_outlined,
                              title: 'Servicios para Eventos',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/eventos'),
                            ),
                            _ShortcutData(
                              icon: Icons.forum_outlined,
                              title: 'Chat y avisos',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/chat'),
                            ),
                            _ShortcutData(
                              icon: Icons.receipt_long_outlined,
                              title: 'Mis pedidos',
                              onTap: () =>
                                  Navigator.pushNamed(context, '/pedidos'),
                            ),
                            _ShortcutData(
                              icon: Icons.handshake_outlined,
                              title: 'Negociar entrega',
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/entregas/negociacion',
                                arguments: 'req-demo-01',
                              ),
                            ),
                            _ShortcutData(
                              icon: Icons.history_outlined,
                              title: 'Historial de entregas',
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/entregas/historial',
                              ),
                            ),
                          ];

                          return Wrap(
                            spacing: AppSpacing.md,
                            runSpacing: AppSpacing.md,
                            children: shortcuts
                                .map(
                                  (item) => SizedBox(
                                    width: itemWidth,
                                    child: _WelcomeShortcut(
                                      icon: item.icon,
                                      title: item.title,
                                      onTap: item.onTap,
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroIllustration extends StatelessWidget {
  const _HeroIllustration();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 152,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.onPrimary.withValues(alpha: 0.12),
          ),
        ),
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.onPrimary.withValues(alpha: 0.14),
          ),
          child: const Icon(
            Icons.local_bar,
            size: 52,
            color: AppColors.onPrimary,
          ),
        ),
        const Positioned(
          left: 16,
          bottom: 10,
          child: _HeroBadge(icon: Icons.storefront),
        ),
        const Positioned(
          right: 14,
          top: 14,
          child: _HeroBadge(icon: Icons.delivery_dining),
        ),
        const Positioned(
          right: 22,
          bottom: 10,
          child: _HeroBadge(icon: Icons.celebration),
        ),
      ],
    ),
  );
}

class _HeroBadge extends StatelessWidget {
  final IconData icon;

  const _HeroBadge({required this.icon});

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 20,
    backgroundColor: AppColors.accent,
    foregroundColor: AppColors.onAccent,
    child: Icon(icon, size: AppSizes.iconSm),
  );
}

class _ShortcutData {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _ShortcutData({
    required this.icon,
    required this.title,
    required this.onTap,
  });
}

class _WelcomeShortcut extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _WelcomeShortcut({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: AppSizes.iconSm, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySemibold,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          const Icon(
            Icons.chevron_right,
            size: AppSizes.iconSm,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}
