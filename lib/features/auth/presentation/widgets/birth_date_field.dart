import 'package:flutter/material.dart';

import '../../../../core/widgets/bd_text_field.dart';
import '../../../users/domain/validators/age_validator.dart';

/// Campo reutilizable para capturar o mostrar la fecha de nacimiento (`yyyy-MM-dd`).
class BirthDateField extends StatelessWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final bool readOnly;
  final bool isRequired;
  final String? helperText;
  final TextInputAction textInputAction;
  final ValueChanged<DateTime>? onDatePicked;

  const BirthDateField({
    super.key,
    this.fieldKey,
    required this.controller,
    this.readOnly = false,
    this.isRequired = true,
    this.helperText,
    this.textInputAction = TextInputAction.next,
    this.onDatePicked,
  });

  Future<void> _pickDate(BuildContext context) async {
    if (readOnly) return;
    final now = DateTime.now();
    final initial =
        AgeValidator.parseDateInput(controller.text) ??
        DateTime(now.year - AgeValidator.minimumAge, now.month, now.day);
    final firstDate = DateTime(now.year - AgeValidator.maxAgeYears, 1, 1);
    final safeInitial = initial.isBefore(firstDate)
        ? firstDate
        : (initial.isAfter(now) ? now : initial);

    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstDate,
      lastDate: now,
      helpText: 'Selecciona tu fecha de nacimiento',
    );
    if (picked == null) return;
    controller.text = AgeValidator.formatIsoDate(picked);
    onDatePicked?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    return BdTextField(
      fieldKey: fieldKey,
      controller: controller,
      label: 'Fecha de nacimiento (+18)',
      hintText: '2000-05-15',
      helperText:
          helperText ??
          'Formato AAAA-MM-DD (o DD/MM/AAAA). Debes ser mayor de 18 años.',
      keyboardType: TextInputType.datetime,
      textInputAction: textInputAction,
      readOnly: readOnly,
      prefixIcon: Icons.cake_outlined,
      suffixIcon: readOnly
          ? null
          : IconButton(
              tooltip: 'Elegir fecha',
              icon: const Icon(Icons.calendar_today_outlined),
              onPressed: () => _pickDate(context),
            ),
      validator: (value) {
        if (readOnly) return null;
        final raw = value?.trim() ?? '';
        if (raw.isEmpty) {
          return isRequired
              ? 'Debes ingresar tu fecha de nacimiento (+18).'
              : null;
        }
        final parsed = AgeValidator.parseDateInput(raw);
        if (parsed == null) {
          return 'Usa un formato válido (AAAA-MM-DD o DD/MM/AAAA).';
        }
        return AgeValidator.validateAdultBirthDate(parsed);
      },
    );
  }
}
