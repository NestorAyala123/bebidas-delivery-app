import 'package:uuid/uuid.dart';

/// Generates RFC 4122 version-4 UUIDs.
///
/// Keeping this in core/utils lets domain use cases generate real UUIDs
/// without importing any framework package directly.
class UuidGenerator {
  UuidGenerator._();

  static const _uuid = Uuid();

  /// Returns a new random UUID v4 string.
  static String v4() => _uuid.v4();
}
