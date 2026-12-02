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
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/state/current_identity.dart';
import '../../../auth/presentation/widgets/role_access_gate.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/event_service.dart';
import '../../domain/entities/ficha_servicio.dart';
import '../../domain/usecases/obtener_servicios_use_case.dart';
import '../../domain/usecases/publicar_ficha_use_case.dart';
import '../../infrastructure/repositories/in_memory_ficha_servicio_repository.dart';
import '../controllers/event_services_controller.dart';
import 'detalle_ficha_page.dart';
import 'mis_consultas_page.dart';
import 'publicar_ficha_page.dart';

/// Pantalla para consultar y filtrar las fichas básicas de proveedores de eventos.
///
/// Implementa:
/// - Consulta de fichas desde el caso de uso y repositorio en infraestructura.
/// - Filtrado interactivo por categorías de evento (Bartender, Hielo, Sonido, Barra, etc.).
/// - Buscador por texto en tiempo real.
/// - Acceso a publicación de nuevas fichas mediante [PublicarFichaPage].
/// - Consulta detallada de la ficha mediante [DetalleFichaPage].
class ListadoServiciosPage extends StatefulWidget {
  final EventServicesController? controller;

  const ListadoServiciosPage({super.key, this.controller});

  @override
  State<ListadoServiciosPage> createState() => _ListadoServiciosPageState();
}

class _ListadoServiciosPageState extends State<ListadoServiciosPage> {
  late final EventServicesController _controller;
  bool _isControllerInternal = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();

    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      _isControllerInternal = true;
      final obtener =
          ServiceLocator.instance.isRegistered<ObtenerServiciosUseCase>()
          ? ServiceLocator.instance.get<ObtenerServiciosUseCase>()
          : null;
      final publicar =
          ServiceLocator.instance.isRegistered<PublicarFichaUseCase>()
          ? ServiceLocator.instance.get<PublicarFichaUseCase>()
          : null;

      if (obtener != null && publicar != null) {
        _controller = EventServicesController(
          obtenerServiciosUseCase: obtener,
          publicarFichaUseCase: publicar,
        );
      } else {
        // Fallback autónomo si la pantalla se prueba sin contenedor previo
        final repo = InMemoryFichaServicioRepository();
        _controller = EventServicesController(
          obtenerServiciosUseCase: ObtenerServiciosUseCase(repo),
          publicarFichaUseCase: PublicarFichaUseCase(repo),
        );
      }
    }

    _controller.addListener(_onControllerUpdate);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.loadFichas();
    });
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _searchController.dispose();
    if (_isControllerInternal) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = currentIdentity();
    final session = sl.isRegistered<AuthController>()
        ? sl.get<AuthController>().session
        : null;
    final showProviderBottomBar =
        session != null && session.user.isEventProvider;
    final canPublish =
        identity?.rbacRole == Role.eventProvider ||
        (identity == null && widget.controller != null);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'SERVICE-01 · EVENTOS',
        title: 'Servicios para Eventos',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.history, size: AppSizes.iconMd),
            tooltip: 'Mis Consultas de Eventos',
            onPressed: () => _navigateToMisConsultas(identity),
          ),
          if (canPublish)
            IconButton(
              icon: const Icon(Icons.add_circle_outline, size: AppSizes.iconMd),
              tooltip: 'Publicar Ficha',
              onPressed: _navigateToPublish,
            ),
        ],
      ),
      bottomNavigationBar: showProviderBottomBar
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.exploreOrCatalog,
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            // ── Barra de Búsqueda ───────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Buscar proveedor o servicio...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _controller.setSearchQuery('');
                          },
                        )
                      : null,
                ),
                onChanged: (val) => _controller.setSearchQuery(val),
              ),
            ),

            // ── Selector de Categorías (Chips) ──────────────────────────────
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  FilterChip(
                    label: const Text('Todos'),
                    selected: _controller.selectedType == null,
                    onSelected: (_) => _controller.filterByType(null),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ...EventServiceType.values.map((type) {
                    final isSelected = _controller.selectedType == type;
                    return Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: FilterChip(
                        label: Text(_typeLabel(type)),
                        selected: isSelected,
                        onSelected: (_) => _controller.filterByType(type),
                      ),
                    );
                  }),
                ],
              ),
            ),

            // ── Estado de Carga o Error ─────────────────────────────────────
            if (_controller.isLoading)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const CircularProgressIndicator(color: AppColors.primary),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Consultando fichas de eventos...',
                        style: AppTypography.body,
                      ),
                    ],
                  ),
                ),
              )
            else if (_controller.errorMessage != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: AppSpacing.screenPadding,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: BdFeedbackBanner(
                        tone: BdFeedbackTone.error,
                        message: _controller.errorMessage!,
                        action: BdPrimaryButton(
                          onPressed: () => _controller.loadFichas(),
                          icon: Icons.refresh,
                          label: 'Reintentar',
                          fullWidth: false,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (_controller.filteredFichas.isEmpty)
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: AppSpacing.screenPadding,
                    child: BdEmptyState(
                      icon: Icons.event_busy,
                      title: 'Sin resultados',
                      message: 'No se encontraron fichas para este criterio',
                      actionLabel: 'Limpiar filtros',
                      onAction: () {
                        _searchController.clear();
                        _controller.setSearchQuery('');
                        _controller.filterByType(null);
                      },
                    ),
                  ),
                ),
              )
            else
              // ── Lista de Fichas Básicas ───────────────────────────────────
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    88,
                  ),
                  itemCount: _controller.filteredFichas.length,
                  itemBuilder: (context, index) {
                    final ficha = _controller.filteredFichas[index];
                    return _FichaCard(
                      ficha: ficha,
                      onTap: () => _navigateToDetail(ficha),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: canPublish
          ? FloatingActionButton.extended(
              onPressed: _navigateToPublish,
              icon: const Icon(Icons.add),
              label: const Text('Publicar servicio'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            )
          : null,
    );
  }

  void _navigateToDetail(FichaServicio ficha) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoleAccessGate(
          title: 'Ficha de proveedor',
          allowedRoles: const {Role.client, Role.eventProvider},
          child: DetalleFichaPage(ficha: ficha),
        ),
      ),
    );
  }

  void _navigateToMisConsultas(IdentityContract? identity) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoleAccessGate(
          title: 'Consultas de eventos',
          allowedRoles: const {Role.client, Role.eventProvider},
          child: MisConsultasPage(
            customerId: identity?.id ?? 'customer-demo',
            providerId: identity?.rbacRole == Role.eventProvider
                ? identity!.id
                : null,
          ),
        ),
      ),
    );
  }

  void _navigateToPublish() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RoleAccessGate(
          title: 'Publicar servicio',
          allowedRoles: const {Role.eventProvider},
          child: PublicarFichaPage(controller: _controller),
        ),
      ),
    );

    if (created == true) {
      _controller.loadFichas();
    }
  }

  static String _typeLabel(EventServiceType type) => switch (type) {
    EventServiceType.bartender => 'Bartender',
    EventServiceType.iceAndCoolers => 'Hielo & Enfriadores',
    EventServiceType.soundAndDj => 'Sonido & DJ',
    EventServiceType.customCocktailBar => 'Barra de Cocteles',
    EventServiceType.other => 'Otro',
  };
}

// ── FichaCard Widget ─────────────────────────────────────────────────────────

class _FichaCard extends StatelessWidget {
  final FichaServicio ficha;
  final VoidCallback onTap;

  const _FichaCard({required this.ficha, required this.onTap});

  static const Map<EventServiceType, IconData> _icons = {
    EventServiceType.bartender: Icons.sports_bar,
    EventServiceType.iceAndCoolers: Icons.ac_unit,
    EventServiceType.soundAndDj: Icons.music_note,
    EventServiceType.customCocktailBar: Icons.local_bar,
    EventServiceType.other: Icons.miscellaneous_services,
  };

  @override
  Widget build(BuildContext context) {
    final icon = _icons[ficha.serviceType] ?? Icons.miscellaneous_services;

    return BdCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Icon badge
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
            ),
            child: Icon(icon, color: AppColors.primary, size: 28),
          ),
          const SizedBox(width: AppSpacing.md),
          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ficha.title, style: AppTypography.subtitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  ficha.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _InfoChip(
                      icon: Icons.location_on,
                      label: ficha.locationLabel,
                    ),
                    BdStatusBadge(
                      label: '\$${ficha.estimatedPrice.toStringAsFixed(0)} USD',
                      tone: BdStatusTone.pending,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                BdSecondaryButton(
                  onPressed: onTap,
                  icon: Icons.visibility_outlined,
                  label: 'Consultar ficha',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}
