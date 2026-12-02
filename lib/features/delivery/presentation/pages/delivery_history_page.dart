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
import '../../domain/use_cases/accept_delivery_offer_use_case.dart';
import '../../domain/use_cases/adjust_customer_delivery_offer_use_case.dart';
import '../../domain/use_cases/get_delivery_history_use_case.dart';
import '../../domain/use_cases/get_delivery_offers_use_case.dart';
import '../../domain/use_cases/get_delivery_rating_use_case.dart';
import '../../domain/use_cases/register_delivery_rating_use_case.dart';
import '../../domain/use_cases/reject_delivery_offer_use_case.dart';
import '../../domain/use_cases/submit_delivery_offer_use_case.dart';
import '../../domain/use_cases/update_delivery_status_use_case.dart';
import '../utils/delivery_formatters.dart';
import '../widgets/delivery_status_chip.dart';
import 'delivery_request_detail_page.dart';

/// Pantalla de historial de entregas por usuario autenticado (`DRIVER-06`).
class DeliveryHistoryPage extends StatefulWidget {
  final IdentityContract identity;
  final GetDeliveryHistoryUseCase? getDeliveryHistoryUseCase;
  final GetDeliveryOffersUseCase? getOffersUseCase;
  final SubmitDeliveryOfferUseCase? submitOfferUseCase;
  final AcceptDeliveryOfferUseCase? acceptOfferUseCase;
  final RejectDeliveryOfferUseCase? rejectOfferUseCase;
  final GetDeliveryRatingUseCase? getDeliveryRatingUseCase;
  final RegisterDeliveryRatingUseCase? registerDeliveryRatingUseCase;
  final UpdateDeliveryStatusUseCase? updateDeliveryStatusUseCase;
  final AdjustCustomerDeliveryOfferUseCase? adjustCustomerOfferUseCase;

  const DeliveryHistoryPage({
    super.key,
    required this.identity,
    this.getDeliveryHistoryUseCase,
    this.getOffersUseCase,
    this.submitOfferUseCase,
    this.acceptOfferUseCase,
    this.rejectOfferUseCase,
    this.getDeliveryRatingUseCase,
    this.registerDeliveryRatingUseCase,
    this.updateDeliveryStatusUseCase,
    this.adjustCustomerOfferUseCase,
  });

  @override
  State<DeliveryHistoryPage> createState() => _DeliveryHistoryPageState();
}

class _DeliveryHistoryPageState extends State<DeliveryHistoryPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DeliveryRequest> _history = const [];

  GetDeliveryHistoryUseCase get _getHistory =>
      widget.getDeliveryHistoryUseCase ?? sl.get<GetDeliveryHistoryUseCase>();

  UserSession? get _session => sl.isRegistered<AuthController>()
      ? sl.get<AuthController>().session
      : null;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await _getHistory(identity: widget.identity);

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _history = result.dataOrNull ?? const <DeliveryRequest>[];
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ?? 'Error al cargar el historial';
        _isLoading = false;
      });
    }
  }

  Future<void> _openOperation(DeliveryRequest request) async {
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
          getDeliveryRatingUseCase: widget.getDeliveryRatingUseCase,
          registerDeliveryRatingUseCase: widget.registerDeliveryRatingUseCase,
          updateDeliveryStatusUseCase: widget.updateDeliveryStatusUseCase,
          adjustCustomerOfferUseCase: widget.adjustCustomerOfferUseCase,
        ),
      ),
    );

    if (mounted) {
      await _loadHistory();
    }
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
        eyebrow: 'DRIVER-06 · HISTORIAL ENTREGAS',
        title: 'Historial de Delivery',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Refrescar',
            onPressed: _isLoading ? null : _loadHistory,
          ),
        ],
      ),
      bottomNavigationBar: showDriverBottomBar
          ? RoleBottomBar(
              session: session,
              currentTab: RoleNavTab.ordersOrOffers,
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
                onPressed: _loadHistory,
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadHistory,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppSpacing.screenPadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tus recorridos', style: AppTypography.subtitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Operaciones asignadas, completadas y canceladas.',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.md),
                if (_history.isEmpty)
                  BdEmptyState(
                    icon: Icons.history_outlined,
                    title: 'Sin recorridos',
                    message: _emptyMessage,
                  )
                else
                  for (final request in _history) ...[
                    _buildHistoryCard(request),
                    const SizedBox(height: AppSpacing.md),
                  ],
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _emptyMessage => switch (widget.identity.rbacRole) {
    Role.driver => 'No hay operaciones de delivery para este repartidor.',
    Role.client => 'No tienes solicitudes de delivery registradas.',
    Role.store => 'No hay operaciones de delivery para este comercio.',
    Role.eventProvider => 'El historial de delivery está disponible para clientes, comercios y repartidores.',
  };

  Widget _buildHistoryCard(DeliveryRequest request) {
    final agreedFare = request.agreedFareInCents;

    return BdCard(
      key: Key('history-${request.id}'),
      onTap: () => _openOperation(request),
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
          Text(
            'Pedido: ${request.orderId} · ${formatDateTime(request.createdAt)}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text('Origen: ${request.originAddress}', style: AppTypography.body),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Destino: ${request.destinationAddress}',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text('Tarifa de referencia', style: AppTypography.body),
              ),
              Text(
                formatCents((request.referenceFare * 100).round()),
                style: AppTypography.price.copyWith(color: AppColors.primary),
              ),
            ],
          ),
          if (agreedFare != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Text('Tarifa acordada', style: AppTypography.body),
                ),
                Text(
                  formatCents(agreedFare),
                  style: AppTypography.price.copyWith(color: AppColors.accent),
                ),
              ],
            ),
          ],
          if (request.assignedDriverId != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Repartidor asignado: ${request.assignedDriverId}',
              style: AppTypography.helper,
            ),
          ],
        ],
      ),
    );
  }
}
