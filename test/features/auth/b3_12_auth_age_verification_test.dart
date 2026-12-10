import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/app/dependency_injection/injection_container.dart';
import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/core/result/result.dart';
import 'package:bebidas_delivery_app/features/auth/application/dtos/auth_dtos.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/check_email_verified_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/resend_email_verification_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/application/use_cases/send_password_reset_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/di/auth_di.dart';
import 'package:bebidas_delivery_app/features/auth/domain/repositories/auth_repository.dart';
import 'package:bebidas_delivery_app/features/auth/infrastructure/mock_auth_repository.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/edit_profile_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/login_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/profile_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/pages/register_page.dart';
import 'package:bebidas_delivery_app/features/auth/presentation/state/auth_controller.dart';
import 'package:bebidas_delivery_app/features/users/application/dtos/profile_dtos.dart';
import 'package:bebidas_delivery_app/features/users/application/use_cases/update_profile_use_case.dart';
import 'package:bebidas_delivery_app/features/users/di/users_di.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:bebidas_delivery_app/features/users/domain/validators/age_validator.dart';

class _ControllableResetAuthRepository extends MockAuthRepository {
  Completer<Result<void, Failure>>? resetCompleter;
  Failure? resetFailure;

  @override
  Future<Result<void, Failure>> sendPasswordResetEmail(String email) {
    if (resetCompleter != null) return resetCompleter!.future;
    if (resetFailure != null) {
      return Future.value(FailureResult(resetFailure!));
    }
    return super.sendPasswordResetEmail(email);
  }
}

void main() {
  setUp(() async {
    sl.reset();
    await InjectionContainer.init([UsersDi(), AuthDi()]);
  });

  group('AgeValidator (+18 exact calculation)', () {
    test('considers day and month accurately at the 18th birthday', () {
      final today = DateTime(2026, 12, 10);

      expect(AgeValidator.calculateAge(DateTime(2008, 12, 10), now: today), 18);
      expect(
        AgeValidator.validateAdultBirthDate(DateTime(2008, 12, 10), now: today),
        isNull,
      );

      // Birthday tomorrow -> still 17
      expect(AgeValidator.calculateAge(DateTime(2008, 12, 11), now: today), 17);
      expect(
        AgeValidator.validateAdultBirthDate(DateTime(2008, 12, 11), now: today),
        isNotNull,
      );

      // Next month -> still 17
      expect(
        AgeValidator.calculateAge(
          DateTime(2008, 1, 15),
          now: DateTime(2026, 1, 10),
        ),
        17,
      );
    });

    test(
      'rejects future dates, dates > 120 years and invalid calendar dates',
      () {
        final today = DateTime(2026, 12, 10);

        expect(
          AgeValidator.validateAdultBirthDate(
            DateTime(2026, 12, 11),
            now: today,
          ),
          contains('futura'),
        );
        expect(
          AgeValidator.validateAdultBirthDate(DateTime(1900, 1, 1), now: today),
          contains('válida'),
        );
        expect(AgeValidator.parseDateInput('2000-02-31'), isNull);
        expect(
          AgeValidator.parseDateInput('15/05/1998'),
          DateTime(1998, 5, 15),
        );
        expect(AgeValidator.formatIsoDate(DateTime(1998, 5, 5)), '1998-05-05');
      },
    );
  });

  group('Stage 1 · ForgotPasswordPage real use case & states', () {
    test('AuthDi registers SendPasswordResetUseCase & email verification use cases', () {
      expect(sl.isRegistered<SendPasswordResetUseCase>(), isTrue);
      expect(sl.isRegistered<CheckEmailVerifiedUseCase>(), isTrue);
      expect(sl.isRegistered<ResendEmailVerificationUseCase>(), isTrue);
    });

    testWidgets(
      'shows loading, success and error states from SendPasswordResetUseCase',
      (tester) async {
        final repo = _ControllableResetAuthRepository();
        final completer = Completer<Result<void, Failure>>();
        repo.resetCompleter = completer;

        sl.reset();
        sl.registerLazySingleton<AuthRepository>(() => repo);
        sl.registerFactory<SendPasswordResetUseCase>(
          () => SendPasswordResetUseCase(repo),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: const ForgotPasswordPage(),
            routes: {LoginPage.route: (_) => const LoginPage()},
          ),
        );

        await tester.enterText(
          find.byKey(const Key('forgot-email')),
          'cliente@demo.com',
        );
        await tester.tap(find.text('Solicitar recuperación'));
        await tester.pump();

        expect(find.text('Enviando...'), findsOneWidget);
        expect(find.byKey(const Key('recovery-sent-banner')), findsNothing);

        completer.complete(const Success(null));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recovery-sent-banner')), findsOneWidget);
        expect(find.textContaining('1/3'), findsOneWidget);

        // Error state when backend fails
        repo.resetCompleter = null;
        repo.resetFailure = const ServerFailure('Límite temporal alcanzado.');
        await tester.tap(find.text('Solicitar de nuevo'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recovery-error-banner')), findsOneWidget);
        expect(find.text('Límite temporal alcanzado.'), findsOneWidget);
        expect(find.textContaining('1/3'), findsOneWidget);
      },
    );
  });

  group('Stage 2 & 3 · RegisterPage (+18, client-only, session == null)', () {
    testWidgets('rejects underage user before submitting registration', (
      tester,
    ) async {
      final now = DateTime.now();
      final minorDate = AgeValidator.formatIsoDate(
        DateTime(now.year - 16, now.month, now.day),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: const RegisterPage(),
          routes: {
            ProfilePage.route: (_) => const ProfilePage(),
            LoginPage.route: (_) => const LoginPage(),
          },
        ),
      );

      await tester.enterText(find.byKey(const Key('register-name')), 'Menor');
      await tester.enterText(
        find.byKey(const Key('register-email')),
        'menor@ejemplo.com',
      );
      await tester.enterText(
        find.byKey(const Key('register-birth-date')),
        minorDate,
      );
      await tester.enterText(
        find.byKey(const Key('register-password')),
        'clave123',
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

      expect(
        find.text('Debes tener al menos 18 años para registrarte.'),
        findsOneWidget,
      );
      expect(sl.get<AuthController>().isAuthenticated, isFalse);
    });

    testWidgets(
      'handles signUp with session == null without authenticating user',
      (tester) async {
        final mockRepo = sl.get<AuthRepository>() as MockAuthRepository;
        mockRepo.setRequireEmailConfirmationOnRegister(require: true);

        await tester.pumpWidget(
          MaterialApp(
            home: const RegisterPage(),
            routes: {
              ProfilePage.route: (_) => const ProfilePage(),
              LoginPage.route: (_) => const LoginPage(),
            },
          ),
        );

        await tester.enterText(
          find.byKey(const Key('register-name')),
          'Camila Paz',
        );
        await tester.enterText(
          find.byKey(const Key('register-email')),
          'camila@ejemplo.com',
        );
        await tester.enterText(
          find.byKey(const Key('register-birth-date')),
          '1998-05-15',
        );
        await tester.enterText(
          find.byKey(const Key('register-password')),
          'clave123',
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

        final auth = sl.get<AuthController>();
        expect(auth.isAuthenticated, isFalse);
        expect(auth.session, isNull);
        expect(auth.pendingEmailConfirmation, isTrue);
        expect(
          find.byKey(const Key('register-email-confirmation-pending')),
          findsOneWidget,
        );
        expect(find.textContaining('camila@ejemplo.com'), findsOneWidget);

        await tester.tap(find.byKey(const Key('register-pending-go-login')));
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
        expect(auth.pendingEmailConfirmation, isFalse);
      },
    );
  });

  group('Stage 4 · Profile & Email verification alignment', () {
    test(
      'AuthController.refreshProfile preserves dateOfBirth and flags',
      () async {
        final auth = sl.get<AuthController>();
        await auth.login(
          const LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
        );
        final current = auth.session!.user;
        final dob = DateTime(1995, 3, 20);

        auth.refreshProfile(
          IdentityContract(
            id: current.id,
            email: current.email,
            displayName: 'Nombre Actualizado',
            phoneNumber: '+593991112233',
            role: current.role,
            isActive: true,
            createdAt: current.createdAt,
            dateOfBirth: dob,
            emailVerified: true,
          ),
        );

        expect(auth.session?.user.name, 'Nombre Actualizado');
        expect(auth.session?.user.dateOfBirth, dob);
        expect(auth.session?.user.emailVerified, isTrue);
      },
    );

    test('UpdateProfileUseCase validates +18 and prevents changing existing birth date', () async {
      final auth = sl.get<AuthController>();
      await auth.login(
        const LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
      );
      final requester = auth.identity!;
      final updateProfile = sl.get<UpdateProfileUseCase>();

      final minorResult = await updateProfile(
        requester.id,
        UpdateProfileRequest(
          displayName: requester.displayName,
          dateOfBirth: DateTime(DateTime.now().year - 15, 1, 1),
        ),
        requester: requester,
      );
      expect(minorResult.isFailure, isTrue);

      final firstSave = await updateProfile(
        requester.id,
        UpdateProfileRequest(
          displayName: requester.displayName,
          dateOfBirth: DateTime(1998, 5, 15),
        ),
        requester: requester,
      );
      expect(firstSave.isSuccess, isTrue);
      expect(firstSave.dataOrNull?.dateOfBirth, DateTime(1998, 5, 15));

      final overwriteAttempt = await updateProfile(
        requester.id,
        UpdateProfileRequest(
          displayName: requester.displayName,
          dateOfBirth: DateTime(1990, 1, 1),
        ),
        requester: firstSave.dataOrNull!,
      );
      expect(overwriteAttempt.isFailure, isTrue);
      expect(overwriteAttempt.failureOrNull, isA<BusinessRuleFailure>());
    });

    testWidgets(
      'ProfilePage checks email verification & EditProfilePage saves missing DOB',
      (tester) async {
        final auth = sl.get<AuthController>();
        final mockRepo = sl.get<AuthRepository>() as MockAuthRepository;
        await auth.login(
          const LoginRequest(email: 'cliente@demo.com', password: 'cliente123'),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: const ProfilePage(),
            routes: {
              EditProfilePage.route: (_) => const EditProfilePage(),
              LoginPage.route: (_) => const LoginPage(),
            },
          ),
        );

        expect(
          find.byKey(const Key('profile-email-unverified-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile-birth-date-missing-banner')),
          findsOneWidget,
        );

        // Resend verification email
        await tester.ensureVisible(
          find.byKey(const Key('profile-resend-email-btn')),
        );
        await tester.tap(find.byKey(const Key('profile-resend-email-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Correo de verificación reenviado.'), findsOneWidget);

        // Confirm email verified
        mockRepo.setEmailVerified(verified: true);
        await tester.ensureVisible(
          find.byKey(const Key('profile-check-email-btn')),
        );
        await tester.tap(find.byKey(const Key('profile-check-email-btn')));
        await tester.pumpAndSettle();

        expect(auth.session?.user.emailVerified, isTrue);
        expect(
          find.byKey(const Key('profile-email-unverified-banner')),
          findsNothing,
        );

        // Complete missing birth date via EditProfilePage
        await tester.ensureVisible(find.text('Editar perfil'));
        await tester.tap(find.text('Editar perfil'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('edit-profile-birth-date')),
          '1998-05-15',
        );
        await tester.ensureVisible(find.text('Guardar cambios'));
        await tester.tap(find.text('Guardar cambios'));
        await tester.pumpAndSettle();

        expect(auth.session?.user.dateOfBirth, DateTime(1998, 5, 15));
        expect(
          find.byKey(const Key('profile-birth-date-missing-banner')),
          findsNothing,
        );
        expect(find.text('1998-05-15'), findsOneWidget);
      },
    );
  });
}
