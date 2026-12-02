import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_rating_control.dart';
import '../../../ratings/domain/entities/rating.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../domain/use_cases/get_driver_ratings_use_case.dart';
import '../utils/delivery_formatters.dart';

/// Pantalla de historial de calificaciones recibidas por un repartidor.
///
/// - Muestra puntuación, comentario y fecha de cada calificación.
/// - Muestra promedio y cantidad de calificaciones cuando los datos existen.
/// - Estado vacío cuando el repartidor aún no tiene calificaciones.
class DeliveryDriverRatingsPage extends StatefulWidget {
  final IdentityContract identity;
  final GetDriverRatingsUseCase? getDriverRatingsUseCase;

  const DeliveryDriverRatingsPage({
    super.key,
    required this.identity,
    this.getDriverRatingsUseCase,
  });

  @override
  State<DeliveryDriverRatingsPage> createState() =>
      _DeliveryDriverRatingsPageState();
}

class _DeliveryDriverRatingsPageState extends State<DeliveryDriverRatingsPage> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Rating> _ratings = const [];

  GetDriverRatingsUseCase get _getDriverRatings =>
      widget.getDriverRatingsUseCase ?? sl.get<GetDriverRatingsUseCase>();

  @override
  void initState() {
    super.initState();
    _loadRatings();
  }

  Future<void> _loadRatings() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await _getDriverRatings(
      driverId: widget.identity.id,
      driverIdentity: widget.identity,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _ratings = result.dataOrNull ?? const <Rating>[];
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ??
            'Error al cargar las calificaciones';
        _isLoading = false;
      });
    }
  }

  double get _averageScore {
    if (_ratings.isEmpty) return 0;
    final total = _ratings.fold<int>(0, (sum, r) => sum + r.score);
    return total / _ratings.length;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'FEEDBACK-01 · CALIFICACIONES',
        title: 'Mis Calificaciones',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Refrescar',
            onPressed: _isLoading ? null : _loadRatings,
          ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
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
                onPressed: _loadRatings,
                icon: Icons.refresh,
                label: 'Reintentar',
                fullWidth: false,
              ),
            ),
          ),
        ),
      );
    }

    if (_ratings.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: const BdEmptyState(
            icon: Icons.star_outline,
            title: 'Sin calificaciones',
            message: 'Aún no tiene calificaciones recibidas.',
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadRatings,
      child: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BdCard(
                    backgroundColor: AppColors.accentSoft,
                    borderColor: AppColors.accentBorder,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Promedio de calificaciones',
                              style: AppTypography.bodySemibold,
                            ),
                            Text(
                              '${_averageScore.toStringAsFixed(1)} / 5',
                              style: AppTypography.title.copyWith(
                                fontSize: 20,
                                color: AppColors.accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        BdRatingControl(
                          score: _averageScore.round().clamp(0, 5),
                          starSize: 22,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Calificaciones recibidas (${_ratings.length})',
                    style: AppTypography.subtitle,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ..._ratings.map(_buildRatingCard),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRatingCard(Rating rating) {
    return BdCard(
      key: Key('driver-rating-${rating.deliveryRequestId}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Entrega #${rating.deliveryRequestId}',
                style: AppTypography.bodySemibold,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    color: AppColors.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${rating.score} / 5',
                    style: AppTypography.bodySemibold.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          BdRatingControl(score: rating.score, starSize: 18),
          const SizedBox(height: AppSpacing.sm),
          Text(
            rating.hasComment
                ? 'Comentario: ${rating.comment}'
                : 'Sin comentario.',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Fecha: ${formatDateTime(rating.createdAt)}',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }
}
