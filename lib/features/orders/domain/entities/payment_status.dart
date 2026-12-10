/// Estado de pago de un pedido.
///
/// Ciclo de vida:
///   pending    → el cliente seleccionó un método pero no pagó aún.
///   submitted  → el repartidor registró el pago (efectivo o transferencia).
///   underReview → el comercio recibió el registro y lo está revisando.
///   paid       → el comercio confirmó la recepción del dinero.
///   rejected   → el comercio rechazó el comprobante o no pudo verificarlo.
///   refunded   → se ejecutó una devolución real (requiere operación backend).
///
/// Solo el comercio puede mover el estado a [paid] o [rejected].
/// El repartidor solo puede mover de [pending] a [submitted].
/// La entidad es Dart puro; sin dependencias de Flutter ni Supabase.
enum PaymentStatus {
  pending,
  submitted,
  underReview,
  paid,
  rejected,
  refunded;

  bool get isPending => this == PaymentStatus.pending;
  bool get isSubmitted => this == PaymentStatus.submitted;
  bool get isPaid => this == PaymentStatus.paid;
  bool get isRejected => this == PaymentStatus.rejected;
  bool get isResolved =>
      this == PaymentStatus.paid ||
      this == PaymentStatus.rejected ||
      this == PaymentStatus.refunded;

  String get displayName => switch (this) {
    PaymentStatus.pending => 'Pendiente de pago',
    PaymentStatus.submitted => 'Pago registrado',
    PaymentStatus.underReview => 'En verificación',
    PaymentStatus.paid => 'Pagado',
    PaymentStatus.rejected => 'Pago rechazado',
    PaymentStatus.refunded => 'Reembolsado',
  };
}
