import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../../core/widgets/bd_text_field.dart';
import '../../../auth/presentation/state/current_identity.dart';
import '../../../orders/domain/entities/order.dart';
import '../../../orders/domain/entities/payment_method.dart';
import '../../../orders/domain/entities/payment_status.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../../application/use_cases/verify_payment_use_case.dart';
import '../../domain/entities/payment_record.dart';
import '../widgets/payment_details_card.dart';
import '../widgets/payment_status_chip.dart';

/// Pantalla del comercio para consultar, revisar, aprobar o rechazar el pago
/// de uno de sus pedidos.
///
/// Solo el dueño de la tienda propietaria del pedido puede verificar pagos
/// (validado en UI y mediante RLS en backend).
class StorePaymentPage extends StatefulWidget {
  final String orderId;
  final String storeOwnerId;
  final String? orderStoreId;
  final String? authorizedStoreId;
  final double? orderTotal;
  final PaymentMethod? expectedMethod;
  final IdentityContract? identity;

  final GetPaymentByOrderUseCase? getPaymentByOrderUseCase;
  final ConfirmPaymentUseCase? confirmPaymentUseCase;
  final RejectPaymentUseCase? rejectPaymentUseCase;
  final MarkUnderReviewUseCase? markUnderReviewUseCase;
  final OrderRepository? orderRepository;
  final StoreRepository? storeRepository;

  const StorePaymentPage({
    super.key,
    required this.orderId,
    required this.storeOwnerId,
    this.orderStoreId,
    this.authorizedStoreId,
    this.orderTotal,
    this.expectedMethod,
    this.identity,
    this.getPaymentByOrderUseCase,
    this.confirmPaymentUseCase,
    this.rejectPaymentUseCase,
    this.markUnderReviewUseCase,
    this.orderRepository,
    this.storeRepository,
  });

  @override
  State<StorePaymentPage> createState() => _StorePaymentPageState();
}

class _StorePaymentPageState extends State<StorePaymentPage> {
  bool _isLoading = true;
  bool _isWorking = false;
  String? _errorMessage;
  String? _successMessage;
  String? _ownershipDeniedMessage;
  PaymentRecord? _payment;
  double? _resolvedOrderTotal;
  PaymentMethod? _expectedMethod;
  String? _resolvedOrderStoreId;

  GetPaymentByOrderUseCase? get _getPaymentUseCase =>
      widget.getPaymentByOrderUseCase ??
      (sl.isRegistered<GetPaymentByOrderUseCase>()
          ? sl.get<GetPaymentByOrderUseCase>()
          : null);

  ConfirmPaymentUseCase? get _confirmUseCase =>
      widget.confirmPaymentUseCase ??
      (sl.isRegistered<ConfirmPaymentUseCase>()
          ? sl.get<ConfirmPaymentUseCase>()
          : null);

  RejectPaymentUseCase? get _rejectUseCase =>
      widget.rejectPaymentUseCase ??
      (sl.isRegistered<RejectPaymentUseCase>()
          ? sl.get<RejectPaymentUseCase>()
          : null);

  MarkUnderReviewUseCase? get _markUnderReviewUseCase =>
      widget.markUnderReviewUseCase ??
      (sl.isRegistered<MarkUnderReviewUseCase>()
          ? sl.get<MarkUnderReviewUseCase>()
          : null);

  OrderRepository? get _orderRepository =>
      widget.orderRepository ??
      (sl.isRegistered<OrderRepository>() ? sl.get<OrderRepository>() : null);

  StoreRepository? get _storeRepository =>
      widget.storeRepository ??
      (sl.isRegistered<StoreRepository>() ? sl.get<StoreRepository>() : null);

  IdentityContract? get _effectiveIdentity =>
      widget.identity ?? currentIdentity();

  String? get _syncAccessDeniedReason {
    final identity = _effectiveIdentity;
    if (identity != null && identity.rbacRole != Role.store) {
      return 'Solo los comercios pueden verificar pagos de pedidos.';
    }
    if (identity != null && identity.id != widget.storeOwnerId) {
      return 'No puedes gestionar pagos en nombre de otro comercio.';
    }
    if (widget.orderStoreId != null &&
        widget.authorizedStoreId != null &&
        widget.orderStoreId != widget.authorizedStoreId) {
      return 'No tienes permiso para gestionar pagos de otro comercio.';
    }
    return _ownershipDeniedMessage;
  }

  @override
  void initState() {
    super.initState();
    _resolvedOrderTotal = widget.orderTotal;
    _expectedMethod = widget.expectedMethod;
    _resolvedOrderStoreId = widget.orderStoreId;
    if (_syncAccessDeniedReason == null) {
      _loadPayment();
    } else {
      _isLoading = false;
    }
  }

  Future<void> _loadPayment() async {
    final getPayment = _getPaymentUseCase;
    if (getPayment == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'El servicio de pagos no está disponible sin configuración de Supabase.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    var orderTotal = _resolvedOrderTotal;
    var expectedMethod = _expectedMethod;
    var orderStoreId = _resolvedOrderStoreId;

    // Solo consulta el pedido si faltan datos de contexto.
    if (orderTotal == null || orderStoreId == null) {
      final orderRepo = _orderRepository;
      if (orderRepo != null) {
        final orderRes = await orderRepo.getOrderById(widget.orderId);
        if (!mounted) return;
        final Order? loadedOrder = orderRes.dataOrNull;
        if (loadedOrder != null) {
          orderTotal ??= loadedOrder.total;
          expectedMethod ??= loadedOrder.paymentMethod;
          orderStoreId ??= loadedOrder.storeId;
        }
      }
    }

    // Verifica que el comercio autenticado sea dueño de la tienda del pedido.
    if (orderStoreId != null) {
      if (widget.authorizedStoreId != null &&
          orderStoreId != widget.authorizedStoreId) {
        setState(() {
          _isLoading = false;
          _ownershipDeniedMessage =
              'No tienes permiso para gestionar pagos de otro comercio.';
        });
        return;
      }

      final storeRepo = _storeRepository;
      if (storeRepo != null) {
        final storeRes = await storeRepo.getStoreById(orderStoreId);
        if (!mounted) return;
        final store = storeRes.dataOrNull;
        if (store != null &&
            store.ownerId != widget.storeOwnerId &&
            store.id != widget.storeOwnerId) {
          setState(() {
            _isLoading = false;
            _ownershipDeniedMessage =
                'No tienes permiso para gestionar pagos de otro comercio.';
          });
          return;
        }
      }
    }

    final result = await getPayment(widget.orderId);
    if (!mounted) return;

    result.fold(
      onSuccess: (payment) {
        setState(() {
          _payment = payment;
          _resolvedOrderTotal = orderTotal;
          _expectedMethod = expectedMethod;
          _resolvedOrderStoreId = orderStoreId;
          _isLoading = false;
        });
      },
      onFailure: (failure) {
        setState(() {
          _resolvedOrderTotal = orderTotal;
          _expectedMethod = expectedMethod;
          _resolvedOrderStoreId = orderStoreId;
          _errorMessage = failure.message;
          _isLoading = false;
        });
      },
    );
  }

  Future<void> _confirmPayment() async {
    final payment = _payment;
    final confirmUseCase = _confirmUseCase;
    if (payment == null || confirmUseCase == null) {
      setState(
        () => _errorMessage = 'El servicio de verificación no está disponible.',
      );
      return;
    }

    final input = await showDialog<_ConfirmPaymentInput>(
      context: context,
      builder: (_) => _ConfirmPaymentDialog(payment: payment),
    );
    if (input == null || !mounted) return;

    setState(() {
      _isWorking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final result = await confirmUseCase(
      paymentId: payment.id,
      verifiedBy: widget.storeOwnerId,
      notes: input.notes,
    );
    if (!mounted) return;

    result.fold(
      onSuccess: (updated) {
        setState(() {
          _payment = updated;
          _isWorking = false;
          _successMessage = 'Pago aprobado y confirmado correctamente.';
        });
      },
      onFailure: (failure) {
        setState(() {
          _isWorking = false;
          _errorMessage = failure.message;
        });
      },
    );
  }

  Future<void> _markUnderReview() async {
    final payment = _payment;
    final markUseCase = _markUnderReviewUseCase;
    if (payment == null || markUseCase == null) {
      setState(
        () => _errorMessage = 'El servicio de verificación no está disponible.',
      );
      return;
    }

    setState(() {
      _isWorking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final result = await markUseCase(
      paymentId: payment.id,
      verifiedBy: widget.storeOwnerId,
      notes: 'Pago en proceso de verificación por el comercio.',
    );
    if (!mounted) return;

    result.fold(
      onSuccess: (updated) {
        setState(() {
          _payment = updated;
          _isWorking = false;
          _successMessage = 'Pago marcado en revisión.';
        });
      },
      onFailure: (failure) {
        setState(() {
          _isWorking = false;
          _errorMessage = failure.message;
        });
      },
    );
  }

  Future<void> _rejectPayment() async {
    final payment = _payment;
    final rejectUseCase = _rejectUseCase;
    if (payment == null || rejectUseCase == null) {
      setState(
        () => _errorMessage = 'El servicio de verificación no está disponible.',
      );
      return;
    }

    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectPaymentDialog(),
    );
    if (reason == null || !mounted) return;

    setState(() {
      _isWorking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final result = await rejectUseCase(
      paymentId: payment.id,
      verifiedBy: widget.storeOwnerId,
      reason: reason,
    );
    if (!mounted) return;

    result.fold(
      onSuccess: (updated) {
        setState(() {
          _payment = updated;
          _isWorking = false;
          _successMessage = 'Pago rechazado. Se notificó el motivo.';
        });
      },
      onFailure: (failure) {
        setState(() {
          _isWorking = false;
          _errorMessage = failure.message;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final deniedReason = _syncAccessDeniedReason;
    if (deniedReason != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: const BdTopBar(
          eyebrow: 'PAGO · COMERCIO',
          title: 'Verificación de pago',
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: AppSpacing.screenPadding,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: BdFeedbackBanner(
                  key: const Key('store-payment-access-denied'),
                  title: 'Acceso denegado',
                  message: deniedReason,
                  tone: BdFeedbackTone.error,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'PAGO · COMERCIO',
        title: 'Verificación de pago',
        extraActions: [
          IconButton(
            key: const Key('store-payment-refresh'),
            tooltip: 'Actualizar estado del pago',
            icon: const Icon(Icons.refresh, size: AppSizes.iconMd),
            onPressed: _isLoading || _isWorking ? null : _loadPayment,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadPayment,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: AppSpacing.screenPadding,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildOrderHeader(),
                          const SizedBox(height: AppSpacing.md),
                          if (_getPaymentUseCase == null &&
                              _errorMessage != null) ...[
                            BdFeedbackBanner(
                              message: _errorMessage!,
                              tone: BdFeedbackTone.warning,
                            ),
                          ] else if (_payment == null &&
                              _errorMessage == null) ...[
                            _buildPendingCard(),
                          ] else if (_payment != null) ...[
                            _buildPaymentSection(_payment!),
                          ],
                          if (_successMessage != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            BdFeedbackBanner(
                              message: _successMessage!,
                              tone: BdFeedbackTone.success,
                            ),
                          ],
                          if (_errorMessage != null &&
                              _getPaymentUseCase != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            BdFeedbackBanner(
                              message: _errorMessage!,
                              tone: BdFeedbackTone.error,
                              action: _payment == null
                                  ? BdSecondaryButton(
                                      label: 'Reintentar',
                                      icon: Icons.refresh,
                                      fullWidth: false,
                                      onPressed: _loadPayment,
                                    )
                                  : null,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildOrderHeader() {
    return BdCard(
      backgroundColor: AppColors.primarySoft,
      borderColor: AppColors.primaryBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pedido #${widget.orderId}',
            style: AppTypography.bodySemibold.copyWith(
              color: AppColors.primary,
            ),
          ),
          if (_resolvedOrderTotal != null && _resolvedOrderTotal! > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Total del pedido: \$${_resolvedOrderTotal!.toStringAsFixed(2)} USD',
              style: AppTypography.subtitle,
            ),
          ],
          if (_expectedMethod != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Método esperado: ${_expectedMethod!.label}',
              style: AppTypography.helper,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingCard() {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Estado del pago', style: AppTypography.subtitle),
              const PaymentStatusChip(status: PaymentStatus.pending),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            paymentStatusStoreHelpText(PaymentStatus.pending),
            style: AppTypography.body,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Podrás aprobar o rechazar el pago en cuanto el repartidor registre '
            'el cobro en efectivo o la referencia de transferencia.',
            style: AppTypography.helper,
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentSection(PaymentRecord payment) {
    final canVerify =
        payment.status != PaymentStatus.paid &&
        payment.status != PaymentStatus.refunded;
    final canMarkReview =
        payment.status == PaymentStatus.submitted ||
        payment.status == PaymentStatus.rejected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaymentDetailsCard(
          payment: payment,
          helpText: paymentStatusStoreHelpText(payment.status),
        ),
        if (canVerify) ...[
          const SizedBox(height: AppSpacing.md),
          BdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Acciones de verificación', style: AppTypography.subtitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Confirma únicamente cuando hayas verificado el dinero en '
                  'efectivo o validado la transferencia en tu cuenta.',
                  style: AppTypography.helper,
                ),
                const SizedBox(height: AppSpacing.md),
                BdPrimaryButton(
                  key: const Key('store-confirm-payment'),
                  label: 'Aprobar pago',
                  icon: Icons.check_circle_outline,
                  isLoading: _isWorking,
                  onPressed: _isWorking ? null : _confirmPayment,
                ),
                if (canMarkReview) ...[
                  const SizedBox(height: AppSpacing.sm),
                  BdSecondaryButton(
                    key: const Key('store-mark-under-review'),
                    label: 'Marcar en revisión',
                    icon: Icons.visibility_outlined,
                    onPressed: _isWorking ? null : _markUnderReview,
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                BdSecondaryButton(
                  key: const Key('store-reject-payment'),
                  label: 'Rechazar pago',
                  icon: Icons.cancel_outlined,
                  foregroundColor: AppColors.error,
                  onPressed: _isWorking ? null : _rejectPayment,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ConfirmPaymentInput {
  final String? notes;

  const _ConfirmPaymentInput({this.notes});
}

class _ConfirmPaymentDialog extends StatefulWidget {
  final PaymentRecord payment;

  const _ConfirmPaymentDialog({required this.payment});

  @override
  State<_ConfirmPaymentDialog> createState() => _ConfirmPaymentDialogState();
}

class _ConfirmPaymentDialogState extends State<_ConfirmPaymentDialog> {
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final methodLabel = widget.payment.isCash ? 'efectivo' : 'transferencia';
    final amountText = '\$${widget.payment.amount.toStringAsFixed(2)} USD';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenMargin,
        vertical: AppSpacing.xl,
      ),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardBorder),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Aprobar pago', style: AppTypography.title),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '¿Confirmas que el pago por $methodLabel de $amountText fue '
                'verificado? Esta acción es definitiva.',
                style: AppTypography.body.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              BdTextField(
                fieldKey: const Key('confirm-payment-notes'),
                controller: _notesCtrl,
                label: 'Notas opcionales',
                hintText: 'Ej. Verificado en cuenta bancaria',
                maxLines: 2,
              ),
              const SizedBox(height: AppSpacing.lg),
              BdPrimaryButton(
                key: const Key('confirm-approve-payment'),
                label: 'Confirmar aprobación',
                onPressed: () {
                  final rawNotes = _notesCtrl.text.trim();
                  Navigator.of(context).pop(
                    _ConfirmPaymentInput(
                      notes: rawNotes.isEmpty ? null : rawNotes,
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              BdSecondaryButton(
                label: 'Cancelar',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RejectPaymentDialog extends StatefulWidget {
  const _RejectPaymentDialog();

  @override
  State<_RejectPaymentDialog> createState() => _RejectPaymentDialogState();
}

class _RejectPaymentDialogState extends State<_RejectPaymentDialog> {
  final _reasonCtrl = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reasonCtrl.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorText = 'Indica el motivo del rechazo.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenMargin,
        vertical: AppSpacing.xl,
      ),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardBorder),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Rechazar pago', style: AppTypography.title),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Indica el motivo por el cual no se pudo validar este pago.',
                style: AppTypography.body.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              BdTextField(
                fieldKey: const Key('reject-payment-reason'),
                controller: _reasonCtrl,
                label: 'Motivo del rechazo',
                hintText: 'Ej. Referencia no encontrada en el banco',
                errorText: _errorText,
                maxLines: 3,
                onChanged: (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              BdPrimaryButton(
                key: const Key('confirm-reject-payment'),
                label: 'Confirmar rechazo',
                tone: BdButtonTone.danger,
                onPressed: _submit,
              ),
              const SizedBox(height: AppSpacing.sm),
              BdSecondaryButton(
                label: 'Cancelar',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
