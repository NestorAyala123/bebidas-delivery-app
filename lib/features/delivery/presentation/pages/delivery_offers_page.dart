import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../auth/presentation/state/auth_controller.dart';
import '../../../auth/presentation/widgets/role_bottom_bar.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/use_cases/accept_delivery_offer_use_case.dart';
import '../../domain/use_cases/adjust_customer_delivery_offer_use_case.dart';
import '../../domain/use_cases/get_delivery_history_use_case.dart';
import '../../domain/use_cases/get_delivery_offers_use_case.dart';
import '../../domain/use_cases/get_driver_availability_use_case.dart';
import '../../domain/use_cases/get_pending_delivery_requests_use_case.dart';
import '../../domain/use_cases/reject_delivery_offer_use_case.dart';
import '../../domain/use_cases/set_driver_availability_use_case.dart';
import '../../domain/use_cases/submit_delivery_offer_use_case.dart';
import '../../domain/use_cases/update_delivery_status_use_case.dart';
import '../utils/delivery_formatters.dart';
import '../widgets/delivery_status_chip.dart';
import 'delivery_history_page.dart';
import 'delivery_request_detail_page.dart';
import 'driver_availability_page.dart';

/// Pantalla principal del flujo de ofertas de delivery (`DRIVER-02`).
///
/// - Repartidor: consulta solicitudes pendientes ya aceptadas por el comercio.
/// - Cliente / comercio: consulta únicamente sus propias solicitudes en
///   negociación para comparar y responder a las ofertas.
class DeliveryOffersPage extends StatefulWidget {
  final IdentityContract identity;
  final GetPendingDeliveryRequestsUseCase? getPendingRequestsUseCase;
  final GetDeliveryOffersUseCase? getOffersUseCase;
  final SubmitDeliveryOfferUseCase? submitOfferUseCase;
  final AcceptDeliveryOfferUseCase? acceptOfferUseCase;
  final RejectDeliveryOfferUseCase? rejectOfferUseCase;
  final GetDeliveryHistoryUseCase? getDeliveryHistoryUseCase;
  final UpdateDeliveryStatusUseCase? updateDeliveryStatusUseCase;
  final AdjustCustomerDeliveryOfferUseCase? adjustCustomerOfferUseCase;

  const DeliveryOffersPage({
    super.key,
    required this.identity,
    this.getPendingRequestsUseCase,
    this.getOffersUseCase,
    this.submitOfferUseCase,
    this.acceptOfferUseCase,
    this.rejectOfferUseCase,
    this.getDeliveryHistoryUseCase,
    this.updateDeliveryStatusUseCase,
    this.adjustCustomerOfferUseCase,
  });

  @override
  State<DeliveryOffersPage> createState() => _DeliveryOffersPageState();
}

class _DeliveryOffersPageState extends State<DeliveryOffersPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DeliveryRequest> _requests = const [];

  GetPendingDeliveryRequestsUseCase get _getPendingRequests =>
      widget.getPendingRequestsUseCase ??
      sl.get<GetPendingDeliveryRequestsUseCase>();

  UserSession? get _session => sl.isRegistered<AuthController>()
      ? sl.get<AuthController>().session
      : null;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final historyUseCase =
        widget.getDeliveryHistoryUseCase ??
        (sl.isRegistered<GetDeliveryHistoryUseCase>()
            ? sl.get<GetDeliveryHistoryUseCase>()
            : null);

    if (widget.identity.rbacRole == Role.store && historyUseCase != null) {
      final result = await historyUseCase(identity: widget.identity);
      if (!mounted) return;
      if (result.isSuccess) {
        final pending = (result.dataOrNull ?? const <DeliveryRequest>[])
            .where((r) => r.status == DeliveryStatus.pendingOffer)
            .toList(growable: false);
        setState(() {
          _requests = List<DeliveryRequest>.unmodifiable(pending);
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage =
              result.failureOrNull?.message ?? 'Error al cargar solicitudes';
          _isLoading = false;
        });
      }
      return;
    }

    final result = await _getPendingRequests();

    if (!mounted) return;

    if (result.isSuccess) {
      final all = result.dataOrNull ?? const <DeliveryRequest>[];
      setState(() {
        _requests = _scopeRequests(all);
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ?? 'Error al cargar solicitudes';
        _isLoading = false;
      });
    }
  }

  List<DeliveryRequest> _scopeRequests(List<DeliveryRequest> requests) {
    return switch (widget.identity.rbacRole) {
      Role.driver => List<DeliveryRequest>.unmodifiable(requests),
      Role.client =>
        requests.where((r) => r.customerId == widget.identity.id).toList(),
      Role.store =>
        requests.where((r) => r.storeId == widget.identity.id).toList(),
      Role.eventProvider => const <DeliveryRequest>[],
    };
  }

  String get _title => switch (widget.identity.rbacRole) {
    Role.driver => 'Ofertas de Delivery',
    Role.client => 'Mis Solicitudes de Delivery',
    Role.store => 'Delivery del Comercio',
    Role.eventProvider => 'Delivery',
  };

  String get _emptyMessage => switch (widget.identity.rbacRole) {
    Role.driver => 'No hay solicitudes pendientes para ofertar.',
    Role.client => 'No tienes solicitudes de delivery en negociación.',
    Role.store =>
      'No hay solicitudes de delivery de tu comercio en negociación.',
    Role.eventProvider => 'El módulo de delivery está disponible para clientes, comercios y repartidores.',
  };

  Future<void> _openAvailability() async {
    if (!sl.isRegistered<GetDriverAvailabilityUseCase>() ||
        !sl.isRegistered<SetDriverAvailabilityUseCase>()) {
      _showSnackBar('La gestión de disponibilidad no está configurada.');
      return;
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DriverAvailabilityPage(
          driverId: widget.identity.id,
          getAvailabilityUseCase: sl.get<GetDriverAvailabilityUseCase>(),
          setAvailabilityUseCase: sl.get<SetDriverAvailabilityUseCase>(),
        ),
      ),
    );

    if (mounted) {
      await _loadRequests();
    }
  }

  Future<void> _openRequest(DeliveryRequest request) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeliveryRequestDetailPage(
          request: request,
          identity: widget.identity,
          getOffersUseCase: widget.getOffersUseCase,
          submitOfferUseCase: widget.submitOfferUseCase,
          acceptOfferUseCase: widget.acceptOfferUseCase,
          rejectOfferUseCase: widget.rejectOfferUseCase,
          updateDeliveryStatusUseCase: widget.updateDeliveryStatusUseCase,
          adjustCustomerOfferUseCase: widget.adjustCustomerOfferUseCase,
        ),
      ),
    );

    if (mounted) {
      await _loadRequests();
    }
  }

  Future<void> _openHistory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeliveryHistoryPage(
          identity: widget.identity,
          getDeliveryHistoryUseCase: widget.getDeliveryHistoryUseCase,
          getOffersUseCase: widget.getOffersUseCase,
          submitOfferUseCase: widget.submitOfferUseCase,
          acceptOfferUseCase: widget.acceptOfferUseCase,
          rejectOfferUseCase: widget.rejectOfferUseCase,
          updateDeliveryStatusUseCase: widget.updateDeliveryStatusUseCase,
          adjustCustomerOfferUseCase: widget.adjustCustomerOfferUseCase,
        ),
      ),
    );

    if (mounted) {
      await _loadRequests();
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final showDriverBottomBar =
        session != null &&
        session.user.isDriver &&
        widget.identity.rbacRole == Role.driver;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'DRIVER-02 · BEBIDAS DELIVERY',
        title: _title,
        extraActions: [
          IconButton(
            icon: const Icon(Icons.history, size: AppSizes.iconMd),
            tooltip: 'Historial',
            onPressed: _isLoading ? null : _openHistory,
          ),
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Refrescar',
            onPressed: _isLoading ? null : _loadRequests,
          ),
        ],
      ),
      bottomNavigationBar: showDriverBottomBar
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.exploreOrCatalog,
            )
          : null,
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: AppSpacing.screenPadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: BdFeedbackBanner(
              tone: BdFeedbackTone.error,
              message: _errorMessage!,
              action: BdPrimaryButton(
                label: 'Reintentar',
                icon: Icons.refresh,
                fullWidth: false,
                onPressed: _loadRequests,
              ),
            ),
          ),
        ),
      );
    }

    final isDriver = widget.identity.rbacRole == Role.driver;

    return RefreshIndicator(
      onRefresh: _loadRequests,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppSpacing.screenPadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isDriver) ...[
                  const BdFeedbackBanner(
                    tone: BdFeedbackTone.info,
                    message: 'Solo aparecen pedidos ya aceptados por el comercio. No se muestran solicitudes sin confirmar.',
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _buildDriverCard(),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text('Solicitudes de entrega', style: AppTypography.subtitle),
                const SizedBox(height: AppSpacing.md),
                if (_requests.isEmpty)
                  BdEmptyState(
                    icon: Icons.inbox_outlined,
                    title: 'Sin solicitudes',
                    message: _emptyMessage,
                  )
                else
                  for (final request in _requests) ...[
                    _buildRequestCard(request),
                    const SizedBox(height: AppSpacing.md),
                  ],
                if (isDriver)
                  Text(
                    'Aceptar o proponer una tarifa no te autoasigna. El comercio selecciona una única oferta.',
                    style: AppTypography.helper,
                  ),
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDriverCard() {
    return BdCard(
      backgroundColor: AppColors.accentSoft,
      borderColor: AppColors.accentBorder,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 290;
          final infoRow = Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppRadius.fieldBorder,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.two_wheeler,
                  size: AppSizes.iconMd,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.identity.displayName,
                      style: AppTypography.bodySemibold,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Gestiona tu disponibilidad antes de enviar ofertas.',
                      style: AppTypography.helper,
                    ),
                  ],
                ),
              ),
            ],
          );
          final action = TextButton(
            key: const Key('manage-driver-availability'),
            onPressed: _openAvailability,
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            child: const Text('Gestionar'),
          );

          if (isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                infoRow,
                const SizedBox(height: AppSpacing.xs),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: infoRow),
              const SizedBox(width: AppSpacing.sm),
              action,
            ],
          );
        },
      ),
    );
  }

  Widget _buildRequestCard(DeliveryRequest request) {
    final isDriver = widget.identity.rbacRole == Role.driver;

    return BdCard(
      key: Key('request-${request.id}'),
      onTap: () => _openRequest(request),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Solicitud #${request.id}', style: AppTypography.subtitle),
              DeliveryStatusChip(status: request.status),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Origen: ${request.originAddress}', style: AppTypography.body),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Destino: ${request.destinationAddress}',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Modalidad: ${deliveryModeLabel(request.deliveryMode.name)}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  request.distanceInKm != null
                      ? '${request.distanceInKm} km'
                      : 'Distancia no especificada',
                  style: AppTypography.helper,
                ),
              ),
              Text(
                formatMoney(request.referenceFare),
                style: AppTypography.price.copyWith(color: AppColors.accent),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  isDriver
                      ? 'Toca para ver las ofertas y proponer una tarifa.'
                      : 'Toca para comparar las ofertas recibidas.',
                  style: AppTypography.helper,
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: AppSizes.iconMd,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
