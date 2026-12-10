import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/app.dart';
import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/get_current_user_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/login_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/logout_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/register_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/entities/user_session.dart';
import 'package:bebidas_delivery_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:bebidas_delivery_app/features/auth/infrastructure/mock_auth_repository.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/login_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/welcome_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/widgets/role_access_gate.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/widgets/session_gate.dart';
import 'package:bebidas_delivery_app/features/chat/di/chat_di.dart';
import 'package:bebidas_delivery_app/features/chat/presentation/routes/chat_routes.dart';
import 'package:bebidas_delivery_app/features/delivery/di/delivery_di.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/di/delivery_offers_di.dart';
import 'package:bebidas_delivery_app/features/delivery_offers/presentation/routes/delivery_offers_routes.dart';
import 'package:bebidas_delivery_app/features/location/di/location_di.dart';
import 'package:bebidas_delivery_app/features/location/presentation/routes/location_routes.dart';
import 'package:bebidas_delivery_app/features/orders/di/orders_di.dart';
import 'package:bebidas_delivery_app/features/orders/presentation/routes/orders_routes.dart';
import 'package:bebidas_delivery_app/features/stores/di/stores_products_di.dart';
import 'package:bebidas_delivery_app/features/stores/presentation/routes/stores_routes.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/role.dart';

class _DelayedRestoreAuthRepository extends MockAuthRepository {
  Completer<Result<UserSession?, Failure>>? completer;
  int getCurrentSessionCalls = 0;

  @override
  Future<Result<UserSession?, Failure>> getCurrentSession() {
    getCurrentSessionCalls++;
    if (completer != null) return completer!.future;
    return super.getCurrentSession();
  }
}

AuthController _buildController(AuthRepository repo) => AuthController(
  loginUseCase: LoginUseCase(repo),
  registerUseCase: RegisterUseCase(repo),
  logoutUseCase: LogoutUseCase(repo),
  getCurrentUserUseCase: GetCurrentUserUseCase(repo),
);

void main() {
  setUp(() async {
    sl.reset();
    AppRouter.registerModules([
      AuthRoutes(),
      StoresRoutes(),
      LocationRoutes(),
      ChatRoutes(),
      OrdersRoutes(),
      DeliveryOffersRoutes(),
    ]);
    await InjectionContainer.init([
      UsersDi(),
      AuthDi(),
      StoresProductsDi(),
      LocationDi(),
      OrdersDi(),
      ChatDi(),
      DeliveryOffersDi(),
      DeliveryDi(),
    ]);
  });

  group('Security Gates & Route Protection', () {
    testWidgets('private routes reject unauthenticated access', (tester) async {
      final protectedRoutes = <(String route, Object? args)>[
        (OrdersRoutes.misPedidos, null),
        (OrdersRoutes.estado, 'ord-001'),
        (DeliveryOffersRoutes.historial, null),
        (DeliveryOffersRoutes.negociacion, 'req-demo-01'),
        (LocationRoutes.mapa, null),
        (LocationRoutes.seleccionarDestino, null),
        (ChatRoutes.conversations, null),
        (StoresRoutes.explore, null),
        (StoresRoutes.management, null),
        ('/profile', null),
        ('/profile/edit', null),
      ];

      for (final (route, args) in protectedRoutes) {
        await tester.pumpWidget(
          MaterialApp(
            onGenerateRoute: AppRouter.onGenerateRoute,
            routes: AppRouter.routes,
            onGenerateInitialRoutes: (name) => [
              AppRouter.routes.containsKey(route)
                  ? MaterialPageRoute<void>(
                      settings: RouteSettings(name: route, arguments: args),
                      builder: AppRouter.routes[route]!,
                    )
                  : AppRouter.onGenerateRoute(
                      RouteSettings(name: route, arguments: args),
                    )!,
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Tu sesión no está activa. Inicia sesión para continuar.'),
          findsOneWidget,
          reason: 'La ruta $route debe bloquear usuarios no autenticados.',
        );
      }
    });

    testWidgets('OrdersRoutes and DeliveryOffersRoutes enforce allowed roles', (
      tester,
    ) async {
      final auth = sl.get<AuthController>();
      await auth.login(
        const LoginRequest(email: 'eventos@demo.com', password: 'eventos123'),
      );

      await tester.pumpWidget(
        MaterialApp(
          routes: AppRouter.routes,
          initialRoute: OrdersRoutes.misPedidos,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No tienes permiso para acceder a esta pantalla.'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          routes: AppRouter.routes,
          initialRoute: DeliveryOffersRoutes.historial,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No tienes permiso para acceder a esta pantalla.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'SessionGate and RoleAccessGate show loading while restoring session',
      (tester) async {
        final repo = _DelayedRestoreAuthRepository();
        final completer = Completer<Result<UserSession?, Failure>>();
        repo.completer = completer;
        final controller = _buildController(repo);

        final restoreFuture = controller.restoreSession();

        await tester.pumpWidget(
          MaterialApp(
            home: SessionGate(
              title: 'Protegida',
              controller: controller,
              builder: (_, _) => const Text('Contenido'),
            ),
          ),
        );
        expect(find.byType(SessionRestoringView), findsOneWidget);
        expect(find.text('Contenido'), findsNothing);

        await tester.pumpWidget(
          MaterialApp(
            home: RoleAccessGate(
              title: 'Protegida rol',
              allowedRoles: const {Role.client},
              controller: controller,
              child: const Text('Contenido rol'),
            ),
          ),
        );
        expect(find.byType(SessionRestoringView), findsOneWidget);

        completer.complete(
          Success(
            UserSession(
              userId: 'u-1',
              email: 'c@demo.com',
              token: 'tok',
              user: AppUser(
                id: 'u-1',
                email: 'c@demo.com',
                name: 'Cliente',
                role: UserRole.client,
                createdAt: DateTime(2026),
              ),
            ),
          ),
        );
        await restoreFuture;
        await tester.pumpAndSettle();

        expect(find.text('Contenido rol'), findsOneWidget);
      },
    );
  });

  group('Auth Entry Gate & Demo Visibility', () {
    test('restoreSession deduplicates concurrent and repeated calls', () async {
      final repo = _DelayedRestoreAuthRepository();
      final completer = Completer<Result<UserSession?, Failure>>();
      repo.completer = completer;
      final controller = _buildController(repo);

      final f1 = controller.restoreSession();
      final f2 = controller.restoreSession();
      expect(repo.getCurrentSessionCalls, 1);

      completer.complete(const Success(null));
      await Future.wait([f1, f2]);

      await controller.restoreSession();
      expect(repo.getCurrentSessionCalls, 1);

      await controller.restoreSession(force: true);
      expect(repo.getCurrentSessionCalls, 2);
    });

    testWidgets(
      'AuthRoutes.welcome shows HomePage directly when session is already active',
      (tester) async {
        final auth = sl.get<AuthController>();
        expect(
          await auth.login(
            const LoginRequest(
              email: 'cliente@demo.com',
              password: 'cliente123',
            ),
          ),
          isTrue,
        );

        await tester.pumpWidget(const BebidasDeliveryApp());
        await tester.pumpAndSettle();

        expect(find.byType(WelcomePage), findsNothing);
        expect(find.text('Iniciar Sesión'), findsNothing);
      },
    );

    testWidgets('LoginPage hides demo block when showDemoAccess is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: LoginPage(showDemoAccess: false)),
      );
      expect(find.text('ACCESO DEMOSTRATIVO POR ROL'), findsNothing);
      expect(find.byKey(const Key('demo-login-client')), findsNothing);
    });

    testWidgets(
      'WelcomePage hides demo shortcuts when showDemoShortcuts is false',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(home: WelcomePage(showDemoShortcuts: false)),
        );
        expect(find.text('Explora la plataforma'), findsNothing);
        expect(find.text('Administrar comercios'), findsNothing);
      },
    );
  });
}
