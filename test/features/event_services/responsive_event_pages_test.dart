import 'package:bebidas_delivery_app/features/event_services/domain/entities/consulta_servicio.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/entities/event_service.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/entities/ficha_servicio.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/usecases/crear_consulta_servicio_use_case.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/usecases/obtener_consultas_servicio_use_case.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/usecases/obtener_servicios_use_case.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/usecases/publicar_ficha_use_case.dart';
import 'package:bebidas_delivery_app/features/event_services/infrastructure/repositories/in_memory_consulta_servicio_repository.dart';
import 'package:bebidas_delivery_app/features/event_services/infrastructure/repositories/in_memory_ficha_servicio_repository.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/controllers/consultas_controller.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/controllers/event_services_controller.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/detalle_ficha_page.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/listado_servicios_page.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/mis_consultas_page.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/publicar_ficha_page.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/solicitar_consulta_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Revisión de interfaz de los servicios de eventos en tamaños de móvil.
void main() {
  const ficha = FichaServicio(
    id: 'svc-001',
    providerId: 'prov-001',
    title: 'Bartender Profesional para Fiestas y Bodas',
    description:
        'Coctelería artesanal y de autor para bodas y recepciones privadas. '
        'Incluye cristalería, herramientas y dos bármanes durante cinco horas.',
    serviceType: EventServiceType.bartender,
    estimatedPrice: 150.0,
    locationLabel: 'Manta, Portoviejo y Manabí',
    contactPhone: '+593 99 111 2233',
    createdAt: '2026-10-20T10:00:00Z',
  );

  const consulta = ConsultaServicio(
    id: 'consulta-001',
    serviceId: 'svc-001',
    serviceTitle: 'DJ & Equipo de Sonido JBL',
    providerId: 'prov-003',
    customerId: 'customer-demo',
    customerName: 'David Vera',
    customerPhone: '0991234567',
    eventDate: '2026-12-15',
    guestCount: 120,
    location: 'Manta, Manabí',
    notes: 'Música hasta las 2am',
    budgetOffered: 300.0,
    createdAt: '2026-11-01T10:00:00Z',
  );

  const mobileSizes = <Size>[
    Size(320, 568),
    Size(360, 640),
    Size(390, 844),
    Size(414, 896),
  ];

  Future<void> setSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  EventServicesController buildEventController() {
    final repo = InMemoryFichaServicioRepository();
    return EventServicesController(
      obtenerServiciosUseCase: ObtenerServiciosUseCase(repo),
      publicarFichaUseCase: PublicarFichaUseCase(repo),
    );
  }

  ConsultasController buildConsultasController() {
    final repo = InMemoryConsultaServicioRepository(
      initialConsultas: [consulta],
    );
    return ConsultasController(
      crearConsultaServicioUseCase: CrearConsultaServicioUseCase(repo),
      obtenerConsultasServicioUseCase: ObtenerConsultasServicioUseCase(repo),
    );
  }

  for (final size in mobileSizes) {
    testWidgets('listado de servicios cabe en ${size.width.toInt()} px', (
      tester,
    ) async {
      await setSize(tester, size);

      await tester.pumpWidget(
        MaterialApp(
          home: ListadoServiciosPage(controller: buildEventController()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Servicios para Eventos'), findsOneWidget);
    });

    testWidgets('detalle de ficha cabe en ${size.width.toInt()} px', (
      tester,
    ) async {
      await setSize(tester, size);

      await tester.pumpWidget(
        const MaterialApp(home: DetalleFichaPage(ficha: ficha)),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ficha de Proveedor'), findsOneWidget);
      expect(find.text('Solicitar Cotización / Consulta'), findsOneWidget);
    });

    testWidgets('formulario de consulta cabe en ${size.width.toInt()} px', (
      tester,
    ) async {
      await setSize(tester, size);

      await tester.pumpWidget(
        MaterialApp(
          home: SolicitarConsultaPage(
            ficha: ficha,
            controller: buildConsultasController(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Solicitar Cotización'), findsOneWidget);
    });

    testWidgets('mis consultas cabe en ${size.width.toInt()} px', (
      tester,
    ) async {
      await setSize(tester, size);

      await tester.pumpWidget(
        MaterialApp(
          home: MisConsultasPage(
            controller: buildConsultasController(),
            customerId: 'customer-demo',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Mis Consultas de Eventos'), findsOneWidget);
    });

    testWidgets('publicar ficha cabe en ${size.width.toInt()} px', (
      tester,
    ) async {
      await setSize(tester, size);

      await tester.pumpWidget(
        MaterialApp(
          home: PublicarFichaPage(controller: buildEventController()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Publicar Ficha de Eventos'), findsOneWidget);
    });
  }
}
