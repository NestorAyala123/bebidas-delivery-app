import '../../domain/entities/app_user.dart';
import '../../domain/entities/identity_contract.dart';

class UpdateProfileRequest {
  final String displayName;
  final String? phoneNumber;
  final DateTime? dateOfBirth;

  const UpdateProfileRequest({
    required this.displayName,
    this.phoneNumber,
    this.dateOfBirth,
  });
}

class IdentityResponse {
  final IdentityContract identity;

  const IdentityResponse(this.identity);

  Map<String, Object?> toJson() => {'data': identity.toJson()};
}

AppUser applyProfileUpdate(AppUser user, UpdateProfileRequest request) {
  final phone = request.phoneNumber?.trim();
  return user.copyWith(
    name: request.displayName.trim(),
    phoneNumber: (phone == null || phone.isEmpty) ? null : phone,
    dateOfBirth: user.dateOfBirth ?? request.dateOfBirth,
  );
}
