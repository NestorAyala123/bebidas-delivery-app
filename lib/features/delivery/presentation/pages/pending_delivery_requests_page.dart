import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_status_badge.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/use_cases/get_pending_delivery_requests_use_case.dart';
import '../utils/delivery_formatters.dart';

/// Pantalla para que el repartidor visualice las solicitudes de delivery pendientes (`DRIVER-02`).
/// Desacoplada de infrastructure/, solo consume casos de uso inyectados por constructor.
class PendingDeliveryRequestsPage extends StatefulWidget {
  final GetPendingDeliveryRequestsUseCase getPendingRequestsUseCase;

  const PendingDeliveryRequestsPage({
    super.key,
    required this.getPendingRequestsUseCase,
  });

  @override
  State<PendingDeliveryRequestsPage> createState() =>
      _PendingDeliveryRequestsPageState();
}

class _PendingDeliveryRequestsPageState
    extends State<PendingDeliveryRequestsPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<DeliveryRequest> _requests = const [];

  @override
  void initState() {
    super.initState();
    _loadPendingRequests();
  }

  Future<void> _loadPendingRequests() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await widget.getPendingRequestsUseCase();

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _requests = result.dataOrNull ?? const [];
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'DRIVER-02 · SOLICITUDES',
        title: 'Solicitudes Pendientes',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Refrescar',
            onPressed: _isLoading ? null : _loadPendingRequests,
          ),
        ],
      ),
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
                onPressed: _loadPendingRequests,
              ),
            ),
          ),
        ),
      );
    }

    if (_requests.isEmpty) {
      return const BdEmptyState(
        icon: Icons.inbox_outlined,
        title: 'Sin solicitudes',
        message: 'No hay solicitudes pendientes disponibles',
      );
    }

    return ListView.separated(
      padding: AppSpacing.screenPadding,
      itemCount: _requests.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (context, index) {
        final request = _requests[index];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: BdCard(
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
                        'Solicitud #${request.id}',
                        style: AppTypography.subtitle,
                      ),
                      const BdStatusBadge(
                        label: 'Pendiente',
                        tone: BdStatusTone.pending,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Origen: ${request.originAddress}',
                    style: AppTypography.body,
                  ),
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
                        child: Text(
                          request.distanceInKm != null
                              ? '${request.distanceInKm} km'
                              : 'Distancia no especificada',
                          style: AppTypography.helper,
                        ),
                      ),
                      Text(
                        formatMoney(request.referenceFare),
                        style: AppTypography.price.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
