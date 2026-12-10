import 'package:flutter/material.dart';

import '../../../../core/widgets/bd_status_badge.dart';
import '../../../orders/domain/entities/payment_status.dart';

/// Etiqueta visual del estado de un pago, con icono y texto en español.
/// Colores alineados con el sistema de diseño Bd*.
class PaymentStatusChip extends StatelessWidget {
  final PaymentStatus status;

  const PaymentStatusChip({super.key, required this.status});

  (BdStatusTone tone, String label, IconData icon) get _style =>
      switch (status) {
        PaymentStatus.pending => (
          BdStatusTone.pending,
          'Pendiente de pago',
          Icons.schedule_outlined,
        ),
        PaymentStatus.submitted => (
          BdStatusTone.inTransit,
          'Pago registrado',
          Icons.receipt_long_outlined,
        ),
        PaymentStatus.underReview => (
          BdStatusTone.pending,
          'En verificación',
          Icons.visibility_outlined,
        ),
        PaymentStatus.paid => (
          BdStatusTone.delivered,
          'Pagado',
          Icons.check_circle_outline,
        ),
        PaymentStatus.rejected => (
          BdStatusTone.rejected,
          'Pago rechazado',
          Icons.cancel_outlined,
        ),
        PaymentStatus.refunded => (
          BdStatusTone.neutral,
          'Reembolsado',
          Icons.replay_outlined,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final (tone, label, icon) = _style;
    return BdStatusBadge(label: label, tone: tone, icon: icon, compact: true);
  }
}

/// Texto descriptivo del estado del pago para el repartidor.
String paymentStatusHelpText(PaymentStatus status) => switch (status) {
  PaymentStatus.pending =>
    'El cliente aún no ha entregado el dinero. Registra el pago al recibirlo.',
  PaymentStatus.submitted =>
    'Registraste el pago. El comercio lo revisará para confirmarlo.',
  PaymentStatus.underReview =>
    'El comercio está revisando el registro. Espera su respuesta.',
  PaymentStatus.paid =>
    'El comercio confirmó la recepción del dinero. Pago completado.',
  PaymentStatus.rejected =>
    'El comercio rechazó el pago. Revisa el motivo y coordina con el comercio.',
  PaymentStatus.refunded =>
    'Se ejecutó una devolución. Contacta al comercio para más detalles.',
};

/// Texto descriptivo del estado del pago para el comercio.
String paymentStatusStoreHelpText(PaymentStatus status) => switch (status) {
  PaymentStatus.pending => 'El repartidor aún no registra el pago.',
  PaymentStatus.submitted =>
    'El repartidor registró el pago. Revísalo y confírmalo o recházalo.',
  PaymentStatus.underReview => 'Estás revisando este pago. Confírmalo o recházalo cuando tengas el resultado.',
  PaymentStatus.paid => 'Confirmaste la recepción del dinero. Pago completado.',
  PaymentStatus.rejected => 'Rechazaste este pago. El motivo está registrado.',
  PaymentStatus.refunded => 'Se ejecutó una devolución.',
};
