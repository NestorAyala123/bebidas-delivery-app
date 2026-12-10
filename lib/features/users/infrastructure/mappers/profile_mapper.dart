import '../../domain/entities/app_user.dart';
import '../../domain/validators/age_validator.dart';

/// Convierte entre el JSON de Supabase (tabla `profiles`) y la entidad [AppUser].
///
/// Responsabilidades:
/// - Convertir snake_case SQL → camelCase Dart.
/// - Mapear el ENUM `user_role` SQL → [UserRole] Dart.
/// - Manejar nullables de forma segura.
/// - Nunca enviar a Supabase los campos protegidos:
///   role, is_active, email_verified, email, created_at.
class ProfileMapper {
  ProfileMapper._();

  // ── Columnas SQL ─────────────────────────────────────────────────────────
  static const _id = 'id';
  static const _email = 'email';
  static const _name = 'name';
  static const _phoneNumber = 'phone_number';
  static const _role = 'role';
  static const _dateOfBirth = 'date_of_birth';
  static const _isActive = 'is_active';
  static const _avatarUrl = 'avatar_url';
  static const _emailVerified = 'email_verified';
  static const _createdAt = 'created_at';

  // ── Supabase → Dart ───────────────────────────────────────────────────────

  static AppUser fromJson(Map<String, dynamic> json) => AppUser(
    id: json[_id] as String,
    email: json[_email] as String? ?? '',
    name: json[_name] as String? ?? '',
    phoneNumber: json[_phoneNumber] as String?,
    role: _parseRole(json[_role] as String? ?? 'client'),
    dateOfBirth: _parseDate(json[_dateOfBirth] as String?),
    isActive: json[_isActive] as bool? ?? true,
    avatarUrl: json[_avatarUrl] as String?,
    emailVerified: json[_emailVerified] as bool? ?? false,
    createdAt: _parseTimestamp(json[_createdAt] as String?),
  );

  // ── Dart → Supabase (solo campos modificables por el usuario) ────────────

  /// Mapa de columnas que un usuario autenticado puede actualizar.
  /// Excluye deliberadamente: role, is_active, email_verified, email, created_at.
  /// El trigger [enforce_profile_immutable_columns] rechazaría esos campos
  /// en el servidor; aquí los omitimos para no enviarlos en absoluto.
  static Map<String, dynamic> toUpdateJson({
    required String name,
    String? phoneNumber,
    DateTime? dateOfBirth,
    String? avatarUrl,
  }) => {
    _name: name.trim(),
    _phoneNumber: (phoneNumber?.trim().isEmpty ?? true)
        ? null
        : phoneNumber?.trim(),
    if (dateOfBirth != null)
      _dateOfBirth: AgeValidator.formatIsoDate(dateOfBirth),
    // ignore: use_null_aware_elements — la sintaxis ?key requiere Dart ≥ 3.7
    if (avatarUrl != null) _avatarUrl: avatarUrl,
  };

  // ── Conversores privados ─────────────────────────────────────────────────

  /// Convierte el ENUM SQL `user_role` (snake_case) a [UserRole] (camelCase).
  /// Valor desconocido → [UserRole.client] por seguridad.
  static UserRole _parseRole(String raw) => switch (raw) {
    'store' => UserRole.store,
    'driver' => UserRole.driver,
    'event_provider' => UserRole.eventProvider,
    _ => UserRole.client,
  };

  /// Parsea una fecha ISO `yyyy-MM-dd` a [DateTime], o devuelve null.
  static DateTime? _parseDate(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return DateTime.parse(raw);
    } catch (_) {
      return null;
    }
  }

  /// Parsea un timestamp ISO a [DateTime]. Devuelve [DateTime.now()] como fallback.
  static DateTime _parseTimestamp(String? raw) {
    if (raw == null || raw.isEmpty) return DateTime.now();
    try {
      return DateTime.parse(raw);
    } catch (_) {
      return DateTime.now();
    }
  }
}
