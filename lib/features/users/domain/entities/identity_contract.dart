import 'app_user.dart';
import 'role.dart';

/// Contrato de identidad compartido entre módulos.
class IdentityContract {
  final String id;
  final String email;
  final String displayName;
  final String? phoneNumber;
  final UserRole role;
  final bool isActive;
  final DateTime createdAt;

  // Campos añadidos en B.3.3
  final DateTime? dateOfBirth;
  final String? avatarUrl;
  final bool emailVerified;

  const IdentityContract({
    required this.id,
    required this.email,
    required this.displayName,
    required this.phoneNumber,
    required this.role,
    required this.isActive,
    required this.createdAt,
    this.dateOfBirth,
    this.avatarUrl,
    this.emailVerified = false,
  });

  factory IdentityContract.fromUser(AppUser user) => IdentityContract(
    id: user.id,
    email: user.email,
    displayName: user.name,
    phoneNumber: user.phoneNumber,
    role: user.role,
    isActive: user.isActive,
    createdAt: user.createdAt,
    dateOfBirth: user.dateOfBirth,
    avatarUrl: user.avatarUrl,
    emailVerified: user.emailVerified,
  );

  /// Versión pública: oculta email, teléfono y fecha de nacimiento.
  IdentityContract toPublic() => IdentityContract(
    id: id,
    email: '',
    displayName: displayName,
    phoneNumber: null,
    role: role,
    isActive: isActive,
    createdAt: createdAt,
    avatarUrl: avatarUrl,
    emailVerified: false,
    dateOfBirth: null,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'email': email,
    'displayName': displayName,
    'phoneNumber': phoneNumber,
    'role': role.name,
    'isActive': isActive,
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (dateOfBirth != null)
      'dateOfBirth': dateOfBirth!.toIso8601String().substring(0, 10),
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
    'emailVerified': emailVerified,
  };

  Role get rbacRole => switch (role) {
    UserRole.client => Role.client,
    UserRole.store => Role.store,
    UserRole.driver => Role.driver,
    UserRole.eventProvider => Role.eventProvider,
  };
}
