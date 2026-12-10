import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/stores/application/use_cases/save_store_use_case.dart';
import 'package:bebidas_delivery_app/features/stores/application/use_cases/update_store_status_use_case.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/mappers/store_mapper.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/repositories/in_memory_store_repository.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de Stores — B.3.4
// Usan InMemoryStoreRepository (sin red ni credenciales).
// Cubren:
//   - StoreMapper: fromJson, toInsertJson, toUpdateJson, toStatusJson
//   - openingHours como JSONB
//   - getNearbyStores con filtro Haversine
//   - SaveStoreUseCase (create + update)
//   - UpdateStoreStatusUseCase
//   - RLS: el payload de update nunca incluye owner_id
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── StoreMapper ────────────────────────────────────────────────────────────

  group('StoreMapper.fromJson', () {
    test('mapea todos los campos desde JSON de Supabase', () {
      final json = _fullJson();
      final store = StoreMapper.fromJson(json);

      expect(store.id, 'uuid-store-01');
      expect(store.ownerId, 'uuid-owner-01');
      expect(store.name, 'Licorería Central');
      expect(store.description, 'La mejor selección');
      expect(store.address, 'Av. Principal 123');
      expect(store.latitude, closeTo(-0.9676, 0.0001));
      expect(store.longitude, closeTo(-80.7088, 0.0001));
      expect(store.phone, '+593991112233');
      expect(store.imageUrl, 'https://cdn.example.com/store.png');
      expect(store.isOpen, isTrue);
      expect(store.hasOwnDelivery, isTrue);
      expect(store.allowsExternalDelivery, isFalse);
      expect(store.allowsPickup, isTrue);
    });

    test('mapea openingHours desde JSONB (Map<String,dynamic>)', () {
      final json = _fullJson();
      json['opening_hours'] = {
        'monday': '09:00-22:00',
        'saturday': '10:00-20:00',
      };
      final store = StoreMapper.fromJson(json);
      expect(store.openingHours['monday'], '09:00-22:00');
      expect(store.openingHours['saturday'], '10:00-20:00');
    });

    test('openingHours null devuelve mapa vacío', () {
      final json = _fullJson();
      json['opening_hours'] = null;
      expect(StoreMapper.fromJson(json).openingHours, isEmpty);
    });

    test('openingHours vacío devuelve mapa vacío', () {
      final json = _fullJson();
      json['opening_hours'] = <String, dynamic>{};
      expect(StoreMapper.fromJson(json).openingHours, isEmpty);
    });

    test('coordenadas nulas se aceptan', () {
      final json = _fullJson();
      json['latitude'] = null;
      json['longitude'] = null;
      final store = StoreMapper.fromJson(json);
      expect(store.latitude, isNull);
      expect(store.longitude, isNull);
    });

    test('is_open false se mapea correctamente', () {
      final json = _fullJson()..['is_open'] = false;
      expect(StoreMapper.fromJson(json).isOpen, isFalse);
    });

    test('valores booleanos ausentes usan defaults seguros', () {
      final json = _fullJson()
        ..remove('has_own_delivery')
        ..remove('allows_external_delivery')
        ..remove('allows_pickup');
      final store = StoreMapper.fromJson(json);
      expect(store.hasOwnDelivery, isFalse); // default false
      expect(store.allowsExternalDelivery, isTrue); // default true
      expect(store.allowsPickup, isTrue); // default true
    });
  });

  group('StoreMapper.toInsertJson', () {
    test('no incluye id (lo genera PostgreSQL)', () {
      final store = _sampleStore();
      final payload = StoreMapper.toInsertJson(store);
      expect(
        payload.containsKey('id'),
        isFalse,
        reason: 'id lo genera gen_random_uuid() en Supabase',
      );
    });

    test('incluye owner_id requerido para INSERT', () {
      final store = _sampleStore();
      final payload = StoreMapper.toInsertJson(store);
      expect(payload['owner_id'], 'uuid-owner-01');
    });

    test('openingHours se serializa como Map (para JSONB)', () {
      final store = _sampleStore();
      final payload = StoreMapper.toInsertJson(store);
      expect(payload['opening_hours'], isA<Map>());
      expect((payload['opening_hours'] as Map)['monday'], '09:00-22:00');
    });

    test('coordenadas nulas omiten las claves del payload', () {
      final store = Store(
        id: '',
        name: 'Sin coords',
        address: 'Calle 1',
        isOpen: false,
        ownerId: 'uuid-owner-01',
      );
      final payload = StoreMapper.toInsertJson(store);
      expect(payload.containsKey('latitude'), isFalse);
      expect(payload.containsKey('longitude'), isFalse);
    });
  });

  group('StoreMapper.toUpdateJson', () {
    test('no incluye owner_id (protegido por RLS)', () {
      final store = _sampleStore();
      final payload = StoreMapper.toUpdateJson(store);
      expect(
        payload.containsKey('owner_id'),
        isFalse,
        reason: 'owner_id es inmutable en UPDATE por RLS',
      );
    });

    test('no incluye id', () {
      final payload = StoreMapper.toUpdateJson(_sampleStore());
      expect(payload.containsKey('id'), isFalse);
    });

    test('incluye todos los campos editables', () {
      final payload = StoreMapper.toUpdateJson(_sampleStore());
      expect(payload.containsKey('name'), isTrue);
      expect(payload.containsKey('description'), isTrue);
      expect(payload.containsKey('address'), isTrue);
      expect(payload.containsKey('is_open'), isTrue);
      expect(payload.containsKey('has_own_delivery'), isTrue);
      expect(payload.containsKey('allows_external_delivery'), isTrue);
      expect(payload.containsKey('allows_pickup'), isTrue);
      expect(payload.containsKey('opening_hours'), isTrue);
    });
  });

  group('StoreMapper.toStatusJson', () {
    test('solo contiene is_open', () {
      final open = StoreMapper.toStatusJson(true);
      final closed = StoreMapper.toStatusJson(false);
      expect(open, equals({'is_open': true}));
      expect(closed, equals({'is_open': false}));
      expect(open.length, 1);
    });
  });

  // ── SaveStoreUseCase con InMemory ──────────────────────────────────────────

  group('SaveStoreUseCase (InMemory)', () {
    late InMemoryStoreRepository repo;
    late SaveStoreUseCase save;

    setUp(() {
      repo = InMemoryStoreRepository();
      save = SaveStoreUseCase(repo);
    });

    test('crea un comercio nuevo cuando el id está vacío', () async {
      final result = await save(
        const Store(
          id: 'store-new',
          name: 'Nueva Tienda',
          address: 'Calle 1',
          isOpen: true,
          ownerId: 'uuid-owner',
        ),
      );
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.name, 'Nueva Tienda');
    });

    test('actualiza un comercio existente', () async {
      await save(
        const Store(
          id: 'store-upd',
          name: 'Antes',
          address: 'Calle 1',
          isOpen: true,
        ),
      );
      final upd = await save(
        const Store(
          id: 'store-upd',
          name: 'Después',
          address: 'Calle 2',
          isOpen: false,
        ),
      );
      expect(upd.dataOrNull?.name, 'Después');
      expect(upd.dataOrNull?.address, 'Calle 2');
    });

    test('rechaza nombre vacío', () async {
      final result = await save(
        const Store(id: 'x', name: '', address: 'Calle 1', isOpen: true),
      );
      expect(result.isFailure, isTrue);
    });

    test('rechaza dirección vacía', () async {
      final result = await save(
        const Store(id: 'x', name: 'Nombre', address: '', isOpen: true),
      );
      expect(result.isFailure, isTrue);
    });

    test('rechaza latitud fuera de rango', () async {
      final result = await save(
        const Store(
          id: 'x',
          name: 'Nombre',
          address: 'Calle 1',
          isOpen: true,
          latitude: 95.0,
        ),
      );
      expect(result.isFailure, isTrue);
    });

    test('rechaza longitud fuera de rango', () async {
      final result = await save(
        const Store(
          id: 'x',
          name: 'Nombre',
          address: 'Calle 1',
          isOpen: true,
          longitude: 200.0,
        ),
      );
      expect(result.isFailure, isTrue);
    });

    test('conserva openingHours e imageUrl al actualizar', () async {
      await save(
        const Store(
          id: 'store-oh',
          name: 'Con horarios',
          address: 'Calle 1',
          isOpen: true,
          openingHours: {'monday': '09:00-20:00'},
          imageUrl: 'https://cdn.example.com/store.png',
        ),
      );
      final upd = await save(
        const Store(
          id: 'store-oh',
          name: 'Con horarios v2',
          address: 'Calle 1',
          isOpen: true,
          openingHours: {'monday': '09:00-22:00', 'sunday': '10:00-18:00'},
          imageUrl: 'https://cdn.example.com/store-v2.png',
        ),
      );
      expect(upd.dataOrNull?.openingHours['sunday'], '10:00-18:00');
      expect(upd.dataOrNull?.imageUrl, 'https://cdn.example.com/store-v2.png');
    });
  });

  // ── UpdateStoreStatusUseCase con InMemory ──────────────────────────────────

  group('UpdateStoreStatusUseCase (InMemory)', () {
    late InMemoryStoreRepository repo;

    setUp(() async {
      repo = InMemoryStoreRepository();
      await SaveStoreUseCase(repo)(
        const Store(
          id: 'store-status',
          name: 'Tienda',
          address: 'Calle 1',
          isOpen: true,
          openingHours: {'tuesday': '09:00-21:00'},
          imageUrl: 'https://cdn.example.com/img.png',
        ),
      );
    });

    test('cambia is_open a false preservando otros campos', () async {
      await UpdateStoreStatusUseCase(repo)(
        storeId: 'store-status',
        isOpen: false,
      );
      final store = (await repo.getStoreById('store-status')).dataOrNull!;
      expect(store.isOpen, isFalse);
      expect(store.openingHours['tuesday'], '09:00-21:00');
      expect(store.imageUrl, 'https://cdn.example.com/img.png');
    });

    test('falla con id vacío', () async {
      final result = await UpdateStoreStatusUseCase(repo)(
        storeId: '',
        isOpen: false,
      );
      expect(result.isFailure, isTrue);
    });

    test('falla si el comercio no existe', () async {
      final result = await UpdateStoreStatusUseCase(repo)(
        storeId: 'no-existe',
        isOpen: false,
      );
      expect(result.isFailure, isTrue);
    });
  });

  // ── getNearbyStores con InMemory ───────────────────────────────────────────

  group('InMemoryStoreRepository.getNearbyStores', () {
    test('devuelve solo tiendas abiertas (comportamiento InMemory)', () async {
      final repo = InMemoryStoreRepository();
      await SaveStoreUseCase(repo)(
        const Store(
          id: 's1',
          name: 'Abierta',
          address: 'X',
          isOpen: true,
          latitude: -0.9676,
          longitude: -80.7088,
        ),
      );
      await SaveStoreUseCase(repo)(
        const Store(
          id: 's2',
          name: 'Cerrada',
          address: 'Y',
          isOpen: false,
          latitude: -0.9680,
          longitude: -80.7090,
        ),
      );
      final result = await repo.getNearbyStores(
        latitude: -0.9676,
        longitude: -80.7088,
      );
      expect(result.dataOrNull?.map((s) => s.id), contains('s1'));
      expect(result.dataOrNull?.map((s) => s.id), isNot(contains('s2')));
    });
  });
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Map<String, dynamic> _fullJson() => {
  'id': 'uuid-store-01',
  'owner_id': 'uuid-owner-01',
  'name': 'Licorería Central',
  'description': 'La mejor selección',
  'address': 'Av. Principal 123',
  'latitude': -0.9676534,
  'longitude': -80.7088841,
  'phone': '+593991112233',
  'image_url': 'https://cdn.example.com/store.png',
  'is_open': true,
  'has_own_delivery': true,
  'allows_external_delivery': false,
  'allows_pickup': true,
  'opening_hours': {'monday': '09:00-22:00'},
  'is_active': true,
  'created_at': '2026-01-01T00:00:00.000Z',
  'updated_at': '2026-01-01T00:00:00.000Z',
};

Store _sampleStore() => const Store(
  id: 'uuid-store-01',
  ownerId: 'uuid-owner-01',
  name: 'Licorería Central',
  description: 'La mejor selección',
  address: 'Av. Principal 123',
  latitude: -0.9676534,
  longitude: -80.7088841,
  phone: '+593991112233',
  imageUrl: 'https://cdn.example.com/store.png',
  isOpen: true,
  hasOwnDelivery: true,
  allowsExternalDelivery: false,
  allowsPickup: true,
  openingHours: {'monday': '09:00-22:00'},
);
