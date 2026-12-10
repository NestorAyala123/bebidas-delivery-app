import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../chat/domain/entities/chat_conversation.dart';
import '../../../chat/presentation/chat_launcher.dart';
import '../../../payments/presentation/routes/payments_routes.dart';
import '../../../ratings/domain/entities/rating.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../../domain/entities/delivery_offer.dart';
import '../../domain/entities/delivery_request.dart';
import '../../domain/entities/delivery_status.dart';
import '../../domain/entities/offer_status.dart';
import '../../domain/use_cases/accept_delivery_offer_use_case.dart';
import '../../domain/use_cases/adjust_customer_delivery_offer_use_case.dart';
import '../../domain/use_cases/get_delivery_offers_use_case.dart';
import '../../domain/use_cases/get_delivery_rating_use_case.dart';
import '../../domain/use_cases/register_delivery_rating_use_case.dart';
import '../../domain/use_cases/reject_delivery_offer_use_case.dart';
import '../../domain/use_cases/submit_delivery_offer_use_case.dart';
import '../../domain/use_cases/update_delivery_status_use_case.dart';
import '../utils/delivery_formatters.dart';
import '../widgets/delivery_offer_card.dart';
import '../widgets/delivery_rating_stars.dart';
import '../widgets/delivery_status_chip.dart';

/// Detalle de oferta (`DRIVER-03`), propuesta de tarifa (`DRIVER-04`) y
/// seguimiento de entrega asignada (`DRIVER-05`).
class DeliveryRequestDetailPage extends StatefulWidget {
  final DeliveryRequest request;
  final IdentityContract identity;
  final GetDeliveryOffersUseCase? getOffersUseCase;
  final SubmitDeliveryOfferUseCase? submitOfferUseCase;
  final AcceptDeliveryOfferUseCase? acceptOfferUseCase;
  final RejectDeliveryOfferUseCase? rejectOfferUseCase;
  final GetDeliveryRatingUseCase? getDeliveryRatingUseCase;
  final RegisterDeliveryRatingUseCase? registerDeliveryRatingUseCase;
  final UpdateDeliveryStatusUseCase? updateDeliveryStatusUseCase;
  final AdjustCustomerDeliveryOfferUseCase? adjustCustomerOfferUseCase;

  const DeliveryRequestDetailPage({
    super.key,
    required this.request,
    required this.identity,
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
  State<DeliveryRequestDetailPage> createState() =>
      _DeliveryRequestDetailPageState();
}

class _DeliveryRequestDetailPageState extends State<DeliveryRequestDetailPage> {
  late DeliveryRequest _request;
  bool _isLoading = true;
  bool _isWorking = false;
  String? _errorMessage;
  List<DeliveryOffer> _offers = const [];
  Rating? _rating;
  bool _isRatingLoading = false;
  bool _isRatingSubmitting = false;

  GetDeliveryOffersUseCase get _getOffers =>
      widget.getOffersUseCase ?? sl.get<GetDeliveryOffersUseCase>();

  SubmitDeliveryOfferUseCase get _submitOffer =>
      widget.submitOfferUseCase ?? sl.get<SubmitDeliveryOfferUseCase>();

  AcceptDeliveryOfferUseCase get _acceptOffer =>
      widget.acceptOfferUseCase ?? sl.get<AcceptDeliveryOfferUseCase>();

  RejectDeliveryOfferUseCase get _rejectOffer =>
      widget.rejectOfferUseCase ?? sl.get<RejectDeliveryOfferUseCase>();

  GetDeliveryRatingUseCase? get _getDeliveryRating {
    if (widget.getDeliveryRatingUseCase != null) {
      return widget.getDeliveryRatingUseCase;
    }
    if (sl.isRegistered<GetDeliveryRatingUseCase>()) {
      return sl.get<GetDeliveryRatingUseCase>();
    }
    return null;
  }

  RegisterDeliveryRatingUseCase? get _registerDeliveryRating {
    if (widget.registerDeliveryRatingUseCase != null) {
      return widget.registerDeliveryRatingUseCase;
    }
    if (sl.isRegistered<RegisterDeliveryRatingUseCase>()) {
      return sl.get<RegisterDeliveryRatingUseCase>();
    }
    return null;
  }

  UpdateDeliveryStatusUseCase get _updateDeliveryStatus =>
      widget.updateDeliveryStatusUseCase ??
      sl.get<UpdateDeliveryStatusUseCase>();

  AdjustCustomerDeliveryOfferUseCase get _adjustCustomerOffer =>
      widget.adjustCustomerOfferUseCase ??
      sl.get<AdjustCustomerDeliveryOfferUseCase>();

  bool get _isDriver => widget.identity.rbacRole == Role.driver;

  bool get _isOwnerRequester {
    final role = widget.identity.rbacRole;
    final id = widget.identity.id;
    return (role == Role.client && id == _request.customerId) ||
        (role == Role.store && id == _request.storeId);
  }

  bool get _isPendingRequest =>
      _request.status == DeliveryStatus.pendingOffer &&
      _request.assignedDriverId == null;

  List<DeliveryOffer> get _myOffers =>
      _offers.where((o) => o.driverId == widget.identity.id).toList();

  bool get _canSubmitOffer {
    if (!_isDriver || !_isPendingRequest) return false;
    final mine = _myOffers;
    if (mine.any((o) => o.status == OfferStatus.pending)) return false;
    if (mine.length >= 2) return false;
    if (mine.length == 1 && mine.single.status != OfferStatus.rejected) {
      return false;
    }
    return true;
  }

  String get _offerButtonLabel =>
      _myOffers.isEmpty ? 'Enviar oferta' : 'Enviar segunda oferta';

  String? get _driverHint {
    if (!_isDriver || !_isPendingRequest || _canSubmitOffer) return null;
    final mine = _myOffers;
    if (mine.any((o) => o.status == OfferStatus.pending)) {
      return 'Tu oferta está pendiente de respuesta.';
    }
    if (mine.length >= 2) {
      return 'Has alcanzado el límite de 2 ofertas para esta solicitud.';
    }
    if (mine.length == 1) {
      return switch (mine.single.status) {
        OfferStatus.accepted => 'Tu oferta fue aceptada.',
        OfferStatus.discarded => 'Tu oferta anterior fue descartada.',
        OfferStatus.pending => 'Tu oferta está pendiente de respuesta.',
        OfferStatus.rejected => null,
        OfferStatus.expired => 'Tu oferta anterior expiró.',
      };
    }
    return null;
  }

  DeliveryOffer? get _winningOffer {
    for (final offer in _offers) {
      if (offer.status == OfferStatus.accepted) return offer;
    }
    return null;
  }

  String? get _bestOfferId {
    for (final offer in _offers) {
      if (offer.isPending) return offer.id;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _request = widget.request;
    _loadOffers();
    if (_request.status == DeliveryStatus.delivered) {
      _loadRating();
    }
  }

  Future<void> _loadOffers() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await _getOffers(_request.id);

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _offers = _sortOffers(result.dataOrNull ?? const []);
        _isLoading = false;
      });
    } else {
      setState(() {
        _errorMessage =
            result.failureOrNull?.message ?? 'Error al cargar las ofertas';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadRating() async {
    final useCase = _getDeliveryRating;
    if (useCase == null) return;

    setState(() => _isRatingLoading = true);

    try {
      final result = await useCase(
        deliveryRequestId: _request.id,
        requesterIdentity: widget.identity,
      );

      if (!mounted) return;
      setState(() {
        if (result.isSuccess) _rating = result.dataOrNull;
        _isRatingLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isRatingLoading = false);
    }
  }

  Future<void> _submitRating(int score, String comment) async {
    final useCase = _registerDeliveryRating;
    if (useCase == null) {
      _showSnackBar('El servicio de calificaciones no está disponible.');
      return;
    }

    setState(() => _isRatingSubmitting = true);

    try {
      final result = await useCase(
        deliveryRequestId: _request.id,
        score: score,
        comment: comment,
        customerIdentity: widget.identity,
      );

      if (!mounted) return;
      setState(() => _isRatingSubmitting = false);

      if (result.isSuccess) {
        setState(() => _rating = result.dataOrNull);
        _showSnackBar('Calificación registrada correctamente.');
        await _loadRating();
      } else {
        _showSnackBar(
          result.failureOrNull?.message ??
              'No se pudo registrar la calificación.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isRatingSubmitting = false);
        _showSnackBar('Error al registrar la calificación.');
      }
    }
  }

  Future<void> _showRateDialog() async {
    final input = await showDialog<_RatingInput>(
      context: context,
      builder: (_) => const _RateDeliveryDialog(),
    );

    if (input == null) return;
    await _submitRating(input.score, input.comment);
  }

  List<DeliveryOffer> _sortOffers(List<DeliveryOffer> offers) {
    final sorted = [...offers];
    sorted.sort((a, b) {
      if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
      final byFare = a.offeredFareInCents.compareTo(b.offeredFareInCents);
      if (byFare != 0) return byFare;
      return a.createdAt.compareTo(b.createdAt);
    });
    return sorted;
  }

  bool _canRespondTo(DeliveryOffer offer) =>
      _isOwnerRequester &&
      _isPendingRequest &&
      offer.status == OfferStatus.pending &&
      !offer.isExpired();

  Future<void> _submitOfferWithValues(String amount, String? comment) async {
    setState(() => _isWorking = true);

    final result = await _submitOffer(
      deliveryRequestId: _request.id,
      driverId: widget.identity.id,
      driverIdentity: widget.identity,
      offeredFareText: amount,
      comment: comment?.trim().isEmpty ?? true ? null : comment!.trim(),
    );

    if (!mounted) return;
    setState(() => _isWorking = false);

    if (result.isSuccess) {
      _showSnackBar('Oferta enviada correctamente.');
      await _loadOffers();
    } else {
      _showSnackBar(
        result.failureOrNull?.message ?? 'No se pudo enviar la oferta.',
      );
    }
  }

  Future<void> _submitOfferAction() async {
    final input = await showDialog<_OfferInput>(
      context: context,
      builder: (_) => _SubmitOfferDialog(referenceFare: _request.referenceFare),
    );

    if (input == null || !mounted) return;
    await _submitOfferWithValues(input.amount, input.comment);
  }

  Future<void> _respondToOffer(
    DeliveryOffer offer, {
    required bool accept,
  }) async {
    if (accept) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Aceptar oferta'),
          content: Text(
            '¿Aceptar la propuesta de ${offer.driverName} por '
            '${formatCents(offer.offeredFareInCents)}? '
            'Las demás ofertas pendientes se cerrarán.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Volver'),
            ),
            FilledButton(
              key: const Key('confirm-accept-offer'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Aceptar oferta'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;
    }

    setState(() => _isWorking = true);

    if (accept) {
      final result = await _acceptOffer(
        offerId: offer.id,
        requesterIdentity: widget.identity,
      );

      if (!mounted) return;
      setState(() => _isWorking = false);

      if (result.isSuccess) {
        final updated = result.dataOrNull;
        if (updated != null) {
          setState(() => _request = updated);
        }
        _showSnackBar('Oferta aceptada. Repartidor asignado.');
      } else {
        _showSnackBar(
          result.failureOrNull?.message ?? 'No se pudo aceptar la oferta.',
        );
      }
    } else {
      final result = await _rejectOffer(
        offerId: offer.id,
        requesterIdentity: widget.identity,
      );

      if (!mounted) return;
      setState(() => _isWorking = false);

      if (result.isSuccess) {
        _showSnackBar('Oferta rechazada.');
      } else {
        _showSnackBar(
          result.failureOrNull?.message ?? 'No se pudo rechazar la oferta.',
        );
      }
    }

    if (mounted) {
      await _loadOffers();
    }
  }

  Future<void> _advanceDeliveryStatus(DeliveryStatus next) async {
    setState(() => _isWorking = true);
    final result = await _updateDeliveryStatus(
      deliveryRequestId: _request.id,
      nextStatus: next,
      requesterIdentity: widget.identity,
    );
    if (!mounted) return;
    setState(() => _isWorking = false);

    if (result.isSuccess) {
      final updated = result.dataOrNull;
      if (updated != null) {
        setState(() => _request = updated);
      }
      _showSnackBar('Estado actualizado a "${next.label}".');
      await _loadOffers();
    } else {
      _showSnackBar(
        result.failureOrNull?.message ?? 'No se pudo actualizar el estado.',
      );
    }
  }

  Future<void> _showAdjustOfferDialog() async {
    final initialVal = (_request.initialCustomerOffer ?? _request.referenceFare)
        .toStringAsFixed(2);
    final rawValue = await showDialog<String>(
      context: context,
      builder: (_) => _AdjustOfferDialog(initialValue: initialVal),
    );

    if (rawValue == null || !mounted) return;

    final parsed = double.tryParse(rawValue.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) {
      _showSnackBar('Ingresa un valor numérico válido mayor a 0.');
      return;
    }

    setState(() => _isWorking = true);
    final result = await _adjustCustomerOffer(
      deliveryRequestId: _request.id,
      newOfferAmount: parsed,
      requesterIdentity: widget.identity,
    );

    if (!mounted) return;
    setState(() => _isWorking = false);

    if (result.isSuccess) {
      final updated = result.dataOrNull;
      if (updated != null) {
        setState(() => _request = updated);
      }
      _showSnackBar('Oferta ajustada a \$${parsed.toStringAsFixed(2)}.');
      await _loadOffers();
    } else {
      _showSnackBar(
        result.failureOrNull?.message ?? 'No se pudo ajustar la oferta.',
      );
    }
  }

  Future<void> _cancelRequestAction() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Cancelar solicitud'),
        content: const Text(
          '¿Estás seguro de cancelar esta solicitud de delivery? '
          'Las ofertas recibidas quedarán descartadas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            key: const Key('btn-confirm-cancel'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Confirmar cancelación'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isWorking = true);
    final result = await _updateDeliveryStatus(
      deliveryRequestId: _request.id,
      nextStatus: DeliveryStatus.cancelled,
      requesterIdentity: widget.identity,
    );

    if (!mounted) return;
    setState(() => _isWorking = false);

    if (result.isSuccess) {
      final updated = result.dataOrNull;
      if (updated != null) {
        setState(() => _request = updated);
      }
      _showSnackBar('Solicitud cancelada.');
      await _loadOffers();
    } else {
      _showSnackBar(
        result.failureOrNull?.message ?? 'No se pudo cancelar la solicitud.',
      );
    }
  }

  void _openDeliveryChat() {
    final counterpartId = _isDriver
        ? _request.customerId
        : _request.assignedDriverId;
    if (counterpartId == null || counterpartId.isEmpty) return;
    ChatLauncher.open(
      context,
      counterpartId: counterpartId,
      counterpartName: _isDriver
          ? 'Cliente ${_request.customerId}'
          : 'Repartidor',
      role: ChatPeerRole.driver,
      contextId: _request.orderId,
      contextLabel:
          '${_request.originAddress} → ${_request.destinationAddress}',
      userId: widget.identity.id,
      userName: widget.identity.displayName,
    );
  }

  void _openDriverPayment() {
    PaymentsRoutes.openDriverPayment(
      context,
      orderId: _request.orderId,
      identity: widget.identity,
      deliveryRequestId: _request.id,
      assignedDriverId: _request.assignedDriverId,
    );
  }

  void _openStorePayment() {
    PaymentsRoutes.openStorePayment(
      context,
      orderId: _request.orderId,
      identity: widget.identity,
      orderStoreId: _request.storeId,
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final eyebrow = _request.assignedDriverId != null
        ? 'DRIVER-05 · ENTREGA ASIGNADA'
        : 'DRIVER-03 · DETALLE DE OFERTA';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: eyebrow,
        title: 'Negociación de Delivery',
        extraActions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            tooltip: 'Refrescar',
            onPressed: _isLoading || _isWorking ? null : _loadOffers,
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
                onPressed: _loadOffers,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        if (_isWorking) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadOffers,
            child: ListView(
              padding: AppSpacing.screenPadding,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildRequestCard(),
                        const SizedBox(height: AppSpacing.md),
                        _buildOperationalLifecycleCard(),
                        if (_request.assignedDriverId != null ||
                            _request.status.isTerminal)
                          const SizedBox(height: AppSpacing.md),
                        _buildNegotiationSummary(),
                        const SizedBox(height: AppSpacing.md),
                        _buildRatingSection(),
                        if (_request.status == DeliveryStatus.delivered)
                          const SizedBox(height: AppSpacing.md),
                        _buildOffersHeader(),
                        ..._buildOffers(),
                        const SizedBox(height: AppSpacing.sm),
                        _buildDriverActions(),
                        _buildRequesterHint(),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRequestCard() {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Solicitud #${_request.id}', style: AppTypography.title),
              DeliveryStatusChip(status: _request.status),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Pedido asociado: ${_request.orderId}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadius.fieldBorder,
              border: Border.all(color: AppColors.primaryBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.route_outlined,
                      size: AppSizes.iconSm,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Mapa ilustrativo · sin GPS real',
                        style: AppTypography.label.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Origen: ${_request.originAddress}',
                  style: AppTypography.body,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Destino: ${_request.destinationAddress}',
                  style: AppTypography.body,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Modalidad: ${deliveryModeLabel(_request.deliveryMode.name)}',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _request.distanceInKm != null
                ? 'Distancia: ${_request.distanceInKm} km'
                : 'Distancia no especificada',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tarifa de referencia',
                  style: AppTypography.bodySemibold,
                ),
              ),
              Text(
                formatMoney(_request.referenceFare),
                style: AppTypography.price.copyWith(color: AppColors.accent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNegotiationSummary() {
    final (tone, title, lines) = switch (_request.status) {
      DeliveryStatus.pendingOffer => (
        BdFeedbackTone.info,
        'Negociación en curso',
        [
          '${_offers.where((o) => o.isPending).length} oferta(s) pendiente(s) de respuesta.',
          'Compara las tarifas y acepta una para asignar al repartidor.',
        ],
      ),
      DeliveryStatus.cancelled => (
        BdFeedbackTone.error,
        'Solicitud cancelada',
        ['No se admiten nuevas ofertas ni asignaciones.'],
      ),
      DeliveryStatus.delivered => (
        BdFeedbackTone.success,
        'Entrega completada',
        _assignmentLines(),
      ),
      _ => (BdFeedbackTone.success, 'Repartidor asignado', _assignmentLines()),
    };

    final textColor = tone == BdFeedbackTone.error
        ? AppColors.error
        : AppColors.textPrimary;

    return BdFeedbackBanner(
      tone: tone,
      title: title,
      message: lines.first,
      action: lines.length <= 1
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in lines.skip(1)) ...[
                  Text(
                    line,
                    style: AppTypography.helper.copyWith(color: textColor),
                  ),
                ],
              ],
            ),
    );
  }

  List<String> _assignmentLines() {
    final winner = _winningOffer;
    final driverName = winner?.driverName ?? _request.assignedDriverId ?? '—';
    final agreedFare = _request.agreedFareInCents != null
        ? formatCents(_request.agreedFareInCents!)
        : winner != null
        ? formatCents(winner.offeredFareInCents)
        : '—';

    return [
      'Repartidor: $driverName',
      'ID: ${_request.assignedDriverId ?? '—'}',
      'Tarifa acordada: $agreedFare',
      'Estado de entrega: ${deliveryStatusLabel(_request.status)}',
    ];
  }

  Widget _buildRatingSection() {
    if (_request.status != DeliveryStatus.delivered) {
      return const SizedBox.shrink();
    }

    if (_isRatingLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_rating != null) {
      return _buildRegisteredRatingCard();
    }

    final canRateAsClient =
        widget.identity.rbacRole == Role.client && _isOwnerRequester;
    if (!canRateAsClient) return const SizedBox.shrink();

    return _buildRatingForm();
  }

  Widget _buildRegisteredRatingCard() {
    final rating = _rating!;
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.star, color: AppColors.accent, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Text('Calificación registrada', style: AppTypography.subtitle),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: List.generate(
              5,
              (index) => Icon(
                Icons.star,
                size: 22,
                color: index < rating.score
                    ? AppColors.accent
                    : AppColors.border,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Puntuación: ${rating.score} / 5', style: AppTypography.body),
          if (rating.hasComment) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Comentario: ${rating.comment}', style: AppTypography.body),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Fecha: ${formatDateTime(rating.createdAt)}',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }

  Widget _buildRatingForm() {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Calificar al repartidor', style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'La entrega se completó exitosamente. Califica la experiencia.',
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.md),
          BdPrimaryButton(
            key: const Key('open-rating-dialog'),
            label: 'Calificar entrega',
            icon: Icons.star_outline,
            fullWidth: false,
            onPressed: _isRatingSubmitting ? null : _showRateDialog,
          ),
        ],
      ),
    );
  }

  Widget _buildOffersHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ofertas recibidas (${_offers.length})',
            style: AppTypography.subtitle,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Comparación por tarifa: primero las propuestas pendientes, de menor a mayor precio.',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildOffers() {
    if (_offers.isEmpty) {
      if (!_isDriver && _isOwnerRequester && _isPendingRequest) {
        return [
          BdCard(
            key: const Key('card-contingency-no-drivers'),
            backgroundColor: AppColors.accentSoft,
            borderColor: AppColors.accentBorder,
            child: Column(
              children: [
                const Icon(Icons.search_off, size: 40, color: AppColors.accent),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Aún no se reciben ofertas de repartidores disponibles.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySemibold,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Puedes actualizar la búsqueda, ajustar tu oferta para motivar a repartidores en la zona o cancelar la solicitud.',
                  textAlign: TextAlign.center,
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    BdSecondaryButton(
                      key: const Key('btn-retry-search'),
                      onPressed: _isWorking ? null : _loadOffers,
                      icon: Icons.refresh,
                      label: 'Actualizar búsqueda',
                      fullWidth: false,
                    ),
                    BdPrimaryButton(
                      key: const Key('btn-adjust-offer'),
                      onPressed: _isWorking ? null : _showAdjustOfferDialog,
                      icon: Icons.tune,
                      label: 'Ajustar oferta',
                      fullWidth: false,
                    ),
                    TextButton.icon(
                      key: const Key('btn-cancel-request'),
                      onPressed: _isWorking ? null : _cancelRequestAction,
                      icon: const Icon(
                        Icons.cancel_outlined,
                        color: AppColors.error,
                      ),
                      label: const Text(
                        'Cancelar solicitud',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ];
      }

      return [
        BdCard(
          child: Column(
            children: [
              const Icon(
                Icons.local_offer_outlined,
                size: 36,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _isDriver
                    ? 'Aún no hay ofertas. Envía la primera propuesta.'
                    : 'Aún no hay ofertas para esta solicitud.',
                textAlign: TextAlign.center,
                style: AppTypography.body,
              ),
            ],
          ),
        ),
      ];
    }

    return _offers
        .map(
          (offer) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: DeliveryOfferCard(
              offer: offer,
              isBestOffer: offer.id == _bestOfferId,
              canRespond: _canRespondTo(offer),
              isWorking: _isWorking,
              onAccept: () => _respondToOffer(offer, accept: true),
              onReject: () => _respondToOffer(offer, accept: false),
            ),
          ),
        )
        .toList();
  }

  Widget _buildOperationalLifecycleCard() {
    if (_request.assignedDriverId == null && !_request.status.isTerminal) {
      return const SizedBox.shrink();
    }

    final isAssignedDriver =
        _isDriver && widget.identity.id == _request.assignedDriverId;

    final nextStatus = switch (_request.status) {
      DeliveryStatus.driverAssigned => DeliveryStatus.arrivedAtStore,
      DeliveryStatus.arrivedAtStore => DeliveryStatus.pickedUp,
      DeliveryStatus.pickedUp => DeliveryStatus.onTheWay,
      DeliveryStatus.onTheWay => DeliveryStatus.delivered,
      _ => null,
    };

    final (actionLabel, actionIcon) = switch (nextStatus) {
      DeliveryStatus.arrivedAtStore => (
        'Confirmar llegada al comercio',
        Icons.storefront,
      ),
      DeliveryStatus.pickedUp => (
        'Confirmar retiro del pedido',
        Icons.inventory_2,
      ),
      DeliveryStatus.onTheWay => (
        'Iniciar ruta de entrega',
        Icons.directions_bike,
      ),
      DeliveryStatus.delivered => (
        'Confirmar entrega al cliente',
        Icons.check_circle,
      ),
      _ => ('', Icons.check),
    };

    return BdCard(
      key: const Key('card-operational-lifecycle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timeline, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Seguimiento operativo',
                      style: AppTypography.subtitle,
                    ),
                  ),
                ],
              ),
              DeliveryStatusChip(status: _request.status),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _buildLifecycleStepProgress(),
          if (isAssignedDriver && nextStatus != null) ...[
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: AppSpacing.md),
            BdPrimaryButton(
              key: const Key('btn-advance-status'),
              onPressed: _isWorking
                  ? null
                  : () => _advanceDeliveryStatus(nextStatus),
              icon: actionIcon,
              label: actionLabel,
            ),
            const SizedBox(height: AppSpacing.sm),
            BdSecondaryButton(
              key: const Key('btn-active-delivery-chat'),
              label: 'Chat de la entrega activa',
              icon: Icons.chat_bubble_outline,
              onPressed: _openDeliveryChat,
            ),
            const SizedBox(height: AppSpacing.sm),
            const BdFeedbackBanner(
              tone: BdFeedbackTone.info,
              message: 'Acciones progresivas: no se pueden saltar etapas. Chat disponible solo mientras la asignación esté activa.',
            ),
          ],
          if (isAssignedDriver &&
              _request.status != DeliveryStatus.pendingOffer &&
              _request.status != DeliveryStatus.cancelled) ...[
            const SizedBox(height: AppSpacing.sm),
            BdSecondaryButton(
              key: const Key('btn-driver-payment'),
              label: 'Pago del pedido',
              icon: Icons.payments_outlined,
              onPressed: _openDriverPayment,
            ),
          ],
          if (widget.identity.rbacRole == Role.store &&
              _isOwnerRequester &&
              _request.assignedDriverId != null &&
              _request.status != DeliveryStatus.cancelled) ...[
            const SizedBox(height: AppSpacing.sm),
            BdSecondaryButton(
              key: const Key('btn-store-delivery-payment'),
              label: 'Verificar pago del pedido',
              icon: Icons.payments_outlined,
              onPressed: _openStorePayment,
            ),
          ],
          if (_request.status == DeliveryStatus.delivered) ...[
            const SizedBox(height: AppSpacing.md),
            const BdFeedbackBanner(
              tone: BdFeedbackTone.success,
              message: '¡Entrega completada exitosamente!',
            ),
          ],
          if (_request.status == DeliveryStatus.cancelled) ...[
            const SizedBox(height: AppSpacing.md),
            const BdFeedbackBanner(
              tone: BdFeedbackTone.error,
              message: 'Esta entrega fue cancelada.',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStepAvatar({
    required bool isCompleted,
    required bool isCurrent,
  }) {
    return CircleAvatar(
      radius: isCurrent ? 12 : 10,
      backgroundColor: isCompleted
          ? (isCurrent ? AppColors.primary : AppColors.primarySoft)
          : AppColors.border,
      child: Icon(
        isCompleted ? Icons.check : Icons.circle,
        size: isCurrent ? 14 : 10,
        color: (isCompleted && !isCurrent) ? AppColors.primary : Colors.white,
      ),
    );
  }

  Widget _buildLifecycleStepProgress() {
    final steps = [
      (DeliveryStatus.driverAssigned, 'Asignado'),
      (DeliveryStatus.arrivedAtStore, 'En local'),
      (DeliveryStatus.pickedUp, 'Retirado'),
      (DeliveryStatus.onTheWay, 'En camino'),
      (DeliveryStatus.delivered, 'Entregado'),
    ];

    final currentIndex = steps.indexWhere((s) => s.$1 == _request.status);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(steps.length, (stepIndex) {
              final isCompleted =
                  currentIndex >= 0 && stepIndex <= currentIndex;
              final isCurrent = currentIndex == stepIndex;
              final isLast = stepIndex == steps.length - 1;

              return Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.sm),
                child: Row(
                  children: [
                    _buildStepAvatar(
                      isCompleted: isCompleted,
                      isCurrent: isCurrent,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        steps[stepIndex].$2,
                        style: AppTypography.helper.copyWith(
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: isCurrent
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          );
        }

        return Row(
          children: List.generate(steps.length * 2 - 1, (index) {
            if (index.isOdd) {
              final stepIndex = index ~/ 2;
              final isCompleted = currentIndex >= 0 && stepIndex < currentIndex;
              return Expanded(
                child: Container(
                  height: 3,
                  color: isCompleted ? AppColors.primary : AppColors.border,
                ),
              );
            }
            final stepIndex = index ~/ 2;
            final isCompleted = currentIndex >= 0 && stepIndex <= currentIndex;
            final isCurrent = currentIndex == stepIndex;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildStepAvatar(
                  isCompleted: isCompleted,
                  isCurrent: isCurrent,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  steps[stepIndex].$2,
                  style: AppTypography.helper.copyWith(
                    fontSize: 10,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
                    color: isCurrent
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            );
          }),
        );
      },
    );
  }

  Widget _buildDriverActions() {
    if (!_isDriver || !_isPendingRequest) return const SizedBox.shrink();

    if (_canSubmitOffer) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BdFeedbackBanner(
            tone: BdFeedbackTone.info,
            message: 'Aceptar envía tu disponibilidad. La asignación depende de selección única y confirmación atómica del comercio.',
          ),
          const SizedBox(height: AppSpacing.sm),
          BdPrimaryButton(
            key: const Key('submit-offer'),
            onPressed: _isWorking ? null : _submitOfferAction,
            icon: Icons.send,
            label: _offerButtonLabel,
          ),
          const SizedBox(height: AppSpacing.sm),
          BdSecondaryButton(
            key: const Key('accept-reference-fare'),
            onPressed: _isWorking
                ? null
                : () => _submitOfferWithValues(
                    _request.referenceFare.toStringAsFixed(2),
                    'Acepto tarifa de referencia',
                  ),
            icon: Icons.check_outlined,
            label: 'Aceptar tarifa de referencia',
          ),
        ],
      );
    }

    final hint = _driverHint;
    if (hint == null) return const SizedBox.shrink();

    return BdFeedbackBanner(tone: BdFeedbackTone.warning, message: hint);
  }

  Widget _buildRequesterHint() {
    if (_isDriver) return const SizedBox.shrink();
    if (widget.identity.rbacRole != Role.client &&
        widget.identity.rbacRole != Role.store) {
      return const SizedBox.shrink();
    }

    if (!_isOwnerRequester) {
      return const BdFeedbackBanner(
        tone: BdFeedbackTone.info,
        message: 'Solo el cliente o comercio propietario puede aceptar o rechazar estas ofertas.',
      );
    }

    if (_isPendingRequest && _offers.any((o) => o.isPending)) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Text(
          'Aceptar una oferta asigna al repartidor y descarta automáticamente las demás propuestas pendientes.',
          style: AppTypography.helper,
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _AdjustOfferDialog extends StatefulWidget {
  final String initialValue;

  const _AdjustOfferDialog({required this.initialValue});

  @override
  State<_AdjustOfferDialog> createState() => _AdjustOfferDialogState();
}

class _AdjustOfferDialogState extends State<_AdjustOfferDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ajustar oferta de entrega'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Aumenta tu propuesta para atraer repartidores disponibles en la zona.',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('input-adjust-offer'),
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Nueva oferta (\$)',
              prefixText: '\$ ',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('btn-confirm-adjust-offer'),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Guardar oferta'),
        ),
      ],
    );
  }
}

class _RatingInput {
  final int score;
  final String comment;

  const _RatingInput({required this.score, required this.comment});
}

class _RateDeliveryDialog extends StatefulWidget {
  const _RateDeliveryDialog();

  @override
  State<_RateDeliveryDialog> createState() => _RateDeliveryDialogState();
}

class _RateDeliveryDialogState extends State<_RateDeliveryDialog> {
  int _score = 0;
  final _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_score < 1) return;
    Navigator.pop(
      context,
      _RatingInput(score: _score, comment: _commentController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Calificar entrega'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Selecciona una puntuación de 1 a 5 estrellas.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            DeliveryRatingStarsInput(
              key: const Key('rating-stars-input'),
              onScoreChanged: (v) => setState(() => _score = v),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('rating-comment-field'),
              controller: _commentController,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Comentario (opcional)',
                hintText: 'Cuéntanos tu experiencia...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirm-rating'),
          onPressed: _score >= 1 ? _confirm : null,
          child: const Text('Enviar calificación'),
        ),
      ],
    );
  }
}

class _OfferInput {
  final String amount;
  final String comment;

  const _OfferInput({required this.amount, required this.comment});
}

class _SubmitOfferDialog extends StatefulWidget {
  final double referenceFare;

  const _SubmitOfferDialog({required this.referenceFare});

  @override
  State<_SubmitOfferDialog> createState() => _SubmitOfferDialogState();
}

class _SubmitOfferDialogState extends State<_SubmitOfferDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _commentController = TextEditingController();

  @override
  void dispose() {
    _amountController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _OfferInput(
        amount: _amountController.text.trim(),
        comment: _commentController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enviar oferta'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Referencia: ${formatMoney(widget.referenceFare)} USD · La propuesta no reserva ni asigna la entrega.',
                style: AppTypography.helper,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const Key('offer-amount-field'),
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monto ofertado (USD)',
                  hintText: 'Ej. 3.50',
                  prefixText: '\$ ',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Ingresa un monto.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const Key('offer-comment-field'),
                controller: _commentController,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Nota opcional para el comercio',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirm-submit-offer'),
          onPressed: _confirm,
          child: const Text('Confirmar oferta'),
        ),
      ],
    );
  }
}
