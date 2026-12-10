enum UserRole { client, store, driver, eventProvider }

/// Entidad de dominio que representa a un usuario autenticado.
///
/// Campos nuevos en B.3.3:
/// - [dateOfBirth]: fecha de nacimiento, requerida para clientes +18.
///   Es nullable para mantener compatibilidad con perfiles incompletos
///   (el perfil se crea en dos pasos: registro → onboarding +18).
/// - [isActive]: estado de activación de la cuenta.
///   Solo el backend administrativo puede cambiarlo. No exponer en formularios.
/// - [avatarUrl]: URL pública del avatar, opcional.
/// - [emailVerified]: si el correo ha sido confirmado por Supabase Auth.
///
/// Todos los campos nuevos son opcionales con valores por defecto seguros
/// para no romper los constructores existentes en tests e InMemory.
class AppUser {
  final String id;
  final String email;
  final String name;
  final String? phoneNumber;
  final UserRole role;
  final DateTime createdAt;

  // Campos añadidos en B.3.3
  final DateTime? dateOfBirth;
  final bool isActive;
  final String? avatarUrl;
  final bool emailVerified;

  const AppUser({
    required this.id,
    required this.email,
    required this.name,
    this.phoneNumber,
    required this.role,
    required this.createdAt,
    this.dateOfBirth,
    this.isActive = true,
    this.avatarUrl,
    this.emailVerified = false,
  });

  bool get isClient => role == UserRole.client;
  bool get isStore => role == UserRole.store;
  bool get isDriver => role == UserRole.driver;
  bool get isEventProvider => role == UserRole.eventProvider;

  /// Crea una copia con los campos indicados reemplazados.
  /// Los campos de solo lectura del sistema (role, isActive, emailVerified)
  /// no deben modificarse desde Flutter; el backend los controla.
  AppUser copyWith({
    String? name,
    String? phoneNumber,
    DateTime? dateOfBirth,
    String? avatarUrl,
  }) => AppUser(
    id: id,
    email: email,
    name: name ?? this.name,
    phoneNumber: phoneNumber ?? this.phoneNumber,
    role: role,
    createdAt: createdAt,
    dateOfBirth: dateOfBirth ?? this.dateOfBirth,
    isActive: isActive,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    emailVerified: emailVerified,
  );
}
