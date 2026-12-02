import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/bd_buttons.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_feedback.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../domain/entities/consulta_servicio.dart';
import '../../domain/entities/event_service.dart';
import '../../domain/entities/ficha_servicio.dart';
import '../../domain/usecases/crear_consulta_servicio_use_case.dart';
import '../../domain/usecases/obtener_consultas_servicio_use_case.dart';
import '../../infrastructure/repositories/in_memory_consulta_servicio_repository.dart';
import '../controllers/consultas_controller.dart';

/// Formulario guiado para que un cliente solicite una cotización / consulta
/// a un proveedor de servicios de eventos.
class SolicitarConsultaPage extends StatefulWidget {
  final FichaServicio ficha;
  final ConsultasController? controller;
  final String customerId;
  final String? initialCustomerName;
  final String? initialCustomerPhone;

  const SolicitarConsultaPage({
    super.key,
    required this.ficha,
    this.controller,
    this.customerId = 'customer-demo',
    this.initialCustomerName,
    this.initialCustomerPhone,
  });

  @override
  State<SolicitarConsultaPage> createState() => _SolicitarConsultaPageState();
}

class _SolicitarConsultaPageState extends State<SolicitarConsultaPage> {
  late final ConsultasController _controller;
  late final bool _isControllerInternal;

  final _formKey = GlobalKey<FormState>();
  final _eventDateController = TextEditingController();
  final _guestCountController = TextEditingController();
  final _locationController = TextEditingController();
  final _budgetController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _notesController = TextEditingController();

  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();

    _nameController.text = widget.initialCustomerName ?? '';
    _phoneController.text = widget.initialCustomerPhone ?? '';

    if (widget.controller != null) {
      _controller = widget.controller!;
      _isControllerInternal = false;
    } else {
      _isControllerInternal = true;
      final crear =
          ServiceLocator.instance.isRegistered<CrearConsultaServicioUseCase>()
          ? ServiceLocator.instance.get<CrearConsultaServicioUseCase>()
          : null;
      final obtener =
          ServiceLocator.instance
              .isRegistered<ObtenerConsultasServicioUseCase>()
          ? ServiceLocator.instance.get<ObtenerConsultasServicioUseCase>()
          : null;

      if (crear != null && obtener != null) {
        _controller = ConsultasController(
          crearConsultaServicioUseCase: crear,
          obtenerConsultasServicioUseCase: obtener,
        );
      } else {
        // Fallback autónomo para pruebas de widget o arranques aislados.
        final repo = InMemoryConsultaServicioRepository();
        _controller = ConsultasController(
          crearConsultaServicioUseCase: CrearConsultaServicioUseCase(repo),
          obtenerConsultasServicioUseCase: ObtenerConsultasServicioUseCase(
            repo,
          ),
        );
      }
    }

    _controller.addListener(_onControllerUpdate);
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    if (_isControllerInternal) {
      _controller.dispose();
    }
    _eventDateController.dispose();
    _guestCountController.dispose();
    _locationController.dispose();
    _budgetController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickEventDate() async {
    final now = DateTime.now();
    final initial = _selectedDate ?? now.add(const Duration(days: 7));

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, now.month, now.day),
      helpText: 'Fecha tentativa del evento',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
      _eventDateController.text = _formatDate(picked);
    }
  }

  String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final consulta = ConsultaServicio(
      id: '',
      serviceId: widget.ficha.id,
      serviceTitle: widget.ficha.title,
      providerId: widget.ficha.providerId,
      customerId: widget.customerId,
      customerName: _nameController.text.trim(),
      customerPhone: _phoneController.text.trim(),
      eventDate: _eventDateController.text.trim(),
      guestCount: int.tryParse(_guestCountController.text.trim()) ?? 0,
      location: _locationController.text.trim(),
      notes: _notesController.text.trim(),
      budgetOffered: double.tryParse(_budgetController.text.trim()) ?? 0.0,
      status: ConsultaServicioStatus.pendiente,
      createdAt: '',
    );

    final created = await _controller.crearConsulta(consulta);

    if (!mounted) return;

    if (created == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _controller.errorMessage ?? 'No se pudo enviar la consulta',
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.mark_email_read_outlined,
          color: Colors.green,
          size: 42,
        ),
        title: const Text('¡Consulta enviada!'),
        content: Text(
          'Tu solicitud para "${widget.ficha.title}" fue registrada. '
          'El proveedor podrá responder con una cotización y podrás '
          'dar seguimiento desde "Mis Consultas de Eventos".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );

    if (mounted) {
      Navigator.pop(context, created);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'SERVICE-05 · COTIZACIÓN',
        title: 'Solicitar Cotización',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ServiceSummary(ficha: widget.ficha),
                    const SizedBox(height: AppSpacing.lg),
                    Text('Datos del evento', style: AppTypography.subtitle),
                    const SizedBox(height: AppSpacing.sm),
                    BdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const Key('consulta_event_date_field'),
                            controller: _eventDateController,
                            decoration: InputDecoration(
                              labelText: 'Fecha tentativa del evento *',
                              hintText: 'AAAA-MM-DD',
                              prefixIcon: const Icon(
                                Icons.calendar_today_outlined,
                              ),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.edit_calendar_outlined),
                                tooltip: 'Elegir fecha',
                                onPressed: _pickEventDate,
                              ),
                            ),
                            validator: (value) {
                              final text = (value ?? '').trim();
                              if (text.isEmpty) {
                                return 'Selecciona la fecha tentativa del evento';
                              }
                              final parsed = DateTime.tryParse(text);
                              if (parsed == null) {
                                return 'Usa el formato AAAA-MM-DD';
                              }
                              final now = DateTime.now();
                              final today = DateTime(
                                now.year,
                                now.month,
                                now.day,
                              );
                              final eventDay = DateTime(
                                parsed.year,
                                parsed.month,
                                parsed.day,
                              );
                              if (eventDay.isBefore(today)) {
                                return 'La fecha no puede ser anterior a hoy';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final guestsField = TextFormField(
                                key: const Key('consulta_guest_count_field'),
                                controller: _guestCountController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Invitados estimados *',
                                  hintText: 'Ej. 80',
                                  prefixIcon: Icon(Icons.groups_outlined),
                                ),
                                validator: (value) {
                                  final count = int.tryParse(
                                    (value ?? '').trim(),
                                  );
                                  if (count == null || count <= 0) {
                                    return 'Ingresa un número válido';
                                  }
                                  if (count > 10000) {
                                    return 'Verifica la cantidad';
                                  }
                                  return null;
                                },
                              );
                              final budgetField = TextFormField(
                                key: const Key('consulta_budget_field'),
                                controller: _budgetController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Presupuesto USD (opcional)',
                                  hintText: 'Ej. 250.00',
                                  prefixIcon: Icon(Icons.attach_money),
                                ),
                                validator: (value) {
                                  final text = (value ?? '').trim();
                                  if (text.isEmpty) return null;
                                  final budget = double.tryParse(text);
                                  if (budget == null || budget < 0) {
                                    return 'Monto inválido';
                                  }
                                  return null;
                                },
                              );

                              if (constraints.maxWidth < 360) {
                                return Column(
                                  children: [
                                    guestsField,
                                    const SizedBox(height: AppSpacing.md),
                                    budgetField,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: guestsField),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(child: budgetField),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          TextFormField(
                            key: const Key('consulta_location_field'),
                            controller: _locationController,
                            decoration: const InputDecoration(
                              labelText: 'Ubicación del evento *',
                              hintText: 'Dirección, sector o local',
                              prefixIcon: Icon(Icons.location_on_outlined),
                            ),
                            validator: (value) {
                              if ((value ?? '').trim().length < 5) {
                                return 'Indica la ubicación del evento';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text('Datos de contacto', style: AppTypography.subtitle),
                    const SizedBox(height: AppSpacing.sm),
                    BdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const Key('consulta_name_field'),
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nombre de contacto *',
                              hintText: '¿Quién solicita la cotización?',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (value) {
                              if ((value ?? '').trim().length < 3) {
                                return 'Ingresa tu nombre completo';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          TextFormField(
                            key: const Key('consulta_phone_field'),
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Teléfono de contacto *',
                              hintText: '0991234567',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (value) {
                              final phone = (value ?? '').trim();
                              final digits = phone.replaceAll(
                                RegExp(r'\D'),
                                '',
                              );
                              if (digits.length < 7 || digits.length > 15) {
                                return 'Ingresa un teléfono válido';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          TextFormField(
                            key: const Key('consulta_notes_field'),
                            controller: _notesController,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Notas o requerimientos especiales',
                              hintText: 'Ej. Barra frente a la piscina, música hasta las 2am...',
                              prefixIcon: Icon(Icons.notes_outlined),
                              alignLabelWithHint: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_controller.errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      BdFeedbackBanner(
                        tone: BdFeedbackTone.error,
                        message: _controller.errorMessage!,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    BdPrimaryButton(
                      key: const Key('consulta_submit_button'),
                      onPressed: _controller.isSending ? null : _submit,
                      isLoading: _controller.isSending,
                      icon: Icons.send_outlined,
                      label: _controller.isSending
                          ? 'Enviando consulta...'
                          : 'Enviar Consulta al Proveedor',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('* Campos obligatorios', style: AppTypography.helper),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceSummary extends StatelessWidget {
  final FichaServicio ficha;

  const _ServiceSummary({required this.ficha});

  @override
  Widget build(BuildContext context) {
    return BdCard(
      backgroundColor: AppColors.primarySoft,
      borderColor: AppColors.primaryBorder,
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            child: Icon(_iconForType(ficha.serviceType)),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ficha.title, style: AppTypography.bodySemibold),
                const SizedBox(height: 2),
                Text(
                  '${ficha.locationLabel} · \$${ficha.estimatedPrice.toStringAsFixed(2)} USD ref.',
                  style: AppTypography.helper,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconForType(EventServiceType type) {
    switch (type) {
      case EventServiceType.bartender:
        return Icons.local_bar;
      case EventServiceType.iceAndCoolers:
        return Icons.ac_unit;
      case EventServiceType.soundAndDj:
        return Icons.speaker_group;
      case EventServiceType.customCocktailBar:
        return Icons.liquor;
      case EventServiceType.other:
        return Icons.celebration;
    }
  }
}
