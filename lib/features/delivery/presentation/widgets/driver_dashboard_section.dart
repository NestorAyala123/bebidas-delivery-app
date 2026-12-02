import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../../auth/domain/entities/user_session.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/entities/driver_status.dart';
import '../../domain/use_cases/get_delivery_history_use_case.dart';
import '../../domain/use_cases/get_driver_availability_use_case.dart';
import '../../domain/use_cases/set_driver_availability_use_case.dart';
import '../pages/delivery_driver_ratings_page.dart';
import '../pages/delivery_request_detail_page.dart';
import '../routes/delivery_routes.dart';
import '../utils/delivery_formatters.dart';

/// Panel operativo del repartidor (`DRIVER-01`) integrado en el inicio.
///
/// Consulta disponibilidad, historial y entrega activa desde los casos de uso
/// reales sin reemplazar reglas de negocio por datos ficticios.
class DriverDashboardSection extends StatefulWidget {
  final UserSession session;
  final GetDriverAvailabilityUseCase? getAvailabilityUseCase;
  final SetDriverAvailabilityUseCase? setAvailabilityUseCase;
  final GetDeliveryHistoryUseCase? getHistoryUseCase;

  const DriverDashboardSection({
    super.key,
    required this.session,
    this.getAvailabilityUseCase,
    this.setAvailabilityUseCase,
    this.getHistoryUseCase,
  });

  @override
  State<DriverDashboardSection> createState() => _DriverDashboardSectionState();
}

class _DriverDashboardSectionState extends State<DriverDashboardSection> {
  bool _loading = true;
  bool _updatingStatus = false;
  DriverStatus _status = DriverStatus.offline;
  List<DeliveryRequest> _history = const [];

  GetDriverAvailabilityUseCase? get _getAvailability =>
      widget.getAvailabilityUseCase ??
      (sl.isRegistered<GetDriverAvailabilityUseCase>()
          ? sl.get<GetDriverAvailabilityUseCase>()
          : null);

  SetDriverAvailabilityUseCase? get _setAvailability =>
      widget.setAvailabilityUseCase ??
      (sl.isRegistered<SetDriverAvailabilityUseCase>()
          ? sl.get<SetDriverAvailabilityUseCase>()
          : null);

  GetDeliveryHistoryUseCase? get _getHistory =>
      widget.getHistoryUseCase ??
      (sl.isRegistered<GetDeliveryHistoryUseCase>()
          ? sl.get<GetDeliveryHistoryUseCase>()
          : null);

  IdentityContract get _identity =>
      IdentityContract.fromUser(widget.session.user);

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    var status = _status;
    var history = const <DeliveryRequest>[];

    final getAvailability = _getAvailability;
    if (getAvailability != null) {
      final res = await getAvailability(widget.session.userId);
      if (res.isSuccess && res.dataOrNull != null) {
        status = res.dataOrNull!;
      }
    }

    final getHistory = _getHistory;
    if (getHistory != null) {
      final res = await getHistory(identity: _identity);
      if (res.isSuccess) {
        history = res.dataOrNull ?? const <DeliveryRequest>[];
      }
    }

    if (!mounted) return;
    setState(() {
      _status = status;
      _history = history;
      _loading = false;
    });
  }

  Future<void> _changeStatus(DriverStatus nextStatus) async {
    final setAvailability = _setAvailability;
    if (setAvailability == null || _updatingStatus || nextStatus == _status) {
      return;
    }

    setState(() => _updatingStatus = true);
    final res = await setAvailability(
      driverId: widget.session.userId,
      status: nextStatus,
    );
    if (!mounted) return;
    setState(() => _updatingStatus = false);

    res.fold(
      onSuccess: (_) => setState(() => _status = nextStatus),
      onFailure: (failure) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }

  void _openOffers() {
    if (AppRouter.routes.containsKey(DeliveryRoutes.offers)) {
      Navigator.pushNamed(context, DeliveryRoutes.offers).then((_) {
        if (mounted) _loadDashboard();
      });
    }
  }

  void _openRatings() {
    if (AppRouter.routes.containsKey(DeliveryRoutes.driverRatings)) {
      Navigator.pushNamed(context, DeliveryRoutes.driverRatings);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DeliveryDriverRatingsPage(identity: _identity),
      ),
    );
  }

  void _openActiveDelivery(DeliveryRequest request) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            DeliveryRequestDetailPage(request: request, identity: _identity),
      ),
    ).then((_) {
      if (mounted) _loadDashboard();
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeDeliveries = _history
        .where(
          (r) =>
              r.assignedDriverId == widget.session.userId &&
              r.status != DeliveryStatus.delivered &&
              r.status != DeliveryStatus.cancelled,
        )
        .toList();
    final activeDelivery = activeDeliveries.isNotEmpty
        ? activeDeliveries.first
        : null;
    final completedDeliveries = _history
        .where(
          (r) =>
              r.assignedDriverId == widget.session.userId &&
              r.status == DeliveryStatus.delivered,
        )
        .toList();
    final totalRegisteredCents = completedDeliveries.fold<int>(
      0,
      (sum, r) =>
          sum + (r.agreedFareInCents ?? (r.referenceFare * 100).round()),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BdCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tu disponibilidad',
                      style: AppTypography.subtitle,
                    ),
                  ),
                  if (_loading)
                    Text('Actualizando...', style: AppTypography.helper),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  _DriverStatusPill(
                    key: const Key('driver-status-available'),
                    label: 'Disponible',
                    selected: _status == DriverStatus.available,
                    tone: BdStatusTone.delivered,
                    onTap: _updatingStatus
                        ? null
                        : () => _changeStatus(DriverStatus.available),
                  ),
                  _DriverStatusPill(
                    key: const Key('driver-status-busy'),
                    label: 'Ocupado',
                    selected: _status == DriverStatus.busy,
                    tone: BdStatusTone.pending,
                    onTap: _updatingStatus
                        ? null
                        : () => _changeStatus(DriverStatus.busy),
                  ),
                  _DriverStatusPill(
                    key: const Key('driver-status-offline'),
                    label: 'Desconectado',
                    selected: _status == DriverStatus.offline,
                    tone: BdStatusTone.neutral,
                    onTap: _updatingStatus
                        ? null
                        : () => _changeStatus(DriverStatus.offline),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                activeDelivery != null
                    ? 'Ocupado mientras tengas una entrega activa.'
                    : 'Activa Disponible para ofertar en solicitudes confirmadas.',
                style: AppTypography.helper,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final countTile = _DriverKpiCard(
              key: const Key('driver-kpi-completed'),
              value: completedDeliveries.length.toString().padLeft(2, '0'),
              label: 'Entregas completadas',
            );
            final faresTile = _DriverKpiCard(
              key: const Key('driver-kpi-fares'),
              value: '${formatCents(totalRegisteredCents)} USD',
              label: 'Tarifas registradas',
              accentValue: true,
            );
            if (constraints.maxWidth < 290) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  countTile,
                  const SizedBox(height: AppSpacing.sm),
                  faresTile,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: countTile),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: faresTile),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        if (activeDelivery != null) ...[
          Text('Entrega activa', style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.sm),
          BdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '#${activeDelivery.id} · ${formatCents(activeDelivery.agreedFareInCents ?? (activeDelivery.referenceFare * 100).round())} USD',
                      style: AppTypography.bodySemibold,
                    ),
                    BdStatusBadge(
                      label: deliveryStatusLabel(activeDelivery.status),
                      tone: BdStatusTone.inTransit,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${activeDelivery.originAddress} → ${activeDelivery.destinationAddress}',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.md),
                BdPrimaryButton(
                  key: const Key('driver-dashboard-active-delivery'),
                  label: 'Ver entrega asignada',
                  icon: Icons.delivery_dining_outlined,
                  onPressed: () => _openActiveDelivery(activeDelivery),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        BdSecondaryButton(
          key: const Key('driver-dashboard-review-offers'),
          label: 'Revisar ofertas de la zona',
          icon: Icons.local_offer_outlined,
          onPressed: _openOffers,
        ),
        const SizedBox(height: AppSpacing.sm),
        BdSecondaryButton(
          key: const Key('driver-dashboard-ratings'),
          label: 'Ver mis calificaciones',
          icon: Icons.star_outline,
          onPressed: _openRatings,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Las ofertas son de pedidos aceptados. Una nueva asignación depende de disponibilidad y selección.',
          style: AppTypography.helper,
        ),
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

class _DriverStatusPill extends StatelessWidget {
  final String label;
  final bool selected;
  final BdStatusTone tone;
  final VoidCallback? onTap;

  const _DriverStatusPill({
    super.key,
    required this.label,
    required this.selected,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      BdStatusTone.delivered => (AppColors.primarySoft, AppColors.primary),
      BdStatusTone.pending => (AppColors.accentSoft, AppColors.accent),
      _ => (AppColors.surfaceMuted, AppColors.textPrimary),
    };

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: onTap == null ? null : (_) => onTap!(),
      selectedColor: bg,
      backgroundColor: AppColors.surface,
      labelStyle: AppTypography.label.copyWith(
        color: selected ? fg : AppColors.textSecondary,
      ),
      side: BorderSide(color: selected ? fg : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.badgeBorder),
    );
  }
}

class _DriverKpiCard extends StatelessWidget {
  final String value;
  final String label;
  final bool accentValue;

  const _DriverKpiCard({
    super.key,
    required this.value,
    required this.label,
    this.accentValue = false,
  });

  @override
  Widget build(BuildContext context) {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTypography.title.copyWith(
              fontSize: 22,
              color: accentValue ? AppColors.accent : AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(label, style: AppTypography.helper),
        ],
      ),
    );
  }
}
