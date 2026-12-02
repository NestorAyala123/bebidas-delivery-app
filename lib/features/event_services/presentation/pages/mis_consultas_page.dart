import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../chat/domain/entities/chat_conversation.dart';
import '../../../chat/presentation/chat_launcher.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../domain/entities/consulta_servicio.dart';
import '../../domain/usecases/crear_consulta_servicio_use_case.dart';
import '../../domain/usecases/obtener_consultas_servicio_use_case.dart';
import '../../infrastructure/repositories/in_memory_consulta_servicio_repository.dart';
import '../controllers/consultas_controller.dart';

enum _ConsultaFilter { todas, pendientes, respondidas, aceptadas }

/// Pantalla de seguimiento de las consultas / cotizaciones de eventos.
///
/// El cliente puede revisar el estado de cada solicitud y abrir un canal
/// directo de chat con el proveedor (módulo Chat de Nibia).
class MisConsultasPage extends StatefulWidget {
  final ConsultasController? controller;
  final String customerId;
  final String? providerId;

  const MisConsultasPage({
    super.key,
    this.controller,
    this.customerId = 'customer-demo',
    this.providerId,
  });

  @override
  State<MisConsultasPage> createState() => _MisConsultasPageState();
}

class _MisConsultasPageState extends State<MisConsultasPage> {
  late final ConsultasController _controller;
  late final bool _isControllerInternal;
  _ConsultaFilter _filter = _ConsultaFilter.todas;

  @override
  void initState() {
    super.initState();

    if (widget.controller != null) {
      _controller = widget.controller!;
      _isControllerInternal = false;
    } else {
      _isControllerInternal = true;
      final crear =
          ServiceLocator.instance.isRegistered<CrearConsultaServicioUseCase>()
          ? ServiceLocator.instance.get<CrearConsultaServicioUseCase>()
          : null;
      final obtener =
          ServiceLocator.instance
              .isRegistered<ObtenerConsultasServicioUseCase>()
          ? ServiceLocator.instance.get<ObtenerConsultasServicioUseCase>()
          : null;

      if (crear != null && obtener != null) {
        _controller = ConsultasController(
          crearConsultaServicioUseCase: crear,
          obtenerConsultasServicioUseCase: obtener,
        );
      } else {
        final repo = InMemoryConsultaServicioRepository();
        _controller = ConsultasController(
          crearConsultaServicioUseCase: CrearConsultaServicioUseCase(repo),
          obtenerConsultasServicioUseCase: ObtenerConsultasServicioUseCase(
            repo,
          ),
        );
      }
    }

    _controller.addListener(_onControllerUpdate);

    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _load() {
    if (widget.providerId != null && widget.providerId!.trim().isNotEmpty) {
      return _controller.loadConsultas(providerId: widget.providerId);
    }
    return _controller.loadConsultas(customerId: widget.customerId);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    if (_isControllerInternal) {
      _controller.dispose();
    }
    super.dispose();
  }

  List<ConsultaServicio> get _filteredConsultas {
    switch (_filter) {
      case _ConsultaFilter.todas:
        return _controller.consultas;
      case _ConsultaFilter.pendientes:
        return _controller.consultas
            .where(
              (consulta) => consulta.status == ConsultaServicioStatus.pendiente,
            )
            .toList();
      case _ConsultaFilter.respondidas:
        return _controller.consultas
            .where(
              (consulta) =>
                  consulta.status == ConsultaServicioStatus.respondida,
            )
            .toList();
      case _ConsultaFilter.aceptadas:
        return _controller.consultas
            .where(
              (consulta) => consulta.status == ConsultaServicioStatus.aceptada,
            )
            .toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'SERVICE-03 · CONSULTAS',
        title: 'Mis Consultas de Eventos',
        extraActions: [
          // Acceso al chat desde servicios (módulo chat).
          const ChatInboxButton(),
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Actualizar historial',
            onPressed: _load,
          ),
        ],
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_controller.isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Consultando tus solicitudes de eventos...',
              style: AppTypography.body,
            ),
          ],
        ),
      );
    }

    if (_controller.errorMessage != null && _controller.consultas.isEmpty) {
      return Center(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: BdFeedbackBanner(
              tone: BdFeedbackTone.error,
              message: _controller.errorMessage!,
              action: BdPrimaryButton(
                onPressed: _load,
                icon: Icons.refresh,
                label: 'Reintentar',
                fullWidth: false,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        _buildFilterBar(context),
        Expanded(
          child: _filteredConsultas.isEmpty
              ? _buildEmptyState(context)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    itemCount: _filteredConsultas.length,
                    itemBuilder: (context, index) {
                      final consulta = _filteredConsultas[index];
                      return _ConsultaCard(
                        consulta: consulta,
                        onChat: () => _openChat(context, consulta),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final filters = <(_ConsultaFilter, String, int)>[
      (_ConsultaFilter.todas, 'Todas', _controller.consultas.length),
      (_ConsultaFilter.pendientes, 'Pendientes', _controller.pendingCount),
      (_ConsultaFilter.respondidas, 'Respondidas', _controller.answeredCount),
      (_ConsultaFilter.aceptadas, 'Aceptadas', _controller.acceptedCount),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: filters.map((item) {
          final (filter, label, count) = item;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text('$label ($count)'),
              selected: _filter == filter,
              onSelected: (_) => setState(() => _filter = filter),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: BdEmptyState(
          icon: Icons.event_note_outlined,
          title: 'Aún no tienes consultas de eventos',
          message:
              'Explora las fichas de proveedores y solicita una cotización '
              'para tu próximo evento.',
          actionLabel: 'Explorar servicios',
          onAction: () => Navigator.maybePop(context),
        ),
      ),
    );
  }

  Future<void> _openChat(
    BuildContext context,
    ConsultaServicio consulta,
  ) async {
    await ChatLauncher.open(
      context,
      counterpartId: consulta.providerId,
      counterpartName: 'Proveedor ${consulta.providerId}',
      role: ChatPeerRole.eventProvider,
      contextId: consulta.serviceId,
      contextLabel: consulta.serviceTitle,
      initialMessage: ChatLauncher.buildConsultationMessage(
        serviceTitle: consulta.serviceTitle,
        eventDate: consulta.eventDate,
        guestCount: consulta.guestCount,
        location: consulta.location,
      ),
    );
  }
}

class _ConsultaCard extends StatelessWidget {
  final ConsultaServicio consulta;
  final VoidCallback onChat;

  const _ConsultaCard({required this.consulta, required this.onChat});

  @override
  Widget build(BuildContext context) {
    return BdCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(consulta.serviceTitle, style: AppTypography.subtitle),
              _StatusChip(status: consulta.status),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _InfoItem(
                icon: Icons.calendar_today_outlined,
                label: _formatEventDate(consulta.eventDate),
              ),
              _InfoItem(
                icon: Icons.groups_outlined,
                label: '${consulta.guestCount} invitados',
              ),
              if (consulta.budgetOffered > 0)
                _InfoItem(
                  icon: Icons.attach_money,
                  label:
                      '\$${consulta.budgetOffered.toStringAsFixed(2)} USD ofrecidos',
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          _InfoItem(icon: Icons.location_on_outlined, label: consulta.location),
          if (consulta.notes.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: AppRadius.fieldBorder,
                border: Border.all(color: AppColors.border),
              ),
              child: Text(consulta.notes, style: AppTypography.helper),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.storefront_outlined,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Proveedor: ${consulta.providerId}',
                      style: AppTypography.helper,
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: onChat,
                icon: const Icon(Icons.chat_bubble_outline, size: 16),
                label: const Text('Chat con Nibia'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatEventDate(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    return '$day/$month/${parsed.year}';
  }
}

class _StatusChip extends StatelessWidget {
  final ConsultaServicioStatus status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (status) {
      ConsultaServicioStatus.pendiente => ('Pendiente', BdStatusTone.pending),
      ConsultaServicioStatus.respondida => (
        'Respondida',
        BdStatusTone.inTransit,
      ),
      ConsultaServicioStatus.aceptada => ('Aceptada', BdStatusTone.accepted),
      ConsultaServicioStatus.rechazada => ('Rechazada', BdStatusTone.rejected),
      ConsultaServicioStatus.cancelada => ('Cancelada', BdStatusTone.neutral),
    };

    return BdStatusBadge(label: label, tone: tone, compact: true);
  }
}

class _InfoItem extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoItem({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.primary),
        const SizedBox(width: 3),
        Flexible(child: Text(label, style: const TextStyle(fontSize: 12))),
      ],
    );
  }
}
