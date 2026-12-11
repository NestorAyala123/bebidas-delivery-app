import '../../domain/entities/store.dart';

/// Convierte entre el JSON de Supabase (tabla `stores`) y la entidad [Store].
///
/// Columnas de la tabla `stores`:
///   id, owner_id, name, description, address, latitude, longitude,
///   phone, image_url, is_open, has_own_delivery, allows_external_delivery,
///   allows_pickup, opening_hours (jsonb), is_active, created_at, updated_at
///
/// La entidad [Store] no incluye `is_active`, `created_at`, `updated_at`
/// porque son campos de control del servidor que la capa de dominio no necesita.
/// [openingHours] es JSONB en SQL → `Map<String, String>` en Dart.
class StoreMapper {
  StoreMapper._();

  // ── Nombres de columnas SQL ──────────────────────────────────────────────
  static const _id = 'id';
  static const _ownerId = 'owner_id';
  static const _name = 'name';
  static const _description = 'description';
  static const _address = 'address';
  static const _latitude = 'latitude';
  static const _longitude = 'longitude';
  static const _phone = 'phone';
  static const _imageUrl = 'image_url';
  static const _isOpen = 'is_open';
  static const _hasOwnDelivery = 'has_own_delivery';
  static const _allowsExternal = 'allows_external_delivery';
  static const _allowsPickup = 'allows_pickup';
  static const _openingHours = 'opening_hours';

  // ── Supabase → Dart ──────────────────────────────────────────────────────

  static Store fromJson(Map<String, dynamic> json) => Store(
    id: json[_id] as String,
    ownerId: json[_ownerId] as String? ?? '',
    name: json[_name] as String? ?? '',
    description: json[_description] as String? ?? '',
    address: json[_address] as String? ?? '',
    latitude: (json[_latitude] as num?)?.toDouble(),
    longitude: (json[_longitude] as num?)?.toDouble(),
    phone: json[_phone] as String? ?? '',
    imageUrl: json[_imageUrl] as String?,
    isOpen: json[_isOpen] as bool? ?? false,
    hasOwnDelivery: json[_hasOwnDelivery] as bool? ?? false,
    allowsExternalDelivery: json[_allowsExternal] as bool? ?? true,
    allowsPickup: json[_allowsPickup] as bool? ?? true,
    openingHours: _parseOpeningHours(json[_openingHours]),
  );

  // ── Dart → Supabase (INSERT) ──────────────────────────────────────────────

  /// Payload completo para insertar un comercio nuevo.
  /// No incluye `id` (lo genera PostgreSQL con gen_random_uuid()).
  /// `owner_id` debe ser el UUID del usuario autenticado.
  static Map<String, dynamic> toInsertJson(Store store) => {
    _ownerId: store.ownerId,
    _name: store.name.trim(),
    _description: store.description.trim(),
    _address: store.address.trim(),
    if (store.latitude != null) _latitude: store.latitude,
    if (store.longitude != null) _longitude: store.longitude,
    _phone: store.phone.trim(),
    if (store.imageUrl != null) _imageUrl: store.imageUrl,
    _isOpen: store.isOpen,
    _hasOwnDelivery: store.hasOwnDelivery,
    _allowsExternal: store.allowsExternalDelivery,
    _allowsPickup: store.allowsPickup,
    _openingHours: store.openingHours,
  };

  // ── Dart → Supabase (UPDATE) ──────────────────────────────────────────────

  /// Payload para actualizar un comercio existente.
  /// No incluye `id` ni `owner_id` (inmutables en UPDATE por RLS).
  static Map<String, dynamic> toUpdateJson(Store store) => {
    _name: store.name.trim(),
    _description: store.description.trim(),
    _address: store.address.trim(),
    _latitude: store.latitude,
    _longitude: store.longitude,
    _phone: store.phone.trim(),
    _imageUrl: store.imageUrl,
    _isOpen: store.isOpen,
    _hasOwnDelivery: store.hasOwnDelivery,
    _allowsExternal: store.allowsExternalDelivery,
    _allowsPickup: store.allowsPickup,
    _openingHours: store.openingHours,
  };

  // ── Payload de solo estado ────────────────────────────────────────────────

  /// Payload mínimo para actualizar únicamente `is_open`.
  static Map<String, dynamic> toStatusJson(bool isOpen) => {_isOpen: isOpen};

  /// Payload mínimo para actualizar únicamente `latitude` y `longitude`.
  static Map<String, dynamic> toLocationJson({
    required double latitude,
    required double longitude,
  }) => {_latitude: latitude, _longitude: longitude};

  // ── Conversores privados ──────────────────────────────────────────────────

  /// Convierte el JSONB `opening_hours` de Supabase a `Map<String, String>`.
  /// Supabase devuelve JSONB como `Map<String, dynamic>`; los valores siempre
  /// son strings (formato "HH:MM-HH:MM").
  static Map<String, String> _parseOpeningHours(dynamic raw) {
    if (raw == null) return const {};
    if (raw is Map<String, String>) return raw;
    if (raw is Map) {
      return {
        for (final entry in raw.entries)
          entry.key.toString(): entry.value.toString(),
      };
    }
    return const {};
  }
}
