import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../chat/presentation/chat_launcher.dart';
import '../../domain/entities/geo_coordinates.dart';
import '../../domain/entities/nearby_store.dart';
import '../../domain/usecases/obtener_comercios_cercanos_use_case.dart';
import '../../domain/usecases/obtener_ubicacion_actual_use_case.dart';
import '../controllers/location_map_controller.dart';

/// Pantalla principal del módulo de Ubicación y Mapas (Semana 2).
///
/// Implementa:
/// - Verificación y solicitud de permiso de GPS.
/// - Mensaje de advertencia amigable si se deniega el permiso, con opción de reintento.
/// - Mapa interactivo (OpenStreetMap) con marcador de la ubicación actual del usuario.
/// - Marcadores con datos de prueba de comercios cercanos y distancias calculadas (Haversine).
/// - Herramientas de prueba/demostración para alternar entre GPS real, denegación y simulación.
class MapaProximoPage extends StatefulWidget {
  final LocationMapController? controller;

  const MapaProximoPage({super.key, this.controller});

  @override
  State<MapaProximoPage> createState() => _MapaProximoPageState();
}

class _MapaProximoPageState extends State<MapaProximoPage> {
  late final LocationMapController _controller;
  late final MapController _mapController;
  bool _isControllerInternal = false;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();

    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      _isControllerInternal = true;
      // Resolver dependencias desde el contenedor o instanciar con repositorio
      final obtenerUbicacion =
          ServiceLocator.instance.isRegistered<ObtenerUbicacionActualUseCase>()
          ? ServiceLocator.instance.get<ObtenerUbicacionActualUseCase>()
          : null;
      final obtenerComercios =
          ServiceLocator.instance
              .isRegistered<ObtenerComerciosCercanosUseCase>()
          ? ServiceLocator.instance.get<ObtenerComerciosCercanosUseCase>()
          : null;

      if (obtenerUbicacion != null && obtenerComercios != null) {
        _controller = LocationMapController(
          obtenerUbicacionActualUseCase: obtenerUbicacion,
          obtenerComerciosCercanosUseCase: obtenerComercios,
        );
      } else {
        // Fallback seguro si se abre la pantalla antes de inicializar el inyector
        _controller = LocationMapController(
          obtenerUbicacionActualUseCase: ObtenerUbicacionActualUseCase(
            ServiceLocator.instance.get(),
          ),
          obtenerComerciosCercanosUseCase: ObtenerComerciosCercanosUseCase(
            ServiceLocator.instance.get(),
          ),
        );
      }
    }

    _controller.addListener(_onControllerUpdate);

    // Iniciar la obtención de ubicación al montar la vista
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.loadCurrentLocation();
    });
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    setState(() {});

    // Centrar el mapa cuando se obtiene una nueva posición válida una vez montado
    final pos = _controller.userPosition;
    if (pos != null && _controller.isSuccess) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(LatLng(pos.latitude, pos.longitude), 15.0);
        } catch (_) {
          // Si el widget FlutterMap aún no ha sido renderizado por primera vez
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    if (_isControllerInternal) {
      _controller.dispose();
    }
    _mapController.dispose();
    super.dispose();
  }

  UserSession? get _session => sl.isRegistered<AuthController>()
      ? sl.get<AuthController>().session
      : null;

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final showClientBottomBar = session != null && session.user.isClient;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'GEO-01 · UBICACIÓN',
        title: 'Comercios Cercanos (GPS)',
        extraActions: [
          PopupMenuButton<String>(
            tooltip: 'Opciones de Prueba / Demostración',
            icon: const Icon(Icons.more_vert, size: AppSizes.iconMd),
            onSelected: (value) {
              if (value == 'gps_real') {
                _controller.loadCurrentLocation();
              } else if (value == 'simulate_denied') {
                _controller.simulatePermissionDenied();
              } else if (value == 'simulate_permanent_denied') {
                _controller.simulatePermissionPermanentlyDenied();
              } else if (value == 'simulate_disabled') {
                _controller.simulateServiceDisabled();
              } else if (value == 'simulate_success') {
                _controller.useSimulatedLocation();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'gps_real',
                child: Row(
                  children: [
                    Icon(Icons.gps_fixed, size: 20, color: AppColors.info),
                    SizedBox(width: 8),
                    Expanded(child: Text('Solicitar GPS Real')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'simulate_denied',
                child: Row(
                  children: [
                    Icon(Icons.location_off, size: 20, color: AppColors.error),
                    SizedBox(width: 8),
                    Expanded(child: Text('Simular Permiso Denegado')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'simulate_permanent_denied',
                child: Row(
                  children: [
                    Icon(Icons.block, size: 20, color: AppColors.accent),
                    SizedBox(width: 8),
                    Expanded(child: Text('Simular Denegado Permanente')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'simulate_disabled',
                child: Row(
                  children: [
                    Icon(Icons.gps_off, size: 20, color: AppColors.accent),
                    SizedBox(width: 8),
                    Expanded(child: Text('Simular GPS Apagado')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'simulate_success',
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    SizedBox(width: 8),
                    Expanded(child: Text('Usar Ubicación de Prueba')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: showClientBottomBar
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.exploreOrCatalog,
            )
          : null,
      body: SafeArea(child: _buildBody(context)),
      floatingActionButton: _controller.userPosition != null
          ? FloatingActionButton.extended(
              onPressed: () {
                final pos = _controller.userPosition!;
                _mapController.move(LatLng(pos.latitude, pos.longitude), 15.5);
              },
              icon: const Icon(Icons.my_location),
              label: const Text('Mi ubicación'),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            )
          : null,
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_controller.isLoading) {
      return Center(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppColors.primary),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Obteniendo ubicación GPS...',
                style: AppTypography.subtitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Calculando tiendas y licorerías cercanas',
                style: AppTypography.helper,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // ── ESTADO: PERMISO DENEGADO ──────────────────────────────────────────
    if (_controller.isPermissionDenied) {
      return _buildPermissionDeniedView(context);
    }

    // ── ESTADO: TIMEOUT / SIN SEÑAL GPS ───────────────────────────────────
    if (_controller.isTimeout) {
      return _buildTimeoutView(context);
    }

    // ── ESTADO: SERVICIO DESACTIVADO O ERROR ──────────────────────────────
    if (_controller.status == LocationStatus.serviceDisabled ||
        _controller.status == LocationStatus.error) {
      return _buildServiceDisabledView(context);
    }

    // ── ESTADO: ÉXITO (MAPA + LISTA DE COMERCIOS) ─────────────────────────
    if (_controller.isSuccess && _controller.userPosition != null) {
      return _buildMapWithStoresView(context);
    }

    return Center(
      child: Padding(
        padding: AppSpacing.screenPadding,
        child: BdPrimaryButton(
          onPressed: () => _controller.loadCurrentLocation(),
          icon: Icons.location_searching,
          label: 'Iniciar Detección de Ubicación',
          fullWidth: false,
        ),
      ),
    );
  }

  /// Vista mostrada explícitamente cuando el usuario deniega los permisos de GPS.
  ///
  /// Diferencia entre una denegación temporal ([LocationStatus.permissionDenied])
  /// y una permanente ([LocationStatus.permissionPermanentlyDenied]); en esta
  /// última el botón principal abre directamente los ajustes de la app.
  Widget _buildPermissionDeniedView(BuildContext context) {
    final isPermanent = _controller.isPermissionPermanentlyDenied;

    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: BdCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: const BoxDecoration(
                      color: AppColors.errorSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPermanent ? Icons.block : Icons.location_off,
                      size: 56,
                      color: AppColors.error,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  isPermanent
                      ? 'Permiso Denegado Permanentemente'
                      : 'Permiso de Ubicación Denegado',
                  style: AppTypography.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _controller.errorMessage ?? 'No es posible mostrar las licorerías y comercios cercanos porque el permiso de GPS fue denegado.',
                  style: AppTypography.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.md),
                BdFeedbackBanner(
                  tone: BdFeedbackTone.warning,
                  message: isPermanent
                      ? 'El sistema ya no volverá a mostrar el diálogo de permiso. Actívalo manualmente en los ajustes de la aplicación.'
                      : 'Puedes conceder el permiso en cualquier momento o explorar con una ubicación de prueba.',
                ),
                const SizedBox(height: AppSpacing.lg),
                BdPrimaryButton(
                  onPressed: isPermanent
                      ? () => _controller.openAppSettings()
                      : () => _controller.retryPermission(),
                  icon: isPermanent ? Icons.settings : Icons.refresh,
                  label: isPermanent
                      ? 'Abrir Ajustes de la Aplicación'
                      : 'Reintentar y Conceder Permiso',
                ),
                if (!isPermanent) ...[
                  const SizedBox(height: AppSpacing.sm),
                  BdSecondaryButton(
                    onPressed: () => _controller.openAppSettings(),
                    icon: Icons.settings,
                    label: 'Abrir Ajustes del Dispositivo',
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                TextButton.icon(
                  onPressed: () => _controller.useSimulatedLocation(),
                  icon: const Icon(Icons.science_outlined),
                  label: const Text(
                    'Ver con Ubicación Simulada (Modo Pruebas)',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Vista de fallback cuando el GPS no responde a tiempo o no hay señal.
  Widget _buildTimeoutView(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: BdCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: const BoxDecoration(
                      color: AppColors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.gps_fixed,
                      size: 56,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Sin Señal GPS',
                  style: AppTypography.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _controller.errorMessage ?? 'No pudimos obtener tu ubicación a tiempo. Puedes reintentar, usar coordenadas de prueba o ingresar tu dirección manualmente.',
                  style: AppTypography.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                BdPrimaryButton(
                  onPressed: () => _controller.loadCurrentLocation(),
                  icon: Icons.refresh,
                  label: 'Reintentar GPS',
                ),
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  onPressed: () => _showManualAddressDialog(context),
                  icon: Icons.edit_location_alt_outlined,
                  label: 'Ingresar Dirección Manual',
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton.icon(
                  onPressed: () => _controller.useSimulatedLocation(),
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('Usar Coordenadas de Prueba'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showManualAddressDialog(BuildContext context) async {
    final addressController = TextEditingController();

    final address = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ingresar dirección manual'),
        content: TextField(
          controller: addressController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Dirección o sector',
            hintText: 'Ej. Av. Flavio Reyes, Manta',
            prefixIcon: Icon(Icons.location_on_outlined),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, addressController.text.trim()),
            child: const Text('Usar dirección'),
          ),
        ],
      ),
    );

    addressController.dispose();

    if (address != null && address.isNotEmpty) {
      await _controller.useManualLocation(address);
    }
  }

  /// Vista mostrada si el sensor GPS está apagado en el dispositivo.
  Widget _buildServiceDisabledView(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: BdCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: const BoxDecoration(
                      color: AppColors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.gps_off,
                      size: 56,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'GPS Desactivado',
                  style: AppTypography.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _controller.errorMessage ??
                      'Por favor activa el GPS en tu teléfono.',
                  style: AppTypography.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                BdPrimaryButton(
                  onPressed: () => _controller.retryPermission(),
                  icon: Icons.refresh,
                  label: 'Reintentar',
                ),
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  onPressed: () => _controller.openLocationSettings(),
                  icon: Icons.settings_suggest_outlined,
                  label: 'Activar GPS en Ajustes',
                ),
                const SizedBox(height: AppSpacing.sm),
                TextButton.icon(
                  onPressed: () => _controller.useSimulatedLocation(),
                  icon: const Icon(Icons.science),
                  label: const Text('Usar ubicación simulada'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Vista con mapa interactivo y lista de comercios
  Widget _buildMapWithStoresView(BuildContext context) {
    final userPos = _controller.userPosition!;
    final userLatLng = LatLng(userPos.latitude, userPos.longitude);

    return Column(
      children: [
        // Banner indicador si el usuario ingresó una dirección manual
        if (_controller.manualAddress != null)
          Container(
            color: AppColors.infoSoft,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.edit_location_alt,
                  size: 16,
                  color: AppColors.info,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Dirección manual: ${_controller.manualAddress}',
                    style: AppTypography.helper.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => _controller.loadCurrentLocation(),
                  child: const Text('Usar GPS'),
                ),
              ],
            ),
          ),

        // Banner indicador si está en modo simulado (sin dirección manual)
        if (_controller.isSimulatedMode && _controller.manualAddress == null)
          Container(
            color: AppColors.accentSoft,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: AppColors.accent,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Modo Demostración: Coordenadas simuladas activas.',
                    style: AppTypography.helper.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _controller.loadCurrentLocation(),
                  child: const Text('Usar GPS Real'),
                ),
              ],
            ),
          ),

        // ── MAPA INTERACTIVO ────────────────────────────────────────────────
        Expanded(
          flex: 3,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: userLatLng,
                  initialZoom: 15.0,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.bebidas_delivery_app',
                  ),
                  MarkerLayer(
                    markers: [
                      // Marcador de la ubicación del usuario
                      Marker(
                        point: userLatLng,
                        width: 70,
                        height: 70,
                        child: const _UserLocationMarker(),
                      ),
                      // Marcadores con datos de prueba de comercios cercanos
                      ..._controller.nearbyStores.map((store) {
                        final storeLatLng = LatLng(
                          store.coordinates.latitude,
                          store.coordinates.longitude,
                        );
                        final isSelected =
                            _controller.selectedStore?.id == store.id;

                        return Marker(
                          point: storeLatLng,
                          width: 80,
                          height: 60,
                          child: GestureDetector(
                            onTap: () {
                              _controller.selectStore(store);
                              _mapController.move(storeLatLng, 16.0);
                              _showStoreModal(context, store);
                            },
                            child: _StoreMarker(
                              store: store,
                              isSelected: isSelected,
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ],
              ),

              // Chips superiores: coordenadas y contador de comercios.
              // Se comparten el ancho disponible para evitar solapamientos
              // en pantallas estrechas (320 px).
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(child: _CoordinatesChip(coordinates: userPos)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.storefront,
                            size: 16,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_controller.nearbyStores.length} tiendas',
                            style: AppTypography.label.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // ── LISTA DE COMERCIOS CERCANOS ──────────────────────────────────────
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Comercios en tu zona',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.subtitle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Calculado por Haversine',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: AppTypography.helper,
                      ),
                    ),
                  ],
                ),
              ),

              // Selector de radio de búsqueda
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Text(
                      'Radio:',
                      style: AppTypography.label.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Wrap(
                      spacing: 6,
                      children: [2.0, 5.0, 10.0].map((radius) {
                        final isSelected = _controller.searchRadiusKm == radius;
                        return ChoiceChip(
                          label: Text('${radius.toInt()} km'),
                          selected: isSelected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              _controller.updateSearchRadius(radius),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: _controller.filteredStores.isEmpty
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: AppSpacing.sm,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 40,
                                color: AppColors.textDisabled,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'No hay comercios en un radio de ${_controller.searchRadiusKm.toInt()} km',
                                style: AppTypography.helper,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdPrimaryButton(
                                onPressed: () =>
                                    _controller.updateSearchRadius(10.0),
                                icon: Icons.zoom_out_map,
                                label: 'Ampliar radio a 10 km',
                                fullWidth: false,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        // Deja espacio inferior para que el último comercio
                        // pueda desplazarse por encima del FAB "Mi ubicación"
                        // en pantallas pequeñas (320 x 568).
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.xs,
                          AppSpacing.md,
                          88,
                        ),
                        itemCount: _controller.filteredStores.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) {
                          final store = _controller.filteredStores[index];
                          final isSelected =
                              _controller.selectedStore?.id == store.id;

                          return BdCard(
                            backgroundColor: isSelected
                                ? AppColors.primarySoft
                                : AppColors.surface,
                            borderColor: isSelected
                                ? AppColors.primary
                                : AppColors.border,
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              selected: isSelected,
                              selectedTileColor: Colors.transparent,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: AppSpacing.xs,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: store.isOpen
                                    ? AppColors.primarySoft
                                    : AppColors.surfaceMuted,
                                child: Icon(
                                  Icons.storefront,
                                  color: store.isOpen
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                ),
                              ),
                              title: Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    store.name,
                                    style: AppTypography.bodySemibold,
                                  ),
                                  BdStatusBadge(
                                    label: store.isOpen ? 'Abierto' : 'Cerrado',
                                    tone: store.isOpen
                                        ? BdStatusTone.delivered
                                        : BdStatusTone.neutral,
                                    compact: true,
                                  ),
                                ],
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 2),
                                  Text(
                                    'A ${store.distanceKm.toStringAsFixed(2)} km de ti',
                                    style: AppTypography.helper,
                                  ),
                                  if (store.address.isNotEmpty)
                                    Text(
                                      store.address,
                                      style: AppTypography.helper,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                              trailing: IconButton(
                                tooltip: 'Centrar en el mapa',
                                icon: const Icon(
                                  Icons.pin_drop,
                                  color: AppColors.accent,
                                ),
                                onPressed: () {
                                  _controller.selectStore(store);
                                  _mapController.move(
                                    LatLng(
                                      store.coordinates.latitude,
                                      store.coordinates.longitude,
                                    ),
                                    16.0,
                                  );
                                },
                              ),
                              onTap: () {
                                _controller.selectStore(store);
                                _showStoreModal(context, store);
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showStoreModal(BuildContext context, NearbyStore store) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      // Permite que la hoja use toda la altura disponible y su contenido
      // pueda desplazarse en pantallas pequeñas (320 x 568) o con texto
      // ampliado, en lugar de desbordarse verticalmente.
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: store.isOpen
                          ? AppColors.primary
                          : AppColors.textSecondary,
                      foregroundColor: AppColors.onPrimary,
                      child: const Icon(Icons.storefront),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(store.name, style: AppTypography.title),
                              BdStatusBadge(
                                label: store.isOpen ? 'Abierto' : 'Cerrado',
                                tone: store.isOpen
                                    ? BdStatusTone.delivered
                                    : BdStatusTone.rejected,
                                compact: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Distancia: ${store.distanceKm.toStringAsFixed(2)} km (${store.formattedDistance})',
                            style: AppTypography.helper,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (store.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(store.description, style: AppTypography.body),
                  ),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(store.address, style: AppTypography.helper),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    const Icon(
                      Icons.access_time,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Horario: ${store.openingHours}',
                        style: AppTypography.helper,
                      ),
                    ),
                  ],
                ),
                if (store.phone.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      const Icon(
                        Icons.phone_outlined,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Tel: ${store.phone}',
                          style: AppTypography.helper,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                // Modalidades de entrega (RN02)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (store.hasOwnDelivery)
                      const _DeliveryBadge(
                        label: 'Delivery Propio',
                        icon: Icons.two_wheeler,
                        color: AppColors.info,
                      ),
                    if (store.allowsExternalDelivery)
                      const _DeliveryBadge(
                        label: 'Repartidor Externo',
                        icon: Icons.delivery_dining,
                        color: AppColors.accent,
                      ),
                    if (store.allowsPickup)
                      const _DeliveryBadge(
                        label: 'Retiro en Tienda',
                        icon: Icons.store,
                        color: AppColors.primary,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                BdPrimaryButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Comercio seleccionado: ${store.name}'),
                      ),
                    );
                  },
                  icon: Icons.shopping_bag_outlined,
                  label: 'Ver Catálogo de Bebidas',
                ),
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    ChatLauncher.openStoreChat(
                      context,
                      storeId: store.id,
                      storeName: store.name,
                    );
                  },
                  icon: Icons.chat_bubble_outline,
                  label: 'Chatear con el comercio',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DeliveryBadge extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  const _DeliveryBadge({
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ── WIDGETS DE MARCADORES ────────────────────────────────────────────────────

/// Marcador para la posición del usuario con halo pulsante
class _UserLocationMarker extends StatelessWidget {
  const _UserLocationMarker();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.blue.withAlpha(60),
            shape: BoxShape.circle,
          ),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: Colors.blue,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(Icons.my_location, color: Colors.white, size: 20),
          ),
        ),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.blue.shade900,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Tú',
            style: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

/// Marcador para tiendas con nombre y distancia
class _StoreMarker extends StatelessWidget {
  final NearbyStore store;
  final bool isSelected;

  const _StoreMarker({required this.store, required this.isSelected});

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? Colors.red : Colors.deepOrange;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: isSelected ? 2.5 : 1.5),
            boxShadow: [
              BoxShadow(
                color: color.withAlpha(80),
                blurRadius: 6,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Icon(Icons.storefront, color: color, size: 18),
        ),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(240),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Text(
            '${store.name.split(' ').first} · ${store.distanceKm.toStringAsFixed(1)}km',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _CoordinatesChip extends StatelessWidget {
  final GeoCoordinates coordinates;

  const _CoordinatesChip({required this.coordinates});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(180),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.gps_fixed, color: Colors.lightGreenAccent, size: 12),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Lat: ${coordinates.latitude.toStringAsFixed(4)}, '
              'Lng: ${coordinates.longitude.toStringAsFixed(4)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
