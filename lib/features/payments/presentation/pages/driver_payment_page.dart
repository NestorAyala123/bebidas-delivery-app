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
import '../../../users/domain/entities/identity_contract.dart';
import '../../../users/domain/entities/role.dart';
import '../../application/use_cases/submit_payment_use_case.dart';
import '../../application/use_cases/verify_payment_use_case.dart';
import '../../domain/entities/payment_record.dart';
import '../widgets/payment_details_card.dart';
import '../widgets/payment_status_chip.dart';

/// Pantalla del repartidor para consultar y registrar el pago de un pedido
/// asignado. Soporta efectivo (con monto recibido y vuelto) y transferencia
/// (banco + código de referencia).
///
/// El repartidor NO puede confirmar ni rechazar pagos: esa acción es exclusiva
/// del comercio (RLS lo valida en backend).
class DriverPaymentPage extends StatefulWidget {
  final String orderId;
  final String driverId;
  final String? deliveryRequestId;
  final String? assignedDriverId;
  final double? orderTotal;
  final PaymentMethod? expectedMethod;
  final IdentityContract? identity;

  final GetPaymentByOrderUseCase? getPaymentByOrderUseCase;
  final SubmitCashPaymentUseCase? submitCashPaymentUseCase;
  final SubmitTransferPaymentUseCase? submitTransferPaymentUseCase;
  final OrderRepository? orderRepository;

  const DriverPaymentPage({
    super.key,
    required this.orderId,
    required this.driverId,
    this.deliveryRequestId,
    this.assignedDriverId,
    this.orderTotal,
    this.expectedMethod,
    this.identity,
    this.getPaymentByOrderUseCase,
    this.submitCashPaymentUseCase,
    this.submitTransferPaymentUseCase,
    this.orderRepository,
  });

  @override
  State<DriverPaymentPage> createState() => _DriverPaymentPageState();
}

class _DriverPaymentPageState extends State<DriverPaymentPage> {
  bool _isLoading = true;
  bool _isWorking = false;
  String? _errorMessage;
  String? _successMessage;
  PaymentRecord? _payment;
  double? _resolvedOrderTotal;
  PaymentMethod _selectedMethod = PaymentMethod.cash;
  PaymentMethod? _expectedMethod;

  final _amountReceivedCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _referenceCtrl = TextEditingController();

  GetPaymentByOrderUseCase? get _getPaymentUseCase =>
      widget.getPaymentByOrderUseCase ??
      (sl.isRegistered<GetPaymentByOrderUseCase>()
          ? sl.get<GetPaymentByOrderUseCase>()
          : null);

  SubmitCashPaymentUseCase? get _submitCashUseCase =>
      widget.submitCashPaymentUseCase ??
      (sl.isRegistered<SubmitCashPaymentUseCase>()
          ? sl.get<SubmitCashPaymentUseCase>()
          : null);

  SubmitTransferPaymentUseCase? get _submitTransferUseCase =>
      widget.submitTransferPaymentUseCase ??
      (sl.isRegistered<SubmitTransferPaymentUseCase>()
          ? sl.get<SubmitTransferPaymentUseCase>()
          : null);

  OrderRepository? get _orderRepository =>
      widget.orderRepository ??
      (sl.isRegistered<OrderRepository>() ? sl.get<OrderRepository>() : null);

  IdentityContract? get _effectiveIdentity =>
      widget.identity ?? currentIdentity();

  String? get _accessDeniedReason {
    final identity = _effectiveIdentity;
    if (identity != null && identity.rbacRole != Role.driver) {
      return 'Solo los repartidores pueden registrar pagos contra entrega.';
    }
    if (widget.assignedDriverId != null &&
        widget.assignedDriverId != widget.driverId) {
      return 'Solo el repartidor asignado a esta entrega puede gestionar este pago.';
    }
    if (identity != null &&
        widget.assignedDriverId != null &&
        identity.id != widget.assignedDriverId) {
      return 'Solo el repartidor asignado a esta entrega puede gestionar este pago.';
    }
    if (identity != null && identity.id != widget.driverId) {
      return 'No puedes registrar pagos en nombre de otro repartidor.';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _resolvedOrderTotal = widget.orderTotal;
    _expectedMethod = widget.expectedMethod;
    if (widget.expectedMethod != null) {
      _selectedMethod = widget.expectedMethod!;
    }
    if (_accessDeniedReason == null) {
      _loadPayment();
    } else {
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _amountReceivedCtrl.dispose();
    _bankCtrl.dispose();
    _referenceCtrl.dispose();
    super.dispose();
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

    double? orderTotal = _resolvedOrderTotal;
    PaymentMethod? expectedMethod = _expectedMethod;

    // Solo consulta el pedido si no se recibió el total por parámetro.
    if (orderTotal == null || orderTotal <= 0) {
      final orderRepo = _orderRepository;
      if (orderRepo != null) {
        final orderRes = await orderRepo.getOrderById(widget.orderId);
        if (!mounted) return;
        final Order? loadedOrder = orderRes.dataOrNull;
        if (loadedOrder != null) {
          orderTotal = loadedOrder.total;
          expectedMethod ??= loadedOrder.paymentMethod;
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
          if (payment == null && expectedMethod != null) {
            _selectedMethod = expectedMethod;
          }
          _isLoading = false;
        });
      },
      onFailure: (failure) {
        setState(() {
          _resolvedOrderTotal = orderTotal;
          _expectedMethod = expectedMethod;
          _errorMessage = failure.message;
          _isLoading = false;
        });
      },
    );
  }

  int get _orderTotalCents => ((_resolvedOrderTotal ?? 0) * 100).round();

  double? _parseAmount(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  /// Vuelto calculado a partir del monto recibido (en centavos).
  /// Devuelve negativo si entregó menos de lo debido, o `null` si no es válido.
  int? get _rawDiffCents {
    if (_orderTotalCents <= 0) return null;
    final parsed = _parseAmount(_amountReceivedCtrl.text);
    if (parsed == null || parsed <= 0) return null;
    final receivedCents = (parsed * 100).round();
    return receivedCents - _orderTotalCents;
  }

  Future<void> _submitCash() async {
    final submitCash = _submitCashUseCase;
    if (submitCash == null) {
      setState(
        () => _errorMessage = 'El servicio de pagos no está disponible.',
      );
      return;
    }

    if (_orderTotalCents <= 0) {
      setState(
        () => _errorMessage =
            'No se pudo determinar el total del pedido para calcular el cobro.',
      );
      return;
    }

    final received = _parseAmount(_amountReceivedCtrl.text);
    if (received == null || received <= 0) {
      setState(
        () => _errorMessage = 'Ingresa el monto que el cliente entregó.',
      );
      return;
    }

    final receivedCents = (received * 100).round();
    if (receivedCents < _orderTotalCents) {
      final totalText = (_orderTotalCents / 100).toStringAsFixed(2);
      setState(
        () => _errorMessage =
            'El monto recibido debe cubrir el total del pedido (\$$totalText).',
      );
      return;
    }

    setState(() {
      _isWorking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final input = CashPaymentInput(
      orderId: widget.orderId,
      deliveryRequestId: widget.deliveryRequestId,
      submittedBy: widget.driverId,
      amountDueCents: _orderTotalCents,
      amountReceivedCents: receivedCents,
    );

    final result = await submitCash(input);
    if (!mounted) return;

    result.fold(
      onSuccess: (payment) {
        final changeText = ((receivedCents - _orderTotalCents) / 100)
            .toStringAsFixed(2);
        setState(() {
          _payment = payment;
          _isWorking = false;
          _successMessage =
              'Pago en efectivo registrado. Vuelto: \$$changeText USD.';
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

  Future<void> _submitTransfer() async {
    final submitTransfer = _submitTransferUseCase;
    if (submitTransfer == null) {
      setState(
        () => _errorMessage = 'El servicio de pagos no está disponible.',
      );
      return;
    }

    if (_orderTotalCents <= 0) {
      setState(
        () => _errorMessage = 'No se pudo determinar el total del pedido para registrar la transferencia.',
      );
      return;
    }

    final bank = _bankCtrl.text.trim();
    final reference = _referenceCtrl.text.trim();
    if (bank.isEmpty) {
      setState(() => _errorMessage = 'Ingresa el banco de la transferencia.');
      return;
    }
    if (reference.isEmpty) {
      setState(
        () => _errorMessage =
            'Ingresa el código o número de referencia de la transferencia.',
      );
      return;
    }

    setState(() {
      _isWorking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final input = TransferPaymentInput(
      orderId: widget.orderId,
      deliveryRequestId: widget.deliveryRequestId,
      submittedBy: widget.driverId,
      amountCents: _orderTotalCents,
      bankName: bank,
      referenceCode: reference,
      voucherUrl: null, // Storage pendiente de configurar
    );

    final result = await submitTransfer(input);
    if (!mounted) return;

    result.fold(
      onSuccess: (payment) {
        setState(() {
          _payment = payment;
          _isWorking = false;
          _successMessage =
              'Transferencia registrada. El comercio verificará la referencia. '
              'El pago no queda confirmado hasta su aprobación.';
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
    final deniedReason = _accessDeniedReason;
    if (deniedReason != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: const BdTopBar(
          eyebrow: 'PAGO · REPARTIDOR',
          title: 'Pago del pedido',
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: AppSpacing.screenPadding,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: BdFeedbackBanner(
                  key: const Key('driver-payment-access-denied'),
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
        eyebrow: 'PAGO · REPARTIDOR',
        title: 'Pago del pedido',
        extraActions: [
          IconButton(
            key: const Key('driver-payment-refresh'),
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
                          if (_payment != null) ...[
                            _buildPaymentInfo(),
                          ] else if (_errorMessage != null &&
                              _getPaymentUseCase == null) ...[
                            BdFeedbackBanner(
                              message: _errorMessage!,
                              tone: BdFeedbackTone.warning,
                            ),
                          ] else if (_resolvedOrderTotal != null &&
                              _resolvedOrderTotal! > 0) ...[
                            _buildMethodSelector(),
                            const SizedBox(height: AppSpacing.md),
                            if (_selectedMethod == PaymentMethod.cash)
                              _buildCashForm()
                            else
                              _buildTransferForm(),
                          ] else if (_errorMessage == null) ...[
                            BdFeedbackBanner(
                              message: 'No se pudo obtener el importe total del pedido.',
                              tone: BdFeedbackTone.error,
                              action: BdSecondaryButton(
                                label: 'Reintentar',
                                icon: Icons.refresh,
                                fullWidth: false,
                                onPressed: _loadPayment,
                              ),
                            ),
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
                          const SizedBox(height: AppSpacing.md),
                          const BdFeedbackBanner(
                            message:
                                'El repartidor registra el pago; el comercio lo verifica. '
                                'Una transferencia no queda pagada hasta que el comercio la confirme.',
                            tone: BdFeedbackTone.info,
                          ),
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
    final totalText = _resolvedOrderTotal != null && _resolvedOrderTotal! > 0
        ? '\$${_resolvedOrderTotal!.toStringAsFixed(2)} USD'
        : 'Por confirmar';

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
          const SizedBox(height: AppSpacing.xs),
          Text('Total a cobrar: $totalText', style: AppTypography.subtitle),
          if (_expectedMethod != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Método seleccionado por el cliente: ${_expectedMethod!.label}',
              style: AppTypography.helper,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMethodSelector() {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Método de cobro recibido', style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                key: const Key('payment-method-cash'),
                label: const Text('Efectivo'),
                selected: _selectedMethod == PaymentMethod.cash,
                onSelected: _isWorking
                    ? null
                    : (_) => setState(() {
                        _selectedMethod = PaymentMethod.cash;
                        _errorMessage = null;
                      }),
                selectedColor: AppColors.primarySoft,
                backgroundColor: AppColors.surface,
                labelStyle: AppTypography.label.copyWith(
                  color: _selectedMethod == PaymentMethod.cash
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                side: BorderSide(
                  color: _selectedMethod == PaymentMethod.cash
                      ? AppColors.primary
                      : AppColors.border,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadius.badgeBorder,
                ),
              ),
              ChoiceChip(
                key: const Key('payment-method-transfer'),
                label: const Text('Transferencia'),
                selected: _selectedMethod == PaymentMethod.transfer,
                onSelected: _isWorking
                    ? null
                    : (_) => setState(() {
                        _selectedMethod = PaymentMethod.transfer;
                        _errorMessage = null;
                      }),
                selectedColor: AppColors.accentSoft,
                backgroundColor: AppColors.surface,
                labelStyle: AppTypography.label.copyWith(
                  color: _selectedMethod == PaymentMethod.transfer
                      ? AppColors.accent
                      : AppColors.textSecondary,
                ),
                side: BorderSide(
                  color: _selectedMethod == PaymentMethod.transfer
                      ? AppColors.accent
                      : AppColors.border,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadius.badgeBorder,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentInfo() {
    final payment = _payment!;
    final showWaitingNote =
        payment.status == PaymentStatus.submitted ||
        payment.status == PaymentStatus.underReview;

    return PaymentDetailsCard(
      payment: payment,
      helpText: paymentStatusHelpText(payment.status),
      footer: showWaitingNote
          ? Text(
              'Espera la verificación del comercio.',
              style: AppTypography.helper.copyWith(
                color: AppColors.textSecondary,
                fontStyle: FontStyle.italic,
              ),
            )
          : null,
    );
  }

  Widget _buildCashForm() {
    final diffCents = _rawDiffCents;
    String? helperText;
    String? inlineErrorText;

    if (diffCents != null) {
      if (diffCents >= 0) {
        helperText =
            'Vuelto a entregar: \$${(diffCents / 100).toStringAsFixed(2)} USD';
      } else {
        inlineErrorText =
            'Faltan \$${((-diffCents) / 100).toStringAsFixed(2)} USD para cubrir el total.';
      }
    }

    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Registrar efectivo', style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.md),
          BdTextField(
            fieldKey: const Key('cash-amount-received'),
            controller: _amountReceivedCtrl,
            label: 'Monto recibido del cliente',
            hintText: (_orderTotalCents / 100).toStringAsFixed(2),
            prefixText: '\$ ',
            helperText: helperText,
            errorText: inlineErrorText,
            onChanged: (_) => setState(() => _errorMessage = null),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (diffCents != null && diffCents >= 0) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              key: const Key('cash-change-due-summary'),
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadius.fieldBorder,
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Vuelto calculado', style: AppTypography.bodySemibold),
                  Text(
                    '\$${(diffCents / 100).toStringAsFixed(2)} USD',
                    style: AppTypography.priceSmall.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          BdPrimaryButton(
            key: const Key('submit-cash-payment'),
            label: _isWorking ? 'Registrando...' : 'Registrar pago en efectivo',
            icon: Icons.payments_outlined,
            isLoading: _isWorking,
            onPressed: _isWorking ? null : _submitCash,
          ),
        ],
      ),
    );
  }

  Widget _buildTransferForm() {
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Registrar transferencia', style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Importe esperado: \$${(_orderTotalCents / 100).toStringAsFixed(2)} USD',
            style: AppTypography.bodySemibold,
          ),
          const SizedBox(height: AppSpacing.md),
          BdTextField(
            fieldKey: const Key('transfer-bank'),
            controller: _bankCtrl,
            label: 'Banco',
            hintText: 'Banco Pichincha',
            prefixIcon: Icons.account_balance_outlined,
            onChanged: (_) => setState(() => _errorMessage = null),
          ),
          const SizedBox(height: AppSpacing.md),
          BdTextField(
            fieldKey: const Key('transfer-reference'),
            controller: _referenceCtrl,
            label: 'Código de referencia',
            hintText: 'TRF-2026-001',
            prefixIcon: Icons.receipt_outlined,
            onChanged: (_) => setState(() => _errorMessage = null),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'La subida de comprobantes estará disponible cuando se configure '
            'el almacenamiento. Registra el código de referencia por ahora.',
            style: AppTypography.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          BdPrimaryButton(
            key: const Key('submit-transfer-payment'),
            label: _isWorking ? 'Registrando...' : 'Registrar transferencia',
            icon: Icons.account_balance_outlined,
            tone: BdButtonTone.accent,
            isLoading: _isWorking,
            onPressed: _isWorking ? null : _submitTransfer,
          ),
        ],
      ),
    );
  }
}
