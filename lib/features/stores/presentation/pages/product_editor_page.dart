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
import '../../../chat/presentation/widgets/chat_inbox_button.dart';
import '../../../pricing/domain/entities/price_rule.dart';
import '../../../products/application/use_cases/save_product_use_case.dart';
import '../../../products/domain/entities/product.dart';
import '../../../products/domain/errors/partial_product_save_failure.dart';
import '../../../returnable_containers/domain/entities/returnable_container.dart';

/// Formulario dedicado de creación y edición de producto (`STORE-03`).
///
/// Conserva `initialProduct.id` al editar para no alterar precios congelados
/// en pedidos históricos.
class ProductEditorPage extends StatefulWidget {
  final String storeId;
  final Product? initialProduct;
  final SaveProductUseCase? saveProductUseCase;

  const ProductEditorPage({
    super.key,
    required this.storeId,
    this.initialProduct,
    this.saveProductUseCase,
  });

  @override
  State<ProductEditorPage> createState() => _ProductEditorPageState();
}

class _ProductEditorPageState extends State<ProductEditorPage> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _imageController = TextEditingController();
  final _depositController = TextEditingController();
  final _tierQuantityController = TextEditingController();
  final _tierPriceController = TextEditingController();

  late String _productId;
  bool _persistedInServer = false;
  bool _isAvailable = true;
  bool _isReturnable = false;
  bool _saving = false;
  String? _errorMessage;
  final List<_EditableTier> _tiers = [];

  bool get _isEditing => widget.initialProduct != null || _persistedInServer;

  SaveProductUseCase get _saveProduct =>
      widget.saveProductUseCase ?? sl.get<SaveProductUseCase>();

  @override
  void initState() {
    super.initState();
    final product = widget.initialProduct;
    _productId = product?.id ?? '';

    if (product != null) {
      _nameController.text = product.name;
      _descriptionController.text = product.description;
      _priceController.text = product.basePrice.toStringAsFixed(2);
      _imageController.text = product.imageUrl ?? '';
      _isAvailable = product.isAvailable;
      _isReturnable = product.isReturnableContainer;
      if (product.containerDepositPrice > 0) {
        _depositController.text = product.containerDepositPrice.toStringAsFixed(
          2,
        );
      }

      final seenQuantities = <int>{};
      for (final rule in product.priceRules) {
        if (seenQuantities.add(rule.minQuantity)) {
          _tiers.add(
            _EditableTier(
              id: rule.id,
              minQuantity: rule.minQuantity,
              unitPrice: rule.unitPrice,
            ),
          );
        }
      }
      for (final tier in product.quantityTiers) {
        if (seenQuantities.add(tier.minQuantity)) {
          _tiers.add(
            _EditableTier(
              id: 'tier-${tier.minQuantity}',
              minQuantity: tier.minQuantity,
              unitPrice: tier.unitPrice,
            ),
          );
        }
      }
      _tiers.sort((a, b) => a.minQuantity.compareTo(b.minQuantity));
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _nameController,
      _descriptionController,
      _priceController,
      _imageController,
      _depositController,
      _tierQuantityController,
      _tierPriceController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _parseNumber(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return double.tryParse(normalized);
  }

  void _addTier() {
    final minQty = int.tryParse(_tierQuantityController.text.trim());
    final unitPrice = _parseNumber(_tierPriceController.text);
    if (minQty == null || minQty <= 1 || unitPrice == null || unitPrice < 0) {
      setState(() {
        _errorMessage = 'Ingresa una cantidad mínima mayor que 1 y un precio escalonado válido.';
      });
      return;
    }
    if (_tiers.any((t) => t.minQuantity == minQty)) {
      setState(() {
        _errorMessage =
            'Ya existe un rango de precio para $minQty o más unidades.';
      });
      return;
    }

    setState(() {
      _errorMessage = null;
      _tiers.add(
        _EditableTier(
          id: 'rule-${DateTime.now().microsecondsSinceEpoch}-$minQty',
          minQuantity: minQty,
          unitPrice: unitPrice,
        ),
      );
      _tiers.sort((a, b) => a.minQuantity.compareTo(b.minQuantity));
      _tierQuantityController.clear();
      _tierPriceController.clear();
    });
  }

  Future<void> _save() async {
    if (_saving) return;

    final basePrice = _parseNumber(_priceController.text);
    if (_nameController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'El nombre del producto es obligatorio.');
      return;
    }
    if (basePrice == null || basePrice < 0) {
      setState(() => _errorMessage = 'Ingresa un precio base válido en USD.');
      return;
    }

    double deposit = 0.0;
    if (_isReturnable) {
      final parsedDeposit = _parseNumber(_depositController.text);
      if (parsedDeposit == null || parsedDeposit <= 0) {
        setState(() {
          _errorMessage =
              'El depósito debe ser mayor que cero para un envase retornable.';
        });
        return;
      }
      deposit = parsedDeposit;
    }

    // Si el usuario dejó datos escritos en el formulario de rango sin pulsar
    // "Agregar rango", los validamos e incorporamos automáticamente al guardar.
    final pendingQtyRaw = _tierQuantityController.text.trim();
    final pendingPriceRaw = _tierPriceController.text.trim();
    final effectiveTiers = List<_EditableTier>.of(_tiers);
    if (pendingQtyRaw.isNotEmpty || pendingPriceRaw.isNotEmpty) {
      final minQty = int.tryParse(pendingQtyRaw);
      final unitPrice = _parseNumber(pendingPriceRaw);
      if (minQty == null || minQty <= 1 || unitPrice == null || unitPrice < 0) {
        setState(() {
          _errorMessage = 'Completa la cantidad (> 1) y el precio escalonado.';
        });
        return;
      }
      if (effectiveTiers.any((t) => t.minQuantity == minQty)) {
        setState(() {
          _errorMessage =
              'No puede haber dos precios para el mismo rango de cantidad.';
        });
        return;
      }
      effectiveTiers.add(
        _EditableTier(
          id: 'rule-${DateTime.now().microsecondsSinceEpoch}-$minQty',
          minQuantity: minQty,
          unitPrice: unitPrice,
        ),
      );
      effectiveTiers.sort((a, b) => a.minQuantity.compareTo(b.minQuantity));
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    final priceRules = effectiveTiers
        .map(
          (tier) => PriceRule(
            id: tier.id,
            productId: _productId,
            minQuantity: tier.minQuantity,
            unitPrice: tier.unitPrice,
          ),
        )
        .toList();

    final product = Product(
      id: _productId,
      storeId: widget.storeId,
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      basePrice: basePrice,
      isAvailable: _isAvailable,
      imageUrl: _imageController.text.trim().isEmpty
          ? null
          : _imageController.text.trim(),
      isReturnableContainer: _isReturnable,
      containerDepositPrice: deposit,
      quantityTiers: const [],
      priceRules: priceRules,
      returnableContainer: _isReturnable
          ? ReturnableContainer(
              id:
                  widget.initialProduct?.returnableContainer?.id ??
                  (_isEditing ? 'container-$_productId' : ''),
              productId: _productId,
              isReturnable: true,
              depositPrice: deposit,
            )
          : null,
    );

    final result = await _saveProduct(product);
    if (!mounted) return;
    setState(() => _saving = false);

    result.fold(
      onSuccess: (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isEditing ? 'Cambios guardados' : 'Producto creado'),
          ),
        );
        Navigator.pop(context, true);
      },
      onFailure: (failure) {
        if (failure is PartialProductSaveFailure) {
          setState(() {
            _productId = failure.createdProduct.id;
            _persistedInServer = true;
            _errorMessage = failure.message;
          });
          return;
        }
        setState(() => _errorMessage = failure.message);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _imageController.text.trim();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: BdTopBar(
        eyebrow: 'STORE-03 · BEBIDAS DELIVERY',
        title: _isEditing ? 'Editar producto' : 'Nuevo producto',
        extraActions: const [ChatInboxButton()],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenMargin,
            AppSpacing.md,
            AppSpacing.screenMargin,
            AppSpacing.md,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: BdPrimaryButton(
                key: const Key('product-editor-save-button'),
                label: _isEditing ? 'Guardar cambios' : 'Guardar producto',
                icon: Icons.check_outlined,
                isLoading: _saving,
                onPressed: _save,
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    BdFeedbackBanner(
                      message: _errorMessage!,
                      tone: BdFeedbackTone.error,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 60,
                              height: 60,
                              decoration: BoxDecoration(
                                color: AppColors.primarySoft,
                                borderRadius: AppRadius.fieldBorder,
                              ),
                              clipBehavior: Clip.antiAlias,
                              alignment: Alignment.center,
                              child: imageUrl.isEmpty
                                  ? const Icon(
                                      Icons.local_drink_outlined,
                                      size: AppSizes.iconMd + 4,
                                      color: AppColors.primary,
                                    )
                                  : Image.network(
                                      imageUrl,
                                      width: 60,
                                      height: 60,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stack) =>
                                          const Icon(
                                            Icons.local_drink_outlined,
                                            size: AppSizes.iconMd + 4,
                                            color: AppColors.primary,
                                          ),
                                    ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Imagen del producto',
                                    style: AppTypography.bodySemibold,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'URL pública opcional · vista frontal',
                                    style: AppTypography.helper,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdTextField(
                          controller: _imageController,
                          label: 'URL de imagen (opcional)',
                          hintText: 'https://...',
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BdTextField(
                          fieldKey: const Key('product-editor-name-field'),
                          controller: _nameController,
                          label: 'Nombre',
                          hintText: 'Ej. Coca-Cola retornable 2 L',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdTextField(
                          fieldKey: const Key(
                            'product-editor-description-field',
                          ),
                          controller: _descriptionController,
                          label: 'Descripción',
                          hintText:
                              'Presentación, envase y detalles del producto',
                          maxLines: 3,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final priceField = BdTextField(
                              fieldKey: const Key('product-editor-price-field'),
                              controller: _priceController,
                              label: 'Precio base (USD)',
                              hintText: '2.80',
                              prefixText: '\$ ',
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            );
                            final availabilityField = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Disponibilidad',
                                  style: AppTypography.label.copyWith(
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs + 2),
                                DropdownButtonFormField<bool>(
                                  key: const Key(
                                    'product-editor-availability-dropdown',
                                  ),
                                  isExpanded: true,
                                  initialValue: _isAvailable,
                                  decoration: const InputDecoration(),
                                  items: const [
                                    DropdownMenuItem(
                                      value: true,
                                      child: Text('Disponible'),
                                    ),
                                    DropdownMenuItem(
                                      value: false,
                                      child: Text('Sin stock'),
                                    ),
                                  ],
                                  onChanged: (value) {
                                    if (value != null) {
                                      setState(() => _isAvailable = value);
                                    }
                                  },
                                ),
                              ],
                            );

                            if (constraints.maxWidth < 360) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  priceField,
                                  const SizedBox(height: AppSpacing.md),
                                  availabilityField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: priceField),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(child: availabilityField),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile.adaptive(
                          key: const Key('product-editor-returnable-switch'),
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: AppColors.primary,
                          title: Text(
                            'Envase retornable habilitado',
                            style: AppTypography.bodySemibold,
                          ),
                          subtitle: Text(
                            'Cobra un depósito reembolsable por unidad retornable (RN05)',
                            style: AppTypography.helper,
                          ),
                          value: _isReturnable,
                          onChanged: (value) =>
                              setState(() => _isReturnable = value),
                        ),
                        if (_isReturnable) ...[
                          const SizedBox(height: AppSpacing.sm),
                          BdTextField(
                            fieldKey: const Key('product-editor-deposit-field'),
                            controller: _depositController,
                            label: 'Depósito por unidad (USD)',
                            hintText: '0.50',
                            prefixText: '\$ ',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        const BdFeedbackBanner(
                          tone: BdFeedbackTone.info,
                          message: 'El depósito se muestra separado. Guardar no altera precios históricos ni pedidos confirmados.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Precios por volumen (RN04)',
                          style: AppTypography.subtitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Opcional: ofrece menor precio unitario a partir de cierta cantidad.',
                          style: AppTypography.helper,
                        ),
                        if (_tiers.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.md),
                          for (final tier in _tiers)
                            Container(
                              margin: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: AppSpacing.sm,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: AppRadius.fieldBorder,
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Desde ${tier.minQuantity} u. · \$${tier.unitPrice.toStringAsFixed(2)} USD c/u',
                                      style: AppTypography.bodySemibold,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Quitar rango',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: AppSizes.iconSm,
                                      color: AppColors.error,
                                    ),
                                    onPressed: () =>
                                        setState(() => _tiers.remove(tier)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final qtyField = BdTextField(
                              fieldKey: const Key(
                                'product-editor-tier-qty-field',
                              ),
                              controller: _tierQuantityController,
                              label: 'Cantidad mínima',
                              hintText: '6',
                              keyboardType: TextInputType.number,
                            );
                            final tierPriceField = BdTextField(
                              fieldKey: const Key(
                                'product-editor-tier-price-field',
                              ),
                              controller: _tierPriceController,
                              label: 'Precio unitario (USD)',
                              hintText: '2.40',
                              prefixText: '\$ ',
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            );
                            if (constraints.maxWidth < 360) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  qtyField,
                                  const SizedBox(height: AppSpacing.md),
                                  tierPriceField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: qtyField),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(child: tierPriceField),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        BdSecondaryButton(
                          key: const Key('product-editor-add-tier-button'),
                          label: 'Agregar rango',
                          icon: Icons.add,
                          onPressed: _addTier,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Editar o guardar solo cambia el catálogo. Nunca recalcula pedidos históricos.',
                    style: AppTypography.helper,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditableTier {
  final String id;
  final int minQuantity;
  final double unitPrice;

  const _EditableTier({
    required this.id,
    required this.minQuantity,
    required this.unitPrice,
  });
}
