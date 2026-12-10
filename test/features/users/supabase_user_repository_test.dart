import 'package:flutter_test/flutter_test.dart';

import 'package:bebidas_delivery_app/features/auth/application/use_cases/login_use_case.dart';
import 'package:bebidas_delivery_app/features/auth/infrastructure/mock_auth_repository.dart';
import 'package:bebidas_delivery_app/features/users/application/dtos/profile_dtos.dart';
import 'package:bebidas_delivery_app/features/users/application/use_cases/get_profile_use_case.dart';
import 'package:bebidas_delivery_app/features/users/application/use_cases/list_contacts_use_case.dart';
import 'package:bebidas_delivery_app/features/users/application/use_cases/update_profile_use_case.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/app_user.dart';
import 'package:bebidas_delivery_app/features/users/domain/entities/identity_contract.dart';
import 'package:bebidas_delivery_app/features/users/infrastructure/in_memory_user_repository.dart';
import 'package:bebidas_delivery_app/features/users/infrastructure/mappers/profile_mapper.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Tests de Users — B.3.3
// Usan InMemoryUserRepository (sin red ni credenciales).
// Cubren:
//   - ProfileMapper: fromJson, toUpdateJson
//   - AppUser: campos nuevos dateOfBirth, isActive, avatarUrl, emailVerified
//   - GetProfileUseCase, UpdateProfileUseCase, ListContactsUseCase
//   - Seguridad: campos protegidos no se incluyen en payload de update
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  // ── ProfileMapper ──────────────────────────────────────────────────────────

  group('ProfileMapper.fromJson', () {
    test('mapea todos los campos desde JSON de Supabase', () {
      final json = {
        'id': 'uuid-001',
        'email': 'test@ejemplo.com',
        'name': 'Juan Pérez',
        'phone_number': '+593991112233',
        'role': 'client',
        'date_of_birth': '1990-06-15',
        'is_active': true,
        'avatar_url': 'https://cdn.example.com/avatar.png',
        'email_verified': true,
        'created_at': '2026-01-01T00:00:00.000Z',
      };
      final user = ProfileMapper.fromJson(json);

      expect(user.id, 'uuid-001');
      expect(user.email, 'test@ejemplo.com');
      expect(user.name, 'Juan Pérez');
      expect(user.phoneNumber, '+593991112233');
      expect(user.role, UserRole.client);
      expect(user.dateOfBirth, DateTime(1990, 6, 15));
      expect(user.isActive, isTrue);
      expect(user.avatarUrl, 'https://cdn.example.com/avatar.png');
      expect(user.emailVerified, isTrue);
    });

    test('mapea role store correctamente', () {
      final json = _minimalJson('uuid-002', 'store');
      expect(ProfileMapper.fromJson(json).role, UserRole.store);
    });

    test('mapea role driver correctamente', () {
      final json = _minimalJson('uuid-003', 'driver');
      expect(ProfileMapper.fromJson(json).role, UserRole.driver);
    });

    test('mapea role event_provider correctamente', () {
      final json = _minimalJson('uuid-004', 'event_provider');
      expect(ProfileMapper.fromJson(json).role, UserRole.eventProvider);
    });

    test('rol desconocido cae en client (seguro por defecto)', () {
      final json = _minimalJson('uuid-005', 'superadmin');
      expect(ProfileMapper.fromJson(json).role, UserRole.client);
    });

    test('fecha de nacimiento nula se acepta', () {
      final json = _minimalJson('uuid-006', 'client');
      json['date_of_birth'] = null;
      expect(ProfileMapper.fromJson(json).dateOfBirth, isNull);
    });

    test('is_active false se mapea correctamente', () {
      final json = _minimalJson('uuid-007', 'client');
      json['is_active'] = false;
      expect(ProfileMapper.fromJson(json).isActive, isFalse);
    });

    test('campo is_active ausente usa true por defecto', () {
      final json = _minimalJson('uuid-008', 'client')..remove('is_active');
      expect(ProfileMapper.fromJson(json).isActive, isTrue);
    });
  });

  // ── ProfileMapper.toUpdateJson ─────────────────────────────────────────────

  group('ProfileMapper.toUpdateJson', () {
    test('solo incluye campos modificables por el usuario', () {
      final payload = ProfileMapper.toUpdateJson(
        name: 'Nuevo Nombre',
        phoneNumber: '+593991112233',
        dateOfBirth: DateTime(1990, 6, 15),
        avatarUrl: 'https://cdn.example.com/avatar.png',
      );

      expect(payload.containsKey('name'), isTrue);
      expect(payload.containsKey('phone_number'), isTrue);
      expect(payload.containsKey('date_of_birth'), isTrue);
      expect(payload.containsKey('avatar_url'), isTrue);

      // Campos protegidos NUNCA deben estar en el payload
      expect(
        payload.containsKey('role'),
        isFalse,
        reason: 'role es un campo protegido',
      );
      expect(
        payload.containsKey('is_active'),
        isFalse,
        reason: 'is_active es un campo protegido',
      );
      expect(
        payload.containsKey('email_verified'),
        isFalse,
        reason: 'email_verified es un campo protegido',
      );
      expect(
        payload.containsKey('email'),
        isFalse,
        reason: 'email se gestiona por Supabase Auth',
      );
      expect(
        payload.containsKey('created_at'),
        isFalse,
        reason: 'created_at es inmutable',
      );
    });

    test('phone_number vacío se serializa como null', () {
      final payload = ProfileMapper.toUpdateJson(
        name: 'Ana',
        phoneNumber: '   ',
      );
      expect(payload['phone_number'], isNull);
    });

    test('sin fecha ni avatar omite esas claves del payload', () {
      final payload = ProfileMapper.toUpdateJson(name: 'Ana');
      expect(payload.containsKey('date_of_birth'), isFalse);
      expect(payload.containsKey('avatar_url'), isFalse);
    });

    test('fecha se serializa como yyyy-MM-dd', () {
      final payload = ProfileMapper.toUpdateJson(
        name: 'Ana',
        dateOfBirth: DateTime(1990, 6, 5),
      );
      expect(payload['date_of_birth'], '1990-06-05');
    });
  });

  // ── AppUser campos nuevos ─────────────────────────────────────────────────

  group('AppUser nuevos campos', () {
    test('constructor con valores por defecto no rompe código existente', () {
      final user = AppUser(
        id: 'id-1',
        email: 'x@y.com',
        name: 'X',
        role: UserRole.client,
        createdAt: DateTime(2026),
      );
      expect(user.isActive, isTrue);
      expect(user.emailVerified, isFalse);
      expect(user.dateOfBirth, isNull);
      expect(user.avatarUrl, isNull);
    });

    test('copyWith preserva campos protegidos', () {
      final original = AppUser(
        id: 'id-2',
        email: 'x@y.com',
        name: 'X',
        role: UserRole.store,
        createdAt: DateTime(2026),
        isActive: true,
        emailVerified: true,
      );
      final copy = original.copyWith(name: 'Y');

      // Los campos protegidos no cambian en copyWith
      expect(copy.role, UserRole.store);
      expect(copy.isActive, isTrue);
      expect(copy.emailVerified, isTrue);
      expect(copy.name, 'Y');
    });

    test('copyWith no expone setters de campos protegidos', () {
      // Este test verifica la API de copyWith: no tiene parámetros
      // para role, isActive ni emailVerified.
      final user = AppUser(
        id: 'id-3',
        email: 'x@y.com',
        name: 'X',
        role: UserRole.client,
        createdAt: DateTime(2026),
      );
      // copyWith solo acepta name, phoneNumber, dateOfBirth, avatarUrl
      final copy = user.copyWith(name: 'Z', phoneNumber: '+5939');
      expect(copy.role, UserRole.client); // sin cambio
    });
  });

  // ── IdentityContract ─────────────────────────────────────────────────────

  group('IdentityContract', () {
    test('fromUser copia todos los campos nuevos', () {
      final user = AppUser(
        id: 'id-4',
        email: 'a@b.com',
        name: 'A',
        role: UserRole.driver,
        createdAt: DateTime(2026),
        dateOfBirth: DateTime(1995, 3, 10),
        isActive: true,
        avatarUrl: 'https://cdn.example.com/x.png',
        emailVerified: true,
      );
      final contract = IdentityContract.fromUser(user);

      expect(contract.dateOfBirth, DateTime(1995, 3, 10));
      expect(contract.avatarUrl, 'https://cdn.example.com/x.png');
      expect(contract.emailVerified, isTrue);
      expect(contract.isActive, isTrue);
    });

    test('toPublic oculta email, teléfono y fecha de nacimiento', () {
      final contract = IdentityContract(
        id: 'id-5',
        email: 'privado@test.com',
        displayName: 'Usuario',
        phoneNumber: '+593991112233',
        role: UserRole.client,
        isActive: true,
        createdAt: DateTime(2026),
        dateOfBirth: DateTime(1990, 1, 1),
        emailVerified: true,
      );
      final pub = contract.toPublic();

      expect(pub.email, isEmpty);
      expect(pub.phoneNumber, isNull);
      expect(pub.dateOfBirth, isNull);
      expect(pub.emailVerified, isFalse);
      expect(pub.displayName, 'Usuario'); // nombre sí es público
      expect(pub.avatarUrl, isNull);
    });
  });

  // ── Casos de uso con InMemoryUserRepository ───────────────────────────────

  group('Casos de uso con InMemory', () {
    late InMemoryUserRepository users;
    late MockAuthRepository auth;
    late IdentityContract client;
    late IdentityContract store;

    setUp(() async {
      users = InMemoryUserRepository(MockAccounts.all.map((a) => a.user));
      auth = MockAuthRepository(users: users);
      client = IdentityContract.fromUser(
        (await LoginUseCase(auth)(
          email: 'cliente@demo.com',
          password: 'cliente123',
        )).dataOrNull!.user,
      );
      store = IdentityContract.fromUser(
        (await LoginUseCase(auth)(
          email: 'comercio@demo.com',
          password: 'comercio123',
        )).dataOrNull!.user,
      );
    });

    test('UpdateProfileUseCase actualiza nombre y teléfono', () async {
      final result = await UpdateProfileUseCase(users)(
        client.id,
        const UpdateProfileRequest(
          displayName: 'Ana Pérez',
          phoneNumber: '+593991112233',
        ),
        requester: client,
      );
      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull?.displayName, 'Ana Pérez');
      final stored = (await users.getUserById(client.id)).dataOrNull!;
      expect(stored.phoneNumber, '+593991112233');
    });

    test('UpdateProfileUseCase rechaza editar perfil ajeno', () async {
      final result = await UpdateProfileUseCase(users)(
        store.id,
        const UpdateProfileRequest(displayName: 'Intrusión'),
        requester: client,
      );
      expect(result.isFailure, isTrue);
    });

    test('GetProfileUseCase devuelve perfil completo al dueño', () async {
      final result = await GetProfileUseCase(users)(
        client.id,
        requester: client,
      );
      expect(result.dataOrNull?.email, 'cliente@demo.com');
    });

    test('GetProfileUseCase devuelve perfil público a otro usuario', () async {
      final result = await GetProfileUseCase(users)(
        client.id,
        requester: store,
      );
      expect(result.dataOrNull?.email, isEmpty);
      expect(result.dataOrNull?.phoneNumber, isNull);
    });

    test('ListContactsUseCase excluye al solicitante', () async {
      final result = await ListContactsUseCase(users)(requester: client);
      final ids = result.dataOrNull!.map((c) => c.id).toList();
      expect(ids, isNot(contains(client.id)));
      expect(result.dataOrNull!.length, 3);
    });
  });
}

// ── Helpers ──────────────────────────────────────────────────────────────────

Map<String, dynamic> _minimalJson(String id, String role) => {
  'id': id,
  'email': 'test@test.com',
  'name': 'Test User',
  'phone_number': null,
  'role': role,
  'date_of_birth': null,
  'is_active': true,
  'avatar_url': null,
  'email_verified': false,
  'created_at': '2026-01-01T00:00:00.000Z',
};
