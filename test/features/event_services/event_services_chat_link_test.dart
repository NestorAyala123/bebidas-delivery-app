import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/chat/di/chat_di.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/pages/chat_page.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/routes/chat_routes.dart';
import 'package:bebidas_delivery_app/features/event_services/di/event_services_di.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/entities/event_service.dart';
import 'package:bebidas_delivery_app/features/event_services/domain/entities/ficha_servicio.dart';
import 'package:bebidas_delivery_app/features/event_services/presentation/pages/detalle_ficha_page.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';

void main() {
  setUp(() async {
    sl.reset();
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      ChatDi(),
      EventServicesDi(),
    ]);
    // Log in as a client so currentIdentity() is non-null and
    // SessionGate renders ChatPage instead of SignedOutView.
    final auth = sl.get<AuthController>();
    final ok = await auth.login(
      const LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
    );
    expect(ok, isTrue, reason: 'Login de cliente requerido para abrir chat');
  });

  const ficha = FichaServicio(
    id: 'svc-001',
    providerId: 'prov-001',
    title: 'Bartender Profesional para Fiestas',
    description: 'Servicio de bartender con insumos para eventos privados.',
    serviceType: EventServiceType.bartender,
    estimatedPrice: 180,
    locationLabel: 'Manta, Manabí',
    contactPhone: '+593 99 123 4567',
    createdAt: '2026-11-01',
  );

  testWidgets('la ficha abre un chat real con el proveedor', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const DetalleFichaPage(ficha: ficha),
        onGenerateRoute: ChatRoutes().onGenerateRoute,
      ),
    );

    final chatButton = find.widgetWithText(ElevatedButton, 'Contactar Chat');
    await tester.ensureVisible(chatButton);
    await tester.pumpAndSettle();
    await tester.tap(chatButton);
    await tester.pumpAndSettle();

    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.text('Bartender Profesional para Fiestas'), findsWidgets);
  });
}
