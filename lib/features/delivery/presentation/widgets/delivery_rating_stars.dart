import 'package:flutter/material.dart';

import '../../../../core/widgets/bd_rating_control.dart';

/// Selector de estrellas para calificar una entrega (1 a 5).
///
/// 100% UI pura: la selección se entrega al caso de uso vía callback. No
/// contiene reglas de negocio.
class DeliveryRatingStarsInput extends StatefulWidget {
  final int? initialScore;
  final ValueChanged<int>? onScoreChanged;

  const DeliveryRatingStarsInput({
    super.key,
    this.initialScore,
    this.onScoreChanged,
  });

  @override
  State<DeliveryRatingStarsInput> createState() =>
      _DeliveryRatingStarsInputState();
}

class _DeliveryRatingStarsInputState extends State<DeliveryRatingStarsInput> {
  late int _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialScore ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return BdRatingControl(
      score: _selected,
      starSize: 36,
      alignment: MainAxisAlignment.center,
      useStarKeys: true,
      onChanged: (value) {
        setState(() => _selected = value);
        widget.onScoreChanged?.call(value);
      },
    );
  }
}
