import 'package:flutter/material.dart';

import 'package:geolocator/geolocator.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/widgets/bd_avatar.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/state/current_identity.dart';
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../location/domain/repositories/location_repository.dart';
import '../../../location/domain/usecases/obtener_ubicacion_actual_use_case.dart';
import '../../application/use_cases/save_store_use_case.dart';
import '../../application/use_cases/update_store_location_use_case.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';

/// Configuración comercial, modalidades de entrega y horarios (`STORE-05`).
class StoreConfigPage extends StatefulWidget {
  final Store? initialStore;
  final StoreRepository? storeRepository;
  final SaveStoreUseCase? saveStoreUseCase;
  final LocationRepository? locationRepository;
  final UpdateStoreLocationUseCase? updateStoreLocationUseCase;

  const StoreConfigPage({
    super.key,
    this.initialStore,
    this.storeRepository,
    this.saveStoreUseCase,
    this.locationRepository,
    this.updateStoreLocationUseCase,
  });

  @override
  State<StoreConfigPage> createState() => _StoreConfigPageState();
}

class _StoreConfigPageState extends State<StoreConfigPage> {
  static const _weekdays = <String>[
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  static const _weekdayLabels = <String, String>{
    'monday': 'Lunes',
    'tuesday': 'Martes',
    'wednesday': 'Miércoles',
    'thursday': 'Jueves',
    'friday': 'Viernes',
    'saturday': 'Sábado',
    'sunday': 'Domingo',
  };

  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _imageController = TextEditingController();
  late final Map<String, TextEditingController> _openingHourControllers = {
    for (final day in _weekdays) day: TextEditingController(),
  };

  Store? _store;
  bool _loading = true;
  bool _saving = false;
  bool _updatingLocation = false;
  bool _isOpen = true;
  bool _hasOwnDelivery = false;
  bool _allowsExternalDelivery = true;
  bool _allowsPickup = true;
  double? _latitude;
  double? _longitude;
  String? _errorMessage;
  Failure? _locationFailure;
  String? _locationSuccessMessage;

  StoreRepository? get _storeRepo =>
      widget.storeRepository ??
      (sl.isRegistered<StoreRepository>() ? sl.get<StoreRepository>() : null);

  SaveStoreUseCase get _saveStore =>
      widget.saveStoreUseCase ?? sl.get<SaveStoreUseCase>();

  LocationRepository? get _locationRepo =>
      widget.locationRepository ??
      (sl.isRegistered<LocationRepository>()
          ? sl.get<LocationRepository>()
          : null);

  UpdateStoreLocationUseCase? get _updateStoreLocation {
    if (widget.updateStoreLocationUseCase != null) {
      return widget.updateStoreLocationUseCase;
    }
    if (sl.isRegistered<UpdateStoreLocationUseCase>()) {
      return sl.get<UpdateStoreLocationUseCase>();
    }
    final repo = _storeRepo;
    return repo != null ? UpdateStoreLocationUseCase(repo) : null;
  }

  @override
  void initState() {
    super.initState();
    _initStore();
  }

  @override
  void dispose() {
    for (final controller in [
      _nameController,
      _addressController,
      _phoneController,
      _descriptionController,
      _imageController,
      ..._openingHourControllers.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _initStore() async {
    Store? target = widget.initialStore;
    if (target == null && _storeRepo != null) {
      final result = await _storeRepo!.getStores();
      final stores = result.dataOrNull ?? const <Store>[];
      final currentUserId = _resolveOwnerId();
      if (stores.isNotEmpty) {
        target = stores.firstWhere(
          (s) => s.ownerId == currentUserId || s.id == currentUserId,
          orElse: () => stores.first,
        );
      }
    }

    if (!mounted) return;
    if (target != null) {
      _applyStore(target);
    }
    setState(() => _loading = false);
  }

  String _resolveOwnerId() {
    if (sl.isRegistered<AuthController>()) {
      final session = sl.get<AuthController>().session;
      if (session != null && session.userId.trim().isNotEmpty) {
        return session.userId;
      }
    }
    return currentIdentity()?.id ?? 'current-user';
  }

  void _applyStore(Store store) {
    _store = store;
    _nameController.text = store.name;
    _addressController.text = store.address;
    _phoneController.text = store.phone;
    _descriptionController.text = store.description;
    _imageController.text = store.imageUrl ?? '';
    _isOpen = store.isOpen;
    _hasOwnDelivery = store.hasOwnDelivery;
    _allowsExternalDelivery = store.allowsExternalDelivery;
    _allowsPickup = store.allowsPickup;
    _latitude = store.latitude;
    _longitude = store.longitude;
    for (final day in _weekdays) {
      _openingHourControllers[day]!.text = store.openingHours[day] ?? '';
    }
  }

  Future<void> _updateLocationFromGps() async {
    if (_updatingLocation) return;

    final locationRepo = _locationRepo;
    if (locationRepo == null) {
      setState(() {
        _locationSuccessMessage = null;
        _locationFailure = const LocationUnavailableFailure(
          'El servicio de ubicación GPS no está disponible en este momento.',
        );
      });
      return;
    }

    setState(() {
      _updatingLocation = true;
      _locationFailure = null;
      _locationSuccessMessage = null;
    });

    try {
      final fixResult = await locationRepo.getCurrentFix();
      if (!mounted) return;

      if (fixResult.isFailure) {
        setState(() => _locationFailure = fixResult.failureOrNull);
        return;
      }

      final coords = fixResult.dataOrNull!.coordinates;
      final existingStore = _store;

      if (existingStore == null) {
        setState(() {
          _latitude = coords.latitude;
          _longitude = coords.longitude;
          _locationSuccessMessage =
              'Coordenadas capturadas (${coords.latitude.toStringAsFixed(5)}, '
              '${coords.longitude.toStringAsFixed(5)}). Guarda la configuración '
              'para aplicarlas.';
        });
        return;
      }

      final updateLocation = _updateStoreLocation;
      if (updateLocation == null) {
        setState(() {
          _locationFailure = const ServerFailure(
            'No se pudo guardar la ubicación porque el repositorio no está disponible.',
          );
        });
        return;
      }

      final updateResult = await updateLocation(
        storeId: existingStore.id,
        authenticatedUserId: _resolveOwnerId(),
        latitude: coords.latitude,
        longitude: coords.longitude,
      );
      if (!mounted) return;

      updateResult.fold(
        onSuccess: (updatedStore) {
          setState(() {
            _store = updatedStore;
            _latitude = updatedStore.latitude;
            _longitude = updatedStore.longitude;
            _locationFailure = null;
            _locationSuccessMessage =
                'Ubicación GPS guardada correctamente '
                '(${coords.latitude.toStringAsFixed(5)}, '
                '${coords.longitude.toStringAsFixed(5)}).';
          });
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Ubicación del comercio actualizada'),
              ),
            );
        },
        onFailure: (failure) {
          setState(() => _locationFailure = failure);
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _locationFailure = LocationUnavailableFailure(
          'No se pudo obtener ni guardar la ubicación: $e',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _updatingLocation = false);
      }
    }
  }

  Future<void> _openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {
      // Plataforma sin soporte para abrir ajustes.
    }
  }

  Future<void> _openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {
      // Plataforma sin soporte para abrir ajustes.
    }
  }

  Widget _buildLocationCard() {
    final hasCoords = _latitude != null && _longitude != null;
    final failure = _locationFailure;
    final isPermanentPermission = failure is PermissionPermanentlyDeniedFailure;
    final isGpsDisabled =
        failure is LocationUnavailableFailure &&
        failure is! LocationTimeoutFailure;

    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.my_location_outlined,
                color: AppColors.primary,
                size: AppSizes.iconMd,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Ubicación GPS del comercio',
                  style: AppTypography.subtitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            hasCoords
                ? 'Lat: ${_latitude!.toStringAsFixed(6)} · '
                      'Lng: ${_longitude!.toStringAsFixed(6)}'
                : 'Sin coordenadas GPS registradas todavía.',
            key: const Key('store-config-gps-coords'),
            style: hasCoords
                ? AppTypography.bodySemibold
                : AppTypography.helper,
          ),
          if (_locationSuccessMessage != null) ...[
            const SizedBox(height: AppSpacing.sm),
            BdFeedbackBanner(
              key: const Key('store-config-gps-success'),
              message: _locationSuccessMessage!,
              tone: BdFeedbackTone.success,
            ),
          ],
          if (failure != null) ...[
            const SizedBox(height: AppSpacing.sm),
            BdFeedbackBanner(
              key: const Key('store-config-gps-error'),
              message: failure.message,
              tone: isPermanentPermission
                  ? BdFeedbackTone.warning
                  : BdFeedbackTone.error,
              action: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  BdSecondaryButton(
                    key: const Key('store-config-gps-retry-button'),
                    label: 'Reintentar',
                    icon: Icons.refresh,
                    fullWidth: false,
                    onPressed: _updatingLocation
                        ? null
                        : _updateLocationFromGps,
                  ),
                  if (isPermanentPermission)
                    BdSecondaryButton(
                      label: 'Abrir ajustes',
                      icon: Icons.settings_outlined,
                      fullWidth: false,
                      onPressed: _openAppSettings,
                    )
                  else if (isGpsDisabled)
                    BdSecondaryButton(
                      label: 'Activar GPS',
                      icon: Icons.gps_fixed,
                      fullWidth: false,
                      onPressed: _openLocationSettings,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          BdSecondaryButton(
            key: const Key('store-config-gps-button'),
            label: _updatingLocation
                ? 'Obteniendo ubicación...'
                : 'Usar mi ubicación actual',
            icon: _updatingLocation ? Icons.hourglass_top : Icons.gps_fixed,
            onPressed: _updatingLocation ? null : _updateLocationFromGps,
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    final store = Store(
      id: _store?.id ?? 'store-${DateTime.now().microsecondsSinceEpoch}',
      ownerId: _store?.ownerId.isNotEmpty == true
          ? _store!.ownerId
          : _resolveOwnerId(),
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      address: _addressController.text.trim(),
      phone: _phoneController.text.trim(),
      imageUrl: _imageController.text.trim().isEmpty
          ? null
          : _imageController.text.trim(),
      latitude: _latitude,
      longitude: _longitude,
      isOpen: _isOpen,
      hasOwnDelivery: _hasOwnDelivery,
      allowsExternalDelivery: _allowsExternalDelivery,
      allowsPickup: _allowsPickup,
      openingHours: {
        for (final day in _weekdays)
          if (_openingHourControllers[day]!.text.trim().isNotEmpty)
            day: _openingHourControllers[day]!.text.trim(),
      },
    );

    final result = await _saveStore(store);
    if (!mounted) return;
    setState(() => _saving = false);

    result.fold(
      onSuccess: (saved) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Configuración guardada')));
        Navigator.pop(context, saved);
      },
      onFailure: (failure) {
        setState(() => _errorMessage = failure.message);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayName = _nameController.text.trim().isEmpty
        ? 'Nuevo comercio'
        : _nameController.text.trim();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'STORE-05 · BEBIDAS DELIVERY',
        title: 'Configuración',
        extraActions: [ChatInboxButton()],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.md,
            AppSpacing.screenMargin,
            AppSpacing.md,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: BdPrimaryButton(
                key: const Key('store-config-save-button'),
                label: 'Guardar configuración',
                icon: Icons.check_outlined,
                isLoading: _saving,
                onPressed: _loading ? null : _save,
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_errorMessage != null) ...[
                          BdFeedbackBanner(
                            message: _errorMessage!,
                            tone: BdFeedbackTone.error,
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        BdCard(
                          child: Row(
                            children: [
                              BdAvatar(
                                name: displayName,
                                size: AppSizes.avatarLg,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      displayName,
                                      style: AppTypography.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    BdStatusBadge(
                                      label: _isOpen ? 'Abierto' : 'Cerrado',
                                      tone: _isOpen
                                          ? BdStatusTone.delivered
                                          : BdStatusTone.rejected,
                                      compact: true,
                                    ),
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                key: const Key('store-config-open-switch'),
                                value: _isOpen,
                                activeThumbColor: AppColors.primary,
                                onChanged: (value) =>
                                    setState(() => _isOpen = value),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Datos comerciales',
                                style: AppTypography.subtitle,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key('store-config-name-field'),
                                controller: _nameController,
                                label: 'Nombre comercial',
                                hintText: 'Ej. La Esquina Bebidas',
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key(
                                  'store-config-address-field',
                                ),
                                controller: _addressController,
                                label: 'Dirección',
                                hintText: 'Av. principal y calle secundaria',
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key('store-config-phone-field'),
                                controller: _phoneController,
                                label: 'Teléfono de contacto',
                                hintText: '+593 99 000 0000',
                                keyboardType: TextInputType.phone,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                fieldKey: const Key(
                                  'store-config-description-field',
                                ),
                                controller: _descriptionController,
                                label: 'Descripción',
                                hintText: 'Bebidas frías, combos y eventos',
                                maxLines: 2,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              BdTextField(
                                controller: _imageController,
                                label: 'URL de imagen del comercio (opcional)',
                                hintText: 'https://...',
                                onChanged: (_) => setState(() {}),
                              ),
                              if (_imageController.text.trim().isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.sm),
                                ClipRRect(
                                  borderRadius: AppRadius.fieldBorder,
                                  child: Image.network(
                                    _imageController.text.trim(),
                                    height: 96,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stack) =>
                                        Container(
                                          height: 72,
                                          color: AppColors.primarySoft,
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            Icons.storefront_outlined,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _buildLocationCard(),
                        const SizedBox(height: AppSpacing.md),
                        BdCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Modalidades de entrega (RN02)',
                                style: AppTypography.subtitle,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'Define qué opciones estarán disponibles para tus clientes en el checkout.',
                                style: AppTypography.helper,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.primary,
                                title: const Text('Delivery propio'),
                                subtitle: const Text(
                                  'Reparto realizado directamente por el comercio',
                                ),
                                value: _hasOwnDelivery,
                                onChanged: (value) => setState(
                                  () => _hasOwnDelivery = value ?? false,
                                ),
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.primary,
                                title: const Text('Repartidor de plataforma'),
                                subtitle: const Text(
                                  'Habilita ofertas para repartidores externos tras confirmar',
                                ),
                                value: _allowsExternalDelivery,
                                onChanged: (value) => setState(
                                  () =>
                                      _allowsExternalDelivery = value ?? false,
                                ),
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.primary,
                                title: const Text('Retiro en local'),
                                subtitle: const Text(
                                  'El cliente retira el pedido directamente en tienda',
                                ),
                                value: _allowsPickup,
                                onChanged: (value) => setState(
                                  () => _allowsPickup = value ?? false,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Horarios de atención',
                                style: AppTypography.subtitle,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'Ingresa rangos horarios por día (ej. 10:00-23:00).',
                                style: AppTypography.helper,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              for (final day in _weekdays) ...[
                                BdTextField(
                                  controller: _openingHourControllers[day]!,
                                  label: _weekdayLabels[day]!,
                                  hintText: '09:00-22:00',
                                ),
                                if (day != _weekdays.last)
                                  const SizedBox(height: AppSpacing.md),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
