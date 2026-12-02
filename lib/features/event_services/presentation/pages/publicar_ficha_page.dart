import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/result/result.dart';
import '../../../../core/widgets/bd_cards.dart';
import '../../../../core/widgets/bd_navigation.dart';
import '../../../auth/presentation/state/current_identity.dart';
import '../../domain/entities/event_service.dart';
import '../../domain/entities/ficha_servicio.dart';
import '../../domain/usecases/publicar_ficha_use_case.dart';
import '../controllers/event_services_controller.dart';

/// Pantalla con formulario para publicar una ficha básica de proveedor de eventos.
class PublicarFichaPage extends StatefulWidget {
  final EventServicesController? controller;

  const PublicarFichaPage({super.key, this.controller});

  @override
  State<PublicarFichaPage> createState() => _PublicarFichaPageState();
}

class _PublicarFichaPageState extends State<PublicarFichaPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _phoneController = TextEditingController();
  final _locationController = TextEditingController();

  EventServiceType _selectedType = EventServiceType.bartender;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _submitForm() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    final price = double.tryParse(_priceController.text.trim()) ?? 0.0;
    final now = DateTime.now().toIso8601String();

    final nuevaFicha = FichaServicio(
      id: '',
      // Contrato Servicios → chat: el proveedor es el usuario con sesión.
      providerId: currentIdentity()?.id ?? 'prov-user-current',
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      serviceType: _selectedType,
      estimatedPrice: price,
      locationLabel: _locationController.text.trim(),
      contactPhone: _phoneController.text.trim(),
      createdAt: now,
      isAvailable: true,
    );

    if (widget.controller != null) {
      final res = await widget.controller!.publishFicha(nuevaFicha);
      if (!mounted) return;
      setState(() => _isSubmitting = false);

      switch (res) {
        case Success():
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('¡Ficha de servicio publicada con éxito!'),
              backgroundColor: Colors.green,
            ),
          );
          Navigator.pop(context, true);
        case FailureResult(:final failure):
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(failure.toString()),
              backgroundColor: Colors.red,
            ),
          );
      }
    } else {
      // Resolución directa por UseCase si no se inyectó controlador específico
      final useCase =
          ServiceLocator.instance.isRegistered<PublicarFichaUseCase>()
          ? ServiceLocator.instance.get<PublicarFichaUseCase>()
          : null;

      if (useCase != null) {
        final res = await useCase(nuevaFicha);
        if (!mounted) return;
        setState(() => _isSubmitting = false);

        switch (res) {
          case Success():
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('¡Ficha de servicio publicada con éxito!'),
                backgroundColor: Colors.green,
              ),
            );
            Navigator.pop(context, true);
          case FailureResult(:final failure):
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(failure.message),
                backgroundColor: Colors.red,
              ),
            );
        }
      } else {
        setState(() => _isSubmitting = false);
        Navigator.pop(context, true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const BdTopBar(
        eyebrow: 'SERVICE-04 · PUBLICAR',
        title: 'Publicar Ficha de Eventos',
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
                    Text(
                      'Datos de la Ficha Básica',
                      style: AppTypography.title,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Publica tu servicio para que los clientes que organizan fiestas o eventos puedan contratarte.',
                      style: AppTypography.helper,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    BdCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Tipo de Servicio
                          Text(
                            'Categoría de Servicio',
                            style: AppTypography.label.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          DropdownButtonFormField<EventServiceType>(
                            initialValue: _selectedType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.category),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: EventServiceType.bartender,
                                child: Text(
                                  'Bartender / Coctelero',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: EventServiceType.iceAndCoolers,
                                child: Text(
                                  'Hielo y Enfriadores',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: EventServiceType.soundAndDj,
                                child: Text(
                                  'Sonido y DJ',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: EventServiceType.customCocktailBar,
                                child: Text(
                                  'Barra de Cocteles Móvil',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DropdownMenuItem(
                                value: EventServiceType.other,
                                child: Text(
                                  'Otro Servicio para Eventos',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedType = val);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Título
                          TextFormField(
                            controller: _titleController,
                            decoration: const InputDecoration(
                              labelText: 'Título del Servicio *',
                              hintText: 'Ej. Bartender Profesional para Bodas',
                              prefixIcon: Icon(Icons.title),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().length < 3) {
                                return 'Ingresa un título de al menos 3 caracteres';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Precio Estimado
                          TextFormField(
                            controller: _priceController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Precio Estimado (USD) *',
                              hintText: '150.00',
                              prefixIcon: Icon(Icons.attach_money),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Ingresa un precio referencial';
                              }
                              final parsed = double.tryParse(val.trim());
                              if (parsed == null || parsed < 0) {
                                return 'Ingresa un monto numérico válido';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Teléfono de Contacto
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Teléfono / WhatsApp *',
                              hintText: '+593 99 123 4567',
                              prefixIcon: Icon(Icons.phone),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'El teléfono de contacto es obligatorio';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Ubicación / Zona de cobertura
                          TextFormField(
                            controller: _locationController,
                            decoration: const InputDecoration(
                              labelText: 'Zona de Cobertura / Ciudad *',
                              hintText: 'Ej. Manta, Portoviejo, Manabí',
                              prefixIcon: Icon(Icons.location_on),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Indica la ciudad o zona de cobertura';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Descripción
                          TextFormField(
                            controller: _descriptionController,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: 'Descripción y Alcance *',
                              hintText: 'Detalla lo que incluye tu servicio (horas de atención, equipos, insumos...)',
                              alignLabelWithHint: true,
                            ),
                            validator: (val) {
                              if (val == null || val.trim().length < 10) {
                                return 'La descripción debe tener al menos 10 caracteres';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // Botón Publicar
                    ElevatedButton.icon(
                      onPressed: _isSubmitting ? null : _submitForm,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: AppColors.onPrimary,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.publish),
                      label: Text(
                        _isSubmitting
                            ? 'Publicando...'
                            : 'Publicar Ficha Básica',
                      ),
                    ),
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
