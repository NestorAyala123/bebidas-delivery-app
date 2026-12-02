import '../../../pricing/domain/entities/quantity_pricing_tier.dart';
import '../../../products/domain/entities/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../domain/entities/store.dart';
import '../../domain/repositories/store_repository.dart';

/// Carga un catálogo inicial de demostración en repositorios en memoria vacíos
/// cuando el cliente lo solicita explícitamente desde la UI.
Future<void> seedClientDemoStoresIfEmpty({
  required StoreRepository storeRepository,
  required ProductRepository productRepository,
}) async {
  final existing = await storeRepository.getStores();
  final stores = existing.dataOrNull ?? const <Store>[];
  if (stores.isNotEmpty) return;

  const demoStores = <Store>[
    Store(
      id: 'store-001',
      ownerId: 'owner-store-001',
      name: 'Licorera El Barril',
      description:
          'Vinos, cervezas retornables bien frías y bebidas para eventos.',
      address: 'Av. Flavio Reyes y Calle 24, Manta',
      phone: '+593 99 223 3445',
      isOpen: true,
      hasOwnDelivery: true,
      allowsExternalDelivery: true,
      allowsPickup: true,
      openingHours: {'monday': '10:00 - 02:00'},
    ),
    Store(
      id: 'store-002',
      ownerId: 'owner-store-002',
      name: 'Distribuidora La Copa',
      description: 'Venta por unidad y por volumen con envases retornables.',
      address: 'Calle 13 y Av. 24, Barrio Córdova',
      phone: '+593 98 765 4321',
      isOpen: true,
      hasOwnDelivery: false,
      allowsExternalDelivery: true,
      allowsPickup: true,
      openingHours: {'monday': '09:00 - 23:00'},
    ),
    Store(
      id: 'store-003',
      ownerId: 'owner-store-003',
      name: 'Mini Market Central',
      description: 'Hielo, aguas minerales, gaseosas y combos rápidos.',
      address: 'Av. 4 de Noviembre y Calle 114',
      phone: '+593 99 112 2334',
      isOpen: false,
      hasOwnDelivery: false,
      allowsExternalDelivery: true,
      allowsPickup: true,
      openingHours: {'monday': '08:00 - 22:00'},
    ),
  ];

  const demoProducts = <Product>[
    Product(
      id: 'prod-club-330',
      storeId: 'store-001',
      name: 'Cerveza Club Premium 330 ml (Retornable)',
      description: 'Botella de vidrio retornable bien fría. Aplica descuento por volumen desde 6 y 12 unidades.',
      basePrice: 3.00,
      isAvailable: true,
      isReturnableContainer: true,
      containerDepositPrice: 0.50,
      quantityTiers: [
        QuantityPricingTier(minQuantity: 6, unitPrice: 2.40),
        QuantityPricingTier(minQuantity: 12, unitPrice: 2.10),
      ],
    ),
    Product(
      id: 'prod-agua-500',
      storeId: 'store-001',
      name: 'Agua con Gas Manantial 500 ml',
      description: 'Botella individual sin envase retornable.',
      basePrice: 1.00,
      isAvailable: true,
      isReturnableContainer: false,
    ),
    Product(
      id: 'prod-cola-2l',
      storeId: 'store-001',
      name: 'Gaseosa Cola Retornable 2 L',
      description:
          'Ideal para compartir, con depósito reembolsable por envase.',
      basePrice: 2.80,
      isAvailable: true,
      isReturnableContainer: true,
      containerDepositPrice: 0.50,
      quantityTiers: [QuantityPricingTier(minQuantity: 4, unitPrice: 2.50)],
    ),
    Product(
      id: 'prod-artesanal-pack',
      storeId: 'store-002',
      name: 'Cerveza Artesanal Rubia 355 ml',
      description: 'Cerveza artesanal local con descuento desde 6 unidades.',
      basePrice: 3.50,
      isAvailable: true,
      isReturnableContainer: false,
      quantityTiers: [QuantityPricingTier(minQuantity: 6, unitPrice: 2.95)],
    ),
    Product(
      id: 'prod-hielo-2kg',
      storeId: 'store-002',
      name: 'Hielo en Cubos 2 kg',
      description: 'Bolsa sellada de hielo purificado.',
      basePrice: 1.80,
      isAvailable: true,
      isReturnableContainer: false,
    ),
    Product(
      id: 'prod-pilsener-1l',
      storeId: 'store-003',
      name: 'Cerveza Pilsener 1 L (Retornable)',
      description: 'Botella familiar retornable.',
      basePrice: 3.20,
      isAvailable: false,
      isReturnableContainer: true,
      containerDepositPrice: 0.60,
    ),
  ];

  for (final store in demoStores) {
    await storeRepository.createStore(store);
  }
  for (final product in demoProducts) {
    await productRepository.createProduct(product);
  }
}
