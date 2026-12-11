import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/current_identity.dart';
import 'package:bebidas_delivery_app/features/location/domain/entities/geo_coordinates.dart';
import 'package:bebidas_delivery_app/features/location/domain/entities/location_fix.dart';
import 'package:bebidas_delivery_app/features/location/domain/entities/nearby_store.dart';
import 'package:bebidas_delivery_app/features/location/domain/repositories/location_repository.dart';
import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_ubicacion_actual_use_case.dart';
import 'package:bebidas_delivery_app/features/stores/application/use_cases/save_store_use_case.dart';
import 'package:bebidas_delivery_app/features/stores/application/use_cases/update_store_location_use_case.dart';
import 'package:bebidas_delivery_app/features/stores/domain/entities/store.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/mappers/store_mapper.dart';
import 'package:bebidas_delivery_app/features/stores/infrastructure/repositories/in_memory_store_repository.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/pages/store_config_page.dart';

class _FakeLocationRepository implements LocationRepository {
  Result<LocationFix, Failure> nextFix;
  int calls = 0;

  _FakeLocationRepository(this.nextFix);

  @override
  Future<bool> checkAndRequestPermission() async => nextFix.isSuccess;

  @override
  Future<Result<LocationFix, Failure>> getCurrentFix() async {
    calls++;
    return nextFix;
  }

  @override
  Future<Result<GeoCoordinates, Failure>> getCurrentPosition() async {
    calls++;
    return nextFix.fold(
      onSuccess: (fix) => Success(fix.coordinates),
      onFailure: (failure) => FailureResult(failure),
    );
  }

  @override
  Future<Result<List<NearbyStore>, Failure>> getNearbyStores({
    required GeoCoordinates origin,
    double radiusKm = 5.0,
  }) async => const Success([]);
}

void main() {
  const ownerId = 'owner-uuid-1';
  const otherOwnerId = 'owner-uuid-2';

  const ownedStore = Store(
    id: 'store-uuid-1',
    ownerId: ownerId,
    name: 'Licorera Central',
    address: 'Av. Principal 100',
    latitude: -0.95,
    longitude: -80.70,
    isOpen: true,
  );

  const otherStore = Store(
    id: 'store-uuid-2',
    ownerId: otherOwnerId,
    name: 'Licorera Vecina',
    address: 'Calle 50',
    latitude: -0.96,
    longitude: -80.71,
    isOpen: true,
  );

  group('StoreMapper.toLocationJson', () {
    test('serializa únicamente latitude y longitude', () {
      final json = StoreMapper.toLocationJson(
        latitude: -0.967653,
        longitude: -80.708884,
      );
      expect(json, equals({'latitude': -0.967653, 'longitude': -80.708884}));
    });
  });

  group('UpdateStoreLocationUseCase', () {
    late InMemoryStoreRepository repo;
    late UpdateStoreLocationUseCase useCase;

    setUp(() async {
      repo = InMemoryStoreRepository();
      await repo.createStore(ownedStore);
      await repo.createStore(otherStore);
      useCase = UpdateStoreLocationUseCase(repo);
    });

    test('actualiza coordenadas cuando el usuario es propietario', () async {
      final result = await useCase(
        storeId: ownedStore.id,
        authenticatedUserId: ownerId,
        latitude: -0.971234,
        longitude: -80.712345,
      );

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull!.latitude, -0.971234);
      expect(result.dataOrNull!.longitude, -80.712345);

      final persisted = (await repo.getStoreById(ownedStore.id)).dataOrNull!;
      expect(persisted.latitude, -0.971234);
      expect(persisted.longitude, -80.712345);
    });

    test('rechaza modificar la ubicación de otro comercio', () async {
      final result = await useCase(
        storeId: otherStore.id,
        authenticatedUserId: ownerId,
        latitude: -1.0,
        longitude: -80.5,
      );

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<UnauthorizedFailure>());

      final unchanged = (await repo.getStoreById(otherStore.id)).dataOrNull!;
      expect(unchanged.latitude, -0.96);
      expect(unchanged.longitude, -80.71);
    });

    test('rechaza coordenadas fuera de rango o no finitas', () async {
      final badLat = await useCase(
        storeId: ownedStore.id,
        authenticatedUserId: ownerId,
        latitude: 95.0,
        longitude: -80.7,
      );
      final badLng = await useCase(
        storeId: ownedStore.id,
        authenticatedUserId: ownerId,
        latitude: -0.9,
        longitude: double.nan,
      );

      expect(badLat.failureOrNull, isA<ValidationFailure>());
      expect(badLng.failureOrNull, isA<ValidationFailure>());
    });
  });

  group('StoreConfigPage — botón de ubicación GPS', () {
    setUp(() {
      sl.reset();
    });

    testWidgets(
      'obtiene GPS, guarda coordenadas y muestra confirmación de éxito',
      (tester) async {
        final storeRepo = InMemoryStoreRepository();
        final store = ownedStore.copyWithForTest(ownerId: 'current-user');
        await storeRepo.createStore(store);
        final locationRepo = _FakeLocationRepository(
          const Success(
            LocationFix(
              coordinates: GeoCoordinates(
                latitude: -0.975432,
                longitude: -80.716543,
              ),
              accuracyMeters: 12,
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StoreConfigPage(
              initialStore: store,
              storeRepository: storeRepo,
              saveStoreUseCase: SaveStoreUseCase(storeRepo),
              locationRepository: locationRepo,
              updateStoreLocationUseCase: UpdateStoreLocationUseCase(storeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gpsButton = find.byKey(const Key('store-config-gps-button'));
        await tester.ensureVisible(gpsButton);
        await tester.tap(gpsButton);
        await tester.pumpAndSettle();

        expect(locationRepo.calls, 1);
        expect(
          find.byKey(const Key('store-config-gps-success')),
          findsOneWidget,
        );
        expect(find.textContaining('-0.975432'), findsOneWidget);
        expect(find.textContaining('-80.716543'), findsOneWidget);
      },
    );

    testWidgets(
      'muestra error cuando se deniegan permisos y permite reintentar',
      (tester) async {
        final storeRepo = InMemoryStoreRepository();
        final store = ownedStore.copyWithForTest(ownerId: 'current-user');
        await storeRepo.createStore(store);

        final locationRepo = _FakeLocationRepository(
          const FailureResult(
            PermissionFailure('El permiso de ubicación fue denegado.'),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StoreConfigPage(
              initialStore: store,
              storeRepository: storeRepo,
              saveStoreUseCase: SaveStoreUseCase(storeRepo),
              locationRepository: locationRepo,
              updateStoreLocationUseCase: UpdateStoreLocationUseCase(storeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gpsButton = find.byKey(const Key('store-config-gps-button'));
        await tester.ensureVisible(gpsButton);
        await tester.tap(gpsButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('store-config-gps-error')), findsOneWidget);
        expect(
          find.textContaining('permiso de ubicación fue denegado'),
          findsOneWidget,
        );

        // Simulamos que el usuario concede permiso y pulsa Reintentar.
        locationRepo.nextFix = const Success(
          LocationFix(
            coordinates: GeoCoordinates(
              latitude: -0.980001,
              longitude: -80.720002,
            ),
            accuracyMeters: 8,
          ),
        );

        final retryButton = find.byKey(
          const Key('store-config-gps-retry-button'),
        );
        await tester.ensureVisible(retryButton);
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(locationRepo.calls, 2);
        expect(
          find.byKey(const Key('store-config-gps-success')),
          findsOneWidget,
        );
        expect(find.textContaining('-0.980001'), findsOneWidget);
      },
    );

    testWidgets(
      'impide actualizar la ubicación si el usuario no es propietario',
      (tester) async {
        final storeRepo = InMemoryStoreRepository();
        await storeRepo.createStore(otherStore);

        final locationRepo = _FakeLocationRepository(
          const Success(
            LocationFix(
              coordinates: GeoCoordinates(
                latitude: -0.999999,
                longitude: -80.799999,
              ),
              accuracyMeters: 5,
            ),
          ),
        );

        expect(currentIdentity(), isNull);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: StoreConfigPage(
              initialStore: otherStore,
              storeRepository: storeRepo,
              saveStoreUseCase: SaveStoreUseCase(storeRepo),
              locationRepository: locationRepo,
              updateStoreLocationUseCase: UpdateStoreLocationUseCase(storeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gpsButton = find.byKey(const Key('store-config-gps-button'));
        await tester.ensureVisible(gpsButton);
        await tester.tap(gpsButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('store-config-gps-error')), findsOneWidget);
        expect(find.textContaining('No tienes permiso'), findsOneWidget);

        final unchanged = (await storeRepo.getStoreById(otherStore.id))
            .dataOrNull!;
        expect(unchanged.latitude, -0.96);
        expect(unchanged.longitude, -80.71);
      },
    );
  });
}

extension on Store {
  Store copyWithForTest({String? ownerId}) => Store(
    id: id,
    ownerId: ownerId ?? this.ownerId,
    name: name,
    description: description,
    address: address,
    latitude: latitude,
    longitude: longitude,
    openingHours: openingHours,
    phone: phone,
    imageUrl: imageUrl,
    isOpen: isOpen,
    hasOwnDelivery: hasOwnDelivery,
    allowsExternalDelivery: allowsExternalDelivery,
    allowsPickup: allowsPickup,
  );
}
