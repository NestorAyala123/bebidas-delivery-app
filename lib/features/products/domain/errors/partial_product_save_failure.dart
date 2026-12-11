import '../../../../core/errors/failures.dart';
import '../entities/product.dart';

/// Error específico cuando el `INSERT` del producto tuvo éxito en el servidor
/// (ya existe un UUID real), pero falló la actualización posterior de sus reglas
/// de precio (`price_rules`).
///
/// Transporta [createdProduct] para que la UI conserve el UUID real y permita
/// reintentar la actualización sin ejecutar un segundo `INSERT` (evitando
/// duplicados).
class PartialProductSaveFailure extends Failure {
  final Product createdProduct;
  final Failure cause;

  const PartialProductSaveFailure({
    required this.createdProduct,
    required this.cause,
    String? message,
  }) : super(
         message ??
             'El producto se creó correctamente, pero falló el guardado de las '
                 'reglas de precio. Pulsa guardar nuevamente para reintentar sin '
                 'duplicarlo.',
       );
}
