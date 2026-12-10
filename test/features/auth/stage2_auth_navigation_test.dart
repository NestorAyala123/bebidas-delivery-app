import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/app.dart';
import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/app/router/app_router.dart';
import 'package:bebidas_delivery_app/app/theme/app_theme.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/widgets/bd_navigation.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/edit_profile_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/home_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/login_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/profile_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/register_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/welcome_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/routes/auth_routes.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';

void main() {
  setUp(() async {
    sl.reset();
    AppRouter.registerModules([AuthRoutes()]);
    await InjectionContainer.init([UsersDi(), AuthDi()]);
  });

  group('Stage 2 · Auth & Recovery Flows', () {
    testWidgets(
      'AUTH-01 navigates to AUTH-03 and shows recovery confirmation',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            routes: {
              LoginPage.route: (_) => const LoginPage(),
              ForgotPasswordPage.route: (_) => const ForgotPasswordPage(),
              RegisterPage.route: (_) => const RegisterPage(),
            },
            initialRoute: LoginPage.route,
          ),
        );

        await tester.tap(find.byKey(const Key('login-forgot-password')));
        await tester.pumpAndSettle();

        expect(find.text('Recuperar contraseña'), findsOneWidget);
        expect(find.text('Vuelve a tu cuenta'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('forgot-email')),
          'cliente@demo.com',
        );
        await tester.tap(find.text('Solicitar recuperación'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recovery-sent-banner')), findsOneWidget);
        expect(find.text('Revisa tu correo'), findsOneWidget);

        await tester.tap(find.text('Solicitar de nuevo'));
        await tester.pump();
        expect(find.textContaining('2/3'), findsOneWidget);
      },
    );

    testWidgets(
      'AUTH-02 validates password confirmation, terms and saves phone',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const RegisterPage(),
            routes: {
              ProfilePage.route: (_) => const ProfilePage(),
              LoginPage.route: (_) => const LoginPage(),
            },
          ),
        );

        await tester.enterText(
          find.byKey(const Key('register-name')),
          'Lucía Fernández',
        );
        await tester.enterText(
          find.byKey(const Key('register-email')),
          'lucia@ejemplo.com',
        );
        await tester.enterText(
          find.byKey(const Key('register-birth-date')),
          '1998-05-15',
        );
        await tester.enterText(
          find.byKey(const Key('register-phone')),
          '+593 99 111 2233',
        );
        await tester.enterText(
          find.byKey(const Key('register-password')),
          'clave123',
        );
        await tester.enterText(
          find.byKey(const Key('register-confirm-password')),
          'otra123',
        );

        await tester.ensureVisible(find.text('Crear mi cuenta'));
        await tester.tap(find.text('Crear mi cuenta'));
        await tester.pumpAndSettle();

        expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
        expect(
          find.text('Debes aceptar los términos y la política de privacidad.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('register-confirm-password')),
          'clave123',
        );
        await tester.ensureVisible(find.byKey(const Key('register-terms')));
        await tester.tap(find.byKey(const Key('register-terms')));
        await tester.ensureVisible(find.text('Crear mi cuenta'));
        await tester.tap(find.text('Crear mi cuenta'));
        await tester.pumpAndSettle();

        expect(find.text('Lucía Fernández'), findsOneWidget);
        expect(find.text('+593991112233'), findsOneWidget);
      },
    );

    testWidgets(
      'AUTH-01 demo access logs in per role and switches bottom bar',
      (tester) async {
        final demoExpectations = <(String key, List<String> tabs)>[
          (
            'demo-login-client',
            ['Inicio', 'Cerca', 'Pedidos', 'Chat', 'Perfil'],
          ),
          ('demo-login-store', ['Inicio', 'Productos', 'Pedidos', 'Perfil']),
          ('demo-login-driver', ['Inicio', 'Ofertas', 'Historial', 'Perfil']),
        ];

        for (final (buttonKey, expectedTabs) in demoExpectations) {
          await sl.get<AuthController>().logout();
          await tester.pumpWidget(BebidasDeliveryApp(key: UniqueKey()));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Iniciar Sesión'));
          await tester.pumpAndSettle();

          final demoButton = find.byKey(Key(buttonKey));
          await tester.ensureVisible(demoButton);
          await tester.tap(demoButton);
          await tester.pumpAndSettle();

          expect(find.byType(BdBottomBar), findsOneWidget);
          for (final label in expectedTabs) {
            expect(find.text(label), findsOneWidget);
          }

          await tester.tap(find.text('Perfil'));
          await tester.pumpAndSettle();
          expect(find.text('Datos personales'), findsOneWidget);
          expect(find.text('Dirección guardada'), findsOneWidget);
        }
      },
    );
  });

  group('Stage 2 · Responsive 320px Validation', () {
    testWidgets(
      'all auth and profile screens adapt to 320x568 with 1.35x text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = sl.get<AuthController>();
        await auth.login(
          const LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
        );
        final session = auth.session!;

        final pages = <Widget>[
          const WelcomePage(),
          const LoginPage(),
          const RegisterPage(),
          const ForgotPasswordPage(),
          const ProfilePage(),
          const EditProfilePage(),
          HomePage(session: session),
        ];

        for (final page in pages) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 568),
                  textScaler: TextScaler.linear(1.35),
                ),
                child: page,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
