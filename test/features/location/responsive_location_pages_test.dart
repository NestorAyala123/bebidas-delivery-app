import 'package:bebidas_delivery_app/features/location/domain/entities/delivery_destination.dart';
import 'package:bebidas_delivery_app/features/location/domain/entities/geo_coordinates.dart';
import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_comercios_cercanos_use_case.dart';
import 'package:bebidas_delivery_app/features/location/domain/usecases/obtener_ubicacion_actual_use_case.dart';
import 'package:bebidas_delivery_app/features/location/infrastructure/repositories/mock_location_repository.dart';
import 'package:bebidas_delivery_app/features/location/presentation/controllers/location_map_controller.dart';
import 'package:bebidas_delivery_app/features/location/presentation/pages/mapa_proximo_page.dart';
import 'package:bebidas_delivery_app/features/location/presentation/pages/seleccionar_destino_entrega_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Revisión de interfaz en tamaños de móvil solicitada para la Semana 6.
///
/// Se cubren los anchos lógicos más comunes (320, 360, 390 y 414 px) para
/// detectar desbordamientos de texto o filas que no caben en pantallas
/// pequeñas. Cualquier RenderFlex overflow hace fallar `takeException`.
void main() {
  const originStore = GeoCoordinates(latitude: -0.9690, longitude: -80.7100);
  const initialDestination = DeliveryDestination(
    address: 'Av. Flavio Reyes 123, Sector El Murciélago',
    reference: 'Casa esquinera blanca, portón negro frente al parque',
    coordinates: GeoCoordinates(latitude: -0.9676534, longitude: -80.7088841),
    receiverName: 'María López',
    receiverPhone: '0991234567',
  );

  const mobileSizes = <Size>[
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(414, 896),
  ];

  LocationMapController buildController({
    bool granted = true,
    bool permanentlyDenied = false,
    bool timeout = false,
    bool serviceEnabled = true,
  }) {
    final repository = MockLocationRepository(
      shouldGrantPermission: granted,
      isPermanentlyDenied: permanentlyDenied,
      isTimeout: timeout,
      isServiceEnabled: serviceEnabled,
    );
    return LocationMapController(
      obtenerUbicacionActualUseCase: ObtenerUbicacionActualUseCase(repository),
      obtenerComerciosCercanosUseCase: ObtenerComerciosCercanosUseCase(
        repository,
      ),
    );
  }

  Future<void> setSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  group('MapaProximoPage en tamaños de móvil', () {
    for (final size in mobileSizes) {
      testWidgets(
        'mapa y lista de comercios caben en ${size.width.toInt()} px',
        (tester) async {
          await setSize(tester, size);

          await tester.pumpWidget(
            MaterialApp(home: MapaProximoPage(controller: buildController())),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Comercios en tu zona'), findsOneWidget);
          expect(
            find.textContaining('Calculado por Haversine'),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('los estados de permiso caben en 320 px', (tester) async {
      await setSize(tester, const Size(320, 568));

      final cases = <String, LocationMapController>{
        'denegado': buildController(granted: false),
        'denegado permanente': buildController(permanentlyDenied: true),
        'GPS apagado': buildController(serviceEnabled: false),
        'timeout': buildController(timeout: true),
      };

      for (final entry in cases.entries) {
        await tester.pumpWidget(
          MaterialApp(home: MapaProximoPage(controller: entry.value)),
        );
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'El estado "${entry.key}" desborda en 320 px',
        );
      }
    });

    testWidgets('el detalle del comercio cabe en 320 px', (tester) async {
      await setSize(tester, const Size(320, 568));

      await tester.pumpWidget(
        MaterialApp(home: MapaProximoPage(controller: buildController())),
      );
      await tester.pumpAndSettle();

      final tile = tester.getRect(find.byType(ListTile).first);
      // Se toca la esquina superior del tile porque el FAB "Mi ubicación"
      // flota sobre la zona inferior derecha de la lista en 320 px.
      await tester.tapAt(tile.topLeft + const Offset(30, 20));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ver Catálogo de Bebidas'), findsOneWidget);
    });
  });

  group('SeleccionarDestinoEntregaPage en tamaños de móvil', () {
    for (final size in mobileSizes) {
      testWidgets('formulario y estimación caben en ${size.width.toInt()} px', (
        tester,
      ) async {
        await setSize(tester, size);

        await tester.pumpWidget(
          const MaterialApp(
            home: SeleccionarDestinoEntregaPage(
              originStoreCoordinates: originStore,
              storeName: 'Licorera El Barril',
              initialDestination: initialDestination,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Dirección de Entrega *'), findsOneWidget);
        expect(find.textContaining('Distancia:'), findsOneWidget);
        expect(find.textContaining('Tarifa ref:'), findsOneWidget);
      });
    }
  });
}
