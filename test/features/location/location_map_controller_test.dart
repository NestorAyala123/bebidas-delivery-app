import 'package:flutter_test/flutter_test.dart';
import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_comercios_cercanos_use_case.dart';
import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_ubicacion_actual_use_case.dart';
import 'package:bebidas_delivery_app/features/location/infrastructure/repositories/mock_location_repository.dart';
import 'package:bebidas_delivery_app/features/location/presentation/controllers/location_map_controller.dart';

void main() {
  late MockLocationRepository repository;
  late ObtenerUbicacionActualUseCase ubicacionUseCase;
  late ObtenerComerciosCercanosUseCase comerciosUseCase;
  late LocationMapController controller;

  setUp(() {
    repository = MockLocationRepository();
    ubicacionUseCase = ObtenerUbicacionActualUseCase(repository);
    comerciosUseCase = ObtenerComerciosCercanosUseCase(repository);
    controller = LocationMapController(
      obtenerUbicacionActualUseCase: ubicacionUseCase,
      obtenerComerciosCercanosUseCase: comerciosUseCase,
    );
  });

  group('LocationMapController Tests', () {
    test('loadCurrentLocation asigna estado de éxito y comercios cuando se concede permiso', () async {
      repository.shouldGrantPermission = true;
      repository.isServiceEnabled = true;

      await controller.loadCurrentLocation();

      expect(controller.status, equals(LocationStatus.success));
      expect(controller.userPosition, isNotNull);
      expect(controller.nearbyStores, isNotEmpty);
      expect(controller.errorMessage, isNull);
    });

    test('loadCurrentLocation asigna estado permissionDenied y mensaje cuando el permiso es denegado', () async {
      repository.shouldGrantPermission = false;

      await controller.loadCurrentLocation();

      expect(controller.status, equals(LocationStatus.permissionDenied));
      expect(controller.isPermissionDenied, isTrue);
      expect(controller.errorMessage, contains('denegado'));
    });

    test(
      'useSimulatedLocation activa modo simulado con coordenadas válidas',
      () async {
        await controller.useSimulatedLocation();

        expect(controller.status, equals(LocationStatus.success));
        expect(controller.isSimulatedMode, isTrue);
        expect(controller.userPosition, isNotNull);
        expect(controller.nearbyStores, isNotEmpty);
      },
    );

    test('simulatePermissionDenied fuerza el estado permissionDenied para demostración', () {
      controller.simulatePermissionDenied();

      expect(controller.status, equals(LocationStatus.permissionDenied));
      expect(controller.errorMessage, isNotNull);
      expect(controller.nearbyStores, isEmpty);
    });

    test(
      'loadCurrentLocation detecta permiso denegado permanentemente',
      () async {
        repository.isPermanentlyDenied = true;

        await controller.loadCurrentLocation();

        expect(
          controller.status,
          equals(LocationStatus.permissionPermanentlyDenied),
        );
        expect(controller.isPermissionPermanentlyDenied, isTrue);
        expect(controller.errorMessage, contains('permanentemente'));
      },
    );

    test('loadCurrentLocation detecta timeout o falta de señal GPS', () async {
      repository.isTimeout = true;

      await controller.loadCurrentLocation();

      expect(controller.status, equals(LocationStatus.timeout));
      expect(controller.isTimeout, isTrue);
      expect(controller.errorMessage, contains('GPS'));
    });

    test(
      'useManualLocation activa fallback con dirección y comercios',
      () async {
        await controller.useManualLocation('Av. Flavio Reyes, Manta');

        expect(controller.status, equals(LocationStatus.success));
        expect(controller.manualAddress, equals('Av. Flavio Reyes, Manta'));
        expect(controller.nearbyStores, isNotEmpty);
      },
    );

    test('useManualLocation ignora una dirección vacía', () async {
      await controller.useManualLocation('   ');

      expect(controller.status, equals(LocationStatus.initial));
      expect(controller.manualAddress, isNull);
      expect(controller.nearbyStores, isEmpty);
    });

    test('loadCurrentLocation detecta el GPS apagado', () async {
      repository.isServiceEnabled = false;

      await controller.loadCurrentLocation();

      expect(controller.status, equals(LocationStatus.serviceDisabled));
      expect(controller.isServiceDisabled, isTrue);
      expect(controller.errorMessage, contains('desactivado'));
    });

    test('simulateServiceDisabled limpia la ubicación y los comercios', () {
      controller.simulateServiceDisabled();

      expect(controller.status, equals(LocationStatus.serviceDisabled));
      expect(controller.userPosition, isNull);
      expect(controller.nearbyStores, isEmpty);
    });

    test('simulatePermissionPermanentlyDenied expone la bandera correcta', () {
      controller.simulatePermissionPermanentlyDenied();

      expect(
        controller.status,
        equals(LocationStatus.permissionPermanentlyDenied),
      );
      expect(controller.isPermissionPermanentlyDenied, isTrue);
      expect(controller.isPermissionDenied, isTrue);
    });

    test('retryPermission recupera la ubicación cuando el usuario concede el permiso', () async {
      repository.shouldGrantPermission = false;
      await controller.loadCurrentLocation();
      expect(controller.status, equals(LocationStatus.permissionDenied));

      repository.shouldGrantPermission = true;
      await controller.retryPermission();

      expect(controller.status, equals(LocationStatus.success));
      expect(controller.userPosition, isNotNull);
      expect(controller.errorMessage, isNull);
    });

    test('updateSearchRadius filtra los comercios por radio', () async {
      await controller.useSimulatedLocation();
      final total = controller.nearbyStores.length;

      await controller.updateSearchRadius(0.5);

      expect(controller.searchRadiusKm, equals(0.5));
      expect(controller.nearbyStores.length, lessThan(total));
      expect(
        controller.nearbyStores.every((store) => store.distanceKm <= 0.5),
        isTrue,
      );
    });

    test('setSearchQuery filtra por nombre, dirección o descripción', () async {
      await controller.useSimulatedLocation();

      controller.setSearchQuery('mini market');

      expect(controller.filteredStores, isNotEmpty);
      expect(
        controller.filteredStores.every(
          (store) => store.name.toLowerCase().contains('mini market'),
        ),
        isTrue,
      );

      controller.setSearchQuery('texto que no existe');
      expect(controller.filteredStores, isEmpty);
    });
  });
}
