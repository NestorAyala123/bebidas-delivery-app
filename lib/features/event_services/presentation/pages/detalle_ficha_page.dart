import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/presentation/state/current_identity.dart';
import '../../../chat/domain/entities/chat_conversation.dart';
import '../../../chat/presentation/chat_launcher.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/consulta_servicio.dart';
import '../../domain/entities/event_service.dart';
import '../../domain/entities/ficha_servicio.dart';
import 'solicitar_consulta_page.dart';

/// Pantalla para consultar la ficha completa de un proveedor de eventos.
class DetalleFichaPage extends StatelessWidget {
  final FichaServicio ficha;

  const DetalleFichaPage({super.key, required this.ficha});

  @override
  Widget build(BuildContext context) {
    final identity = currentIdentity();
    final canRequestQuote =
        identity == null || identity.rbacRole == Role.client;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'SERVICE-02 · DETALLE',
        title: 'Ficha de Proveedor',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Cabecera con Icono y Tipo de Servicio
                  BdCard(
                    backgroundColor: AppColors.primarySoft,
                    borderColor: AppColors.primaryBorder,
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.onPrimary,
                          child: Icon(
                            _getIconForType(ficha.serviceType),
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BdStatusBadge(
                                label: _getLabelForType(ficha.serviceType)
                                    .toUpperCase(),
                                tone: BdStatusTone.accepted,
                                compact: true,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(ficha.title, style: AppTypography.title),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Tarjeta de Precio Estimado
                  BdCard(
                    backgroundColor: AppColors.accentSoft,
                    borderColor: AppColors.accentBorder,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final info = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tarifa / Presupuesto Estimado',
                              style: AppTypography.bodySemibold,
                            ),
                            Text(
                              'Precio referencial en USD para eventos',
                              style: AppTypography.helper,
                            ),
                          ],
                        );
                        final price = Text(
                          '\$${ficha.estimatedPrice.toStringAsFixed(2)}',
                          style: AppTypography.title.copyWith(
                            fontSize: 22,
                            color: AppColors.accent,
                          ),
                        );

                        if (constraints.maxWidth < 360) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              info,
                              const SizedBox(height: AppSpacing.sm),
                              price,
                            ],
                          );
                        }
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: info),
                            const SizedBox(width: AppSpacing.sm),
                            price,
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Ubicación y Contacto
                  Text(
                    'Información del Proveedor',
                    style: AppTypography.subtitle,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  BdCard(
                    child: Column(
                      children: [
                        _InfoRow(
                          icon: Icons.location_on,
                          title: 'Zona de Cobertura',
                          subtitle: ficha.locationLabel,
                          color: AppColors.accent,
                        ),
                        const Divider(height: AppSpacing.lg),
                        _InfoRow(
                          icon: Icons.phone,
                          title: 'Teléfono / WhatsApp',
                          subtitle: ficha.contactPhone,
                          color: AppColors.primary,
                        ),
                        const Divider(height: AppSpacing.lg),
                        _InfoRow(
                          icon: Icons.verified_user,
                          title: 'Estado del Servicio',
                          subtitle: ficha.isAvailable
                              ? 'Disponible para contrataciones'
                              : 'No disponible temporalmente',
                          color: ficha.isAvailable
                              ? AppColors.info
                              : AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Descripción Detallada
                  Text('Descripción y Alcance', style: AppTypography.subtitle),
                  const SizedBox(height: AppSpacing.sm),
                  BdCard(
                    child: Text(ficha.description, style: AppTypography.body),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Acción principal: solicitar cotización / consulta
                  if (canRequestQuote) ...[
                    BdAccentButton(
                      onPressed: () => _openConsulta(context),
                      icon: Icons.request_quote_outlined,
                      label: 'Solicitar Cotización / Consulta',
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],

                  // Botones de Acción
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final callButton = BdSecondaryButton(
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Contactando a: ${ficha.contactPhone}',
                              ),
                            ),
                          );
                        },
                        icon: Icons.call,
                        label: 'Llamar',
                      );
                      final chatButton = ElevatedButton.icon(
                        onPressed: () => ChatLauncher.open(
                          context,
                          counterpartId: ficha.providerId,
                          counterpartName: 'Proveedor ${ficha.providerId}',
                          role: ChatPeerRole.eventProvider,
                          contextId: ficha.id,
                          contextLabel: ficha.title,
                        ),
                        icon: const Icon(Icons.chat),
                        label: const Text('Contactar Chat'),
                      );

                      if (constraints.maxWidth < 420) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            callButton,
                            const SizedBox(height: AppSpacing.sm),
                            chatButton,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: callButton),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: chatButton),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openConsulta(BuildContext context) async {
    final created = await Navigator.push<ConsultaServicio>(
      context,
      MaterialPageRoute(builder: (_) => SolicitarConsultaPage(ficha: ficha)),
    );

    if (created != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Consulta enviada al proveedor de "${ficha.title}"'),
        ),
      );
    }
  }

  static IconData _getIconForType(EventServiceType type) {
    switch (type) {
      case EventServiceType.bartender:
        return Icons.local_bar;
      case EventServiceType.iceAndCoolers:
        return Icons.ac_unit;
      case EventServiceType.soundAndDj:
        return Icons.speaker_group;
      case EventServiceType.customCocktailBar:
        return Icons.liquor;
      case EventServiceType.other:
        return Icons.celebration;
    }
  }

  static String _getLabelForType(EventServiceType type) {
    switch (type) {
      case EventServiceType.bartender:
        return 'Bartender';
      case EventServiceType.iceAndCoolers:
        return 'Hielo & Enfriadores';
      case EventServiceType.soundAndDj:
        return 'Sonido & DJ';
      case EventServiceType.customCocktailBar:
        return 'Barra de Cocteles';
      case EventServiceType.other:
        return 'Otro Servicio';
    }
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  const _InfoRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withAlpha(25),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
