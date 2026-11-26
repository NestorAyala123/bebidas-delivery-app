import 'dart:async';

import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_ubicacion_actual_use_case.dart';
import 'package:bebidas_delivery_app/features/location/infrastructure/repositories/geolocator_location_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';

/// Doble de la plataforma de geolocalización para probar la traducción de
/// permisos y errores del plugin real sin depender de un dispositivo.
class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission? requestResult;
  Position? position;
  Object? error;
  int requestCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCalls++;
    if (requestResult != null) {
      permission = requestResult!;
    }
    return permission;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    if (error != null) {
      throw error!;
    }
    return position ?? _defaultPosition;
  }
}

Position get _defaultPosition => Position(
  latitude: -0.9676534,
  longitude: -80.7088841,
  timestamp: DateTime(2026, 1, 1),
  accuracy: 18,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  late GeolocatorPlatform originalPlatform;
  late _FakeGeolocatorPlatform fakePlatform;
  late GeolocatorLocationRepository repository;

  setUp(() {
    originalPlatform = GeolocatorPlatform.instance;
    fakePlatform = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fakePlatform;
    repository = GeolocatorLocationRepository();
  });

  tearDown(() {
    GeolocatorPlatform.instance = originalPlatform;
  });

  group('GeolocatorLocationRepository — permisos GPS', () {
    test('devuelve coordenadas cuando el permiso está concedido', () async {
      final result = await repository.getCurrentPosition();

      expect(result.dataOrNull, isNotNull);
      expect(result.dataOrNull!.latitude, closeTo(-0.9676534, 0.000001));
      expect(result.dataOrNull!.longitude, closeTo(-80.7088841, 0.000001));
    });

    test('solicita permiso y devuelve PermissionFailure si se deniega', () async {
      fakePlatform.permission = LocationPermission.denied;
      fakePlatform.requestResult = LocationPermission.denied;

      final result = await repository.getCurrentPosition();

      expect(result.failureOrNull, isA<PermissionFailure>());
      expect(result.failureOrNull!.message, contains('denegado'));
      expect(fakePlatform.requestCalls, equals(1));
    });

    test('detecta denegación permanente sin volver a preguntar', () async {
      fakePlatform.permission = LocationPermission.deniedForever;

      final result = await repository.getCurrentPosition();

      expect(result.failureOrNull, isA<PermissionPermanentlyDeniedFailure>());
      expect(result.failureOrNull!.message, contains('permanentemente'));
      expect(fakePlatform.requestCalls, equals(0));
    });

    test('informa GPS apagado antes de solicitar permisos', () async {
      fakePlatform.serviceEnabled = false;

      final result = await repository.getCurrentPosition();

      expect(result.failureOrNull, isA<LocationUnavailableFailure>());
      expect(result.failureOrNull!.message, contains('desactivado'));
    });

    test('traduce TimeoutException a LocationTimeoutFailure', () async {
      fakePlatform.error = TimeoutException('sin respuesta');

      final result = await repository.getCurrentPosition();

      expect(result.failureOrNull, isA<LocationTimeoutFailure>());
      expect(result.failureOrNull!.message, contains('no respondió'));
    });

    test('traduce LocationServiceDisabledException del plugin', () async {
      fakePlatform.error = const LocationServiceDisabledException();

      final result = await repository.getCurrentPosition();

      expect(result.failureOrNull, isA<LocationUnavailableFailure>());
      expect(result.failureOrNull!.message, contains('desactivado'));
    });

    test('getCurrentFix conserva el margen de precisión reportado', () async {
      final result = await repository.getCurrentFix();

      expect(result.dataOrNull, isNotNull);
      expect(result.dataOrNull!.accuracyMeters, equals(18));
      expect(result.dataOrNull!.isApproximate, isFalse);
    });

    test('checkAndRequestPermission devuelve true al conceder el permiso', () async {
      fakePlatform.permission = LocationPermission.denied;
      fakePlatform.requestResult = LocationPermission.whileInUse;

      final granted = await repository.checkAndRequestPermission();

      expect(granted, isTrue);
      expect(fakePlatform.requestCalls, equals(1));
    });

    test('checkAndRequestPermission devuelve false con GPS apagado', () async {
      fakePlatform.serviceEnabled = false;

      final granted = await repository.checkAndRequestPermission();

      expect(granted, isFalse);
    });
  });
}
