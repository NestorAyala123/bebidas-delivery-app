# Informe de Auditoría Técnica y Funcional: Brechas hacia Producción

**Proyecto:** `bebidas_delivery_app` (`Bebidas Delivery`)  
**Fecha:** 6 de diciembre de 2026  
**Estado actual:** Prototipo funcional modular en memoria (13 módulos en `lib/features/`, diseño visual unificado `Bd*`, análisis estático limpio y suite de 688 pruebas en verde según el registro previo de `flutter test`).  
**Objetivo:** Identificar de forma integral todo lo que falta para desplegar la aplicación a **producción real** (Android, iOS y Web).

---

## 1. Resumen Ejecutivo

La arquitectura base del proyecto (Monolito Modular por características con capas `domain`, `application`, `infrastructure`, `presentation`, inyección de dependencias con `ServiceLocator` y sistema de diseño `AppColors` / `AppTypography` / `Bd*`) es sólida y mantiene una separación clara de responsabilidades.

Sin embargo, **la aplicación hoy es 100 % un prototipo en memoria**:

1. **No existe backend ni persistencia real:** `pubspec.yaml` únicamente incluye `flutter`, `cupertino_icons`, `geolocator`, `flutter_map` y `latlong2`. No hay cliente HTTP (`dio`/`http`), Firebase, Supabase, almacenamiento seguro local (`flutter_secure_storage`), base de datos local, variables de entorno (`.env`) ni SDK de notificaciones push. Todo lo que el usuario crea o modifica se pierde al cerrar la app.
2. **Seguridad y cumplimiento legal incompletos:** No hay verificación real de correo ni de teléfono, la recuperación de contraseña es una simulación visual, las contraseñas viven en texto plano en un `Map`, no existe verificación de edad **+18 años** (crítica al comercializar bebidas alcohólicas) y varias rutas operan sin guardias de sesión ni rol.
3. **Lógica de pagos incompleta:** Solo existen opciones de *Efectivo* y *Transferencia* como enums sin pasarela de cobro, sin validación de tarjetas, sin carga/verificación de comprobantes, sin cálculo de vuelto, sin estado de pago en `Order`, sin IVA/impuestos, sin facturación ni reembolsos/comisiones.
4. **Menús, perfiles y flujos desconectados o duplicados:** Existen módulos y pantallas duplicadas (`store_orders_page.dart`, `in_memory_order_repository.dart`, `in_memory_chat_repository.dart`, `delivery/` vs `delivery_offers/`), desajustes de IDs de demostración (`seed-client` vs `customer-demo`), botones desconectados (ej. mapa hacia catálogo), perfiles sin campos clave por rol ni eliminación de cuenta, y ausencia de inventario real, tracking GPS en vivo y panel administrativo.
5. **Configuración de plataformas en estado plantilla:** Android/iOS usan `com.example.bebidas_delivery_app`, falta el permiso `INTERNET` en el `AndroidManifest.xml` principal (fallará en builds `--release`), Android `release` firma con clave `debug`, e `Info.plist` tiene claves duplicadas y texto roto.

---

## 2. Bloqueadores Críticos (Imprescindibles antes de lanzar)

### 2.1 Backend, Persistencia y Limpieza de Duplicados

| Hallazgo | Evidencia observada en el código | Impacto en producción |
| :--- | :--- | :--- |
| **Todo vive en RAM** | `lib/main.dart` inicializa 11 módulos DI (`UsersDi`, `AuthDi`, `StoresProductsDi`, `LocationDi`, `CartDi`, `OrdersDi`, `ChatDi`, `EventServicesDi`, `PricingDi`, `DeliveryOffersDi`, `DeliveryDi`) todos respaldados por repositorios `InMemory*` o `Mock*`. | Al cerrar o reiniciar la app se pierden cuentas, sesiones, pedidos, carrito, conversaciones y calificaciones. |
| **Sin cliente API ni entorno** | `pubspec.yaml` (L30-40) no declara `http`, `dio`, `firebase_*`, `supabase_flutter`, `shared_preferences` ni `flutter_secure_storage`. No hay manejo de ambientes (`dev`/`staging`/`prod`). | Imposible conectar con base de datos remota, sincronizar entre roles (cliente-comercio-repartidor) o rotar llaves. |
| **Repositorios duplicados en `orders/`** | Existen dos `InMemoryOrderRepository`: `lib/features/orders/infrastructure/in_memory_order_repository.dart` (vacío, rechaza IDs duplicados) y `lib/features/orders/infrastructure/repositories/in_memory_order_repository.dart` (con 4 pedidos semilla y sobrescritura). `StoresProductsDi` se ejecuta antes que `OrdersDi` en `lib/main.dart` (L48 vs L51) y registra el segundo, dejando muerto al primero. | `ConfirmarCheckoutUseCase` y `ResolverAusenciaRepartidoresUseCase` llaman `createOrder(...)` para actualizar un pedido; al cambiar de repositorio fallará con `BusinessRuleFailure`. |
| **Repositorios duplicados en `chat/`** | `lib/features/chat/infrastructure/repositories/in_memory_chat_repository.dart` (usado por `ChatDi`) vs `lib/features/chat/infrastructure/in_memory_chat_repository.dart` (código legado sin usar). | Deuda técnica y riesgo de editar la implementación equivocada al migrar a Firestore/WebSockets/Supabase Realtime. |
| **Módulos de reparto duplicados y desconectados** | Coexisten `delivery/` (`MockDeliveryRepository`, usado por las rutas protegidas y paneles) y `delivery_offers/` (`InMemoryDeliveryNegotiationRepository`, huérfano sin llamadas desde `HomePage` ni `StoreOrdersPage`, con entidades duplicadas `DeliveryOffer` y `DeliveryRating`). Además, confirmar un pedido en `orders/` **no** llama a `CreateDeliveryRequestUseCase` de `delivery/`. | Un pedido confirmado por una licorería no genera automáticamente una solicitud visible para los repartidores reales. |
| **Desajuste de IDs semilla** | `MockAccounts.all` (`mock_auth_repository.dart` L101-138) crea sesiones con `seed-client` y `seed-store`, mientras que `InMemoryOrderRepository`, `MisPedidosPage` (`L36, 60, 82`), `InMemoryChatRepository` e `InMemoryDeliveryNegotiationRepository` usan `'customer-demo'` y `'store-001'`. | Al iniciar sesión con el usuario demo `cliente@demo.com` (`seed-client`), sus pantallas muestran listas vacías si consultan por `session.userId`. |

---

### 2.2 Autenticación, Validación de Correo/Teléfono, Seguridad y +18

#### Qué existe hoy
- `LoginPage` (`lib/features/auth/presentation/pages/login_page.dart`) y `RegisterPage` (`lib/features/auth/presentation/pages/register_page.dart`) llaman a `AuthController` -> `MockAuthRepository` (`lib/features/auth/infrastructure/mock_auth_repository.dart`).
- `MockAuthRepository` almacena contraseñas en texto plano en `_passwords` y genera un token ficticio `'mock-token-${user.id}'`.
- `AuthController.restoreSession()` existe, pero **nunca se invoca al iniciar la app** en `lib/main.dart` y `MockAuthRepository.getCurrentSession()` solo lee `_session` en RAM.

#### Qué hace falta para producción
1. **Validación y verificación real de correo electrónico:**
   - Hoy todas las pantallas (`LoginPage`, `RegisterPage`, `ForgotPasswordPage`) y casos de uso (`LoginUseCase`, `RegisterUseCase`) solo validan `!email.contains('@')` (acepta formatos inválidos como `a@b`).
   - Falta regex/validación RFC robusta en formulario **y verificación de propiedad del correo** mediante envío de código OTP o enlace de confirmación antes de activar la cuenta (`emailVerified` no existe en `AppUser` ni en `UserSession`).
2. **Recuperación de contraseña real:**
   - `ForgotPasswordPage` (`lib/features/auth/presentation/pages/forgot_password_page.dart` L37-48) es **100 % simulada en estado local** (`_sent = true`, `_attempts++`); `AuthRepository` ni siquiera define un método `resetPassword` o `confirmPasswordReset`.
   - Falta flujo real con backend (envío de correo con link/código, pantalla para ingresar nueva contraseña y expiración/rate-limiting del lado servidor).
3. **Verificación de teléfono (SMS / WhatsApp OTP):**
   - `RegisterPage` y `EditProfilePage` solo validan patrón numérico de 7 a 15 dígitos (`^\+?[0-9]{7,15}$`). Falta verificación OTP para evitar cuentas falsas y asegurar contacto en entregas.
4. **Verificación de mayoría de edad (+18) obligatoria por ley:**
   - Al vender alcohol, la verificación de edad es un requisito legal crítico. Actualmente `RegisterPage` (L293-313) solo muestra el texto informativo *"Verificación legal y edad mínima sujetas a la normativa vigente"* y un modal descriptivo, sin capturar **fecha de nacimiento**, sin checkbox vinculante de **+18 años** y sin validación de documento de identidad (cédula/DNI) en registro o al momento de la entrega.
5. **Seguridad de sesiones y control de acceso en rutas:**
   - `OrdersRoutes` (`/pedidos`, `/pedidos/estado`, `/pedidos/checkout`) y `DeliveryOffersRoutes` (`/entregas/negociacion`, `/entregas/historial`) **no están envueltas en `SessionGate` ni `RoleAccessGate`**, permitiendo acceso sin autenticación.
   - `WelcomePage` (`welcome_page.dart` L154-203) expone 7 accesos directos públicos hacia `/stores`, `/mapa`, `/eventos`, `/chat`, `/pedidos`, `/entregas/negociacion` (hardcodeado `'req-demo-01'`) y `/entregas/historial`.
   - `LoginPage` (`L215-257`) expone botones de acceso rápido con credenciales demo (`cliente@demo.com`, `comercio@demo.com`, `repartidor@demo.com`, `eventos@demo.com`). Todo esto debe ocultarse detrás de un flag de entorno (`kDebugMode` / flavor `dev`) o eliminarse en producción.
   - Falta manejo de **JWT + Refresh Token** almacenados en `flutter_secure_storage`, expiración de sesión, bloqueo ante cuentas desactivadas (`IdentityContract.isActive` hoy está hardcodeado en `true`) y cambio de contraseña autenticado.

---

### 2.3 Lógica de Pagos, Impuestos, Reembolsos y Facturación

#### Qué existe hoy
- `PaymentMethod` (`lib/features/orders/domain/entities/payment_method.dart`) define únicamente `cash` (*Efectivo*) y `transfer` (*Transferencia bancaria*).
- `OrderFlowService.registerPaymentMethod` (`order_flow_service.dart` L117-128) únicamente asigna el enum en memoria si el pedido no es terminal.
- `Order` (`order.dart` L65-83) suma `itemsSubtotal + missingContainersFee + deliveryFee` y considera listo el checkout con solo `paymentMethod != null`.

#### Qué hace falta para producción
1. **Pasarela de pagos real (Tarjetas / Billeteras / Botón de pago):**
   - No existe integración con ningún procesador (PayPhone, Kushki, Datafast, MercadoPago, Stripe, etc.), tokenización de tarjetas, 3D Secure ni manejo de webhooks de confirmación.
2. **Flujo completo para Transferencia Bancaria:**
   - Hoy elegir `PaymentMethod.transfer` no muestra los datos de cuenta bancaria destino (titular, banco, tipo/número de cuenta, RUC/cédula), no permite ingresar número de referencia ni **subir imagen del comprobante**, y el comercio no tiene un paso para **verificar/aprobar** el comprobante antes de despachar.
3. **Flujo completo para Pago en Efectivo:**
   - Falta campo *"¿Con cuánto pagas?"* (ej. billete de $20 / $50) y cálculo automático de **vuelto** para que el repartidor o comercio lleve cambio.
4. **Estados de transacción y consistencia:**
   - `Order` carece de `paymentStatus` (`pending`, `underReview`, `authorized`, `paid`, `failed`, `refunded`), `paymentReference`, `paidAt` y `transactionId`.
   - Hay inconsistencia en la UI cuando `paymentMethod == null`: `MisPedidosPage` muestra `'Pago pendiente'` y `PedidoEstadoPage` `'Pendiente de registrar'`, pero `NullablePaymentMethodExt.displayName` (`payment_method.dart` L28) devuelve `'Efectivo'` por defecto (lo cual oculta pedidos impagos en `OrdersHistoryPage` y `StoreOrderDetailCard`).
5. **Reembolsos y cancelaciones con cobro:**
   - `CancelOrderUseCase`, `RejectOrderUseCase` y `OrderFlowService.resolveNoDrivers` (que solo devuelve el texto `'Pedido cancelado. No se realizará ningún cobro de envío.'`) no ejecutan reversos ni reembolsos reales.
6. **Impuestos (IVA), Comisiones y Liquidaciones (`Payouts`):**
   - No se calcula IVA / impuestos locales ni se desglosa base imponible en `Cart.calculateTotals`, `CheckoutPage` u `Order.total`.
   - No existe lógica de comisión de la plataforma, retenciones ni billetera/liquidación de saldos para comercios y repartidores (en `DriverDashboardSection`, el repartidor solo ve una suma bruta de tarifas aceptadas).
7. **Facturación y Comprobantes:**
   - No se capturan datos de facturación del cliente (RUC/Cédula, razón social, correo fiscal, dirección) ni se generan recibos/facturas electrónicas descargables en PDF o enviadas por correo.

---

## 3. Brechas Funcionales Clave

### 3.1 Menús Completos, Navegación y Pantallas Desconectadas

| Problema detectado | Ubicación en código | Qué falta implementar |
| :--- | :--- | :--- |
| **Botón del mapa no abre el catálogo** | `MapaProximoPage` (`mapa_proximo_page.dart` L1084-1095) | Al tocar *"Ver Catálogo de Bebidas"* solo cierra el bottom sheet y muestra un `SnackBar('Comercio seleccionado: ...')`. Debe resolver el comercio real y navegar a `StoreCatalogPage`. |
| **Dos `StoreOrdersPage` diferentes** | `lib/features/stores/presentation/pages/store_orders_page.dart` vs `lib/features/orders/presentation/pages/store_orders_page.dart` | La versión en `stores/` (conectada a `/stores/orders` en `RoleBottomBar` y `StoreManagementPage`) solo permite *Aceptar* o *Rechazar* pedidos en `created`. La versión en `orders/` (abierta desde `HomePage` y `StoreDashboardSection`) tiene la progresión completa (`preparing`, `readyForPickup`, `readyForDelivery`, `delivered`). Hay que unificar en una sola pantalla/ruta. |
| **Navegación inferior sin estado y parcial** | `RoleBottomBar` (`role_bottom_bar.dart` L96-182) | Usa `Navigator.pushReplacement` / `pushNamed` en cada pestaña, destruyendo el estado de las pantallas. Además, `MisPedidosPage`, `OrdersHistoryPage` y todas las pantallas de `event_services/` no renderizan `RoleBottomBar`. No existe `Drawer` ni menú lateral para opciones secundarias. |
| **Pestaña "Cerca" vs Explorar comercios** | `RoleBottomBar` (`role_bottom_bar.dart` L104-105) | Para el Cliente, la pestaña `Cerca` abre únicamente el mapa (`LocationRoutes.mapa`). `ClientStoresPage` (`/stores/explore`) queda oculta tras tarjetas en `HomePage` o carrito vacío; faltan rutas nombradas para `StoreCatalogPage`, `ProductDetailPage` y `OrderSummaryPage` (carrito). |
| **Acceso al Carrito incompleto** | `ClientStoresPage`, `StoreCatalogPage`, `ProductDetailPage` | `HomePage` y `RoleBottomBar` no muestran un ícono/badge persistente del carrito activo. Además, `StoreCatalogPage` (L96, L183) muestra las unidades globales del carrito sin indicar si pertenecen a otro comercio (RN07). |
| **Módulos sin rutas registradas** | `lib/main.dart` (L32-42) | `cart`, `products`, `pricing`, `returnable_containers` y `users` no tienen `FeatureRouteModule` en `AppRouter`, impidiendo deep links y navegación uniforme por nombre. |
| **Menús y pantallas faltantes en la app** | General | Faltan pantallas esenciales: **Onboarding**, **Verificación de correo/teléfono**, **Centro de Ayuda / Soporte / FAQ**, **Términos y Condiciones / Política de Privacidad**, **Configuración de cuenta y seguridad**, **Libreta de direcciones**, **Métodos de pago guardados**, **Favoritos**, y **Panel de Administración / Moderación**. |

---

### 3.2 Perfiles Completos por Rol

Actualmente `AppUser` (`lib/features/users/domain/entities/app_user.dart`) solo tiene `id`, `email`, `name`, `phoneNumber`, `role`, `createdAt`, y `EditProfilePage` (`edit_profile_page.dart`) únicamente permite editar nombre y teléfono.

#### Faltantes transversales (todos los roles)
- **Foto de perfil / Avatar real:** `BdAvatar` (`lib/core/widgets/bd_avatar.dart`) solo dibuja iniciales. No hay `avatarUrl` en `AppUser`, ni selector de cámara/galería (`image_picker`), ni almacenamiento en la nube (S3 / Firebase Storage / Supabase Storage).
- **Gestión de seguridad desde perfil:** No hay cambio de contraseña, actualización de correo con re-verificación, ni gestión de sesiones activas.
- **Eliminación / desactivación de cuenta:** Requisito obligatorio en Apple App Store y Google Play Store. `UserRepository` y `AuthRepository` no tienen métodos para eliminar o anonimizar la cuenta del usuario.

#### Faltantes específicos por rol
1. **Cliente (`UserRole.client`):**
   - **Libreta de direcciones persistente:** En `ProfilePage` (`profile_page.dart` L39, L311), `_savedDestination` se guarda **únicamente en memoria del `State` del widget** y se pierde al cambiar de pestaña o pantalla. Debe persistirse en backend con múltiples direcciones (Casa, Trabajo, alias, referencias, coordenadas).
   - **Métodos de pago guardados** (tarjetas tokenizadas) y **datos de facturación** (RUC/Cédula, razón social).
   - **Historial de pedidos unificado** (hoy coexisten `OrdersHistoryPage` y `MisPedidosPage` con filtros e IDs distintos) y **tiendas/productos favoritos**.
2. **Comercio / Licorería (`UserRole.store`):**
   - **Datos legales y verificación:** `Store` (`lib/features/stores/domain/entities/store.dart`) no tiene RUC, razón social, permiso de funcionamiento / patente municipal de venta de licores, estado de verificación (`pendingReview`, `approved`, `suspended`) ni cuenta bancaria para liquidaciones.
   - **Aislamiento de propiedad:** `StoreManagementPage`, `StoreConfigPage` y `stores/StoreOrdersPage` hacen fallback a `stores.first` cuando `ownerId != session.userId` y muestran un selector desplegable de todos los comercios registrados; en producción un comercio solo debe administrar sus propias sucursales.
   - **Horarios automáticos:** `Store.openingHours` es un mapa de texto pasivo que nunca actualiza `Store.isOpen` automáticamente según día y hora actual.
3. **Repartidor (`UserRole.driver`):**
   - **No existe entidad de perfil de repartidor:** `DriverDashboardSection` solo consulta `DriverStatus`, historial y calificaciones.
   - Faltan: **documento de identidad**, **licencia de conducir vigente**, **tipo de vehículo** (moto/bici/auto), **placa/matrícula**, póliza/SOAT, foto del vehículo, verificación/aprobación administrativa, zona de trabajo y cuenta bancaria para retiros/pagos.
4. **Proveedor de Eventos (`UserRole.eventProvider`):**
   - **No existe entidad de perfil del proveedor:** Solo existen fichas individuales (`FichaServicio`). Falta perfil comercial (nombre de empresa, RUC, descripción, portafolio/galería de eventos, cobertura geográfica, estado de verificación y disponibilidad en calendario).

---

### 3.3 Catálogo, Inventario, Precios y Envases Retornables

- **Categorías, atributos y búsqueda real:** `Product` (`lib/features/products/domain/entities/product.dart`) no tiene `category` (cervezas, vinos, destilados, combos, hielo, snacks), `brand`, `alcoholPercentage` ni `volumeMl`. En `ClientStoresPage` (L218), el buscador dice *"Buscar comercios o bebidas..."*, pero `_filteredStores` (L122-140) **solo busca en nombre, descripción y dirección de tienda**, nunca en `ProductRepository`.
- **Imágenes de tiendas y productos sin mostrar al cliente:** Aunque `StoreConfigPage` y `ProductEditorPage` aceptan `imageUrl` como texto, `ClientStoresPage`, `StoreCatalogPage` y `ProductDetailPage` muestran iconos estáticos (`Icons.storefront_outlined`, `Icons.local_drink_outlined`). Falta subida real de imágenes y renderizado con caché y placeholder.
- **Control de inventario / stock:** `Product` solo tiene `bool isAvailable`. No hay `stockQuantity`, ni descuento al confirmar pedido, ni reserva temporal al pagar, ni reposición al cancelar/rechazar, ni control de concurrencia cuando dos clientes compran la última unidad.
- **Integración incompleta del carrito, precios y envases:**
  - `OrderSummaryPage` (L52-54, L120-157) arranca con dirección hardcodeada y su botón demo carga ítems para `'store-licorera-central'` (tienda que no existe en `seedClientDemoStoresIfEmpty`).
  - `OrderSummaryPage._submitOrder` y `CreateOrderUseCase` **no validan disponibilidad** (`ValidarDisponibilidadCompraUseCase` está registrado en `PricingDi` pero sin uso en UI) ni verifican que `Store.isOpen` y `Product.isAvailable` sean `true`, y crean el pedido con `deliveryFee = 0.0` delegando el cálculo de envío a `CheckoutPage` *después* de creado.
  - `QuantityPricingService.validateTiers` valida `product.quantityTiers` pero ignora `product.priceRules` (que es lo que edita `ProductEditorPage`), y `SaveProductUseCase` permite reglas con precio `0` o mayor al `basePrice` en contradicción con `QuantityPricingService`.
  - `ContainerFeeCalculator` sigue sin integrarse; `Cart.calculateTotals` usa un único entero global `returnedContainers` sin detalle por tipo de envase ni verificación física al entregar.

---

### 3.4 Ciclo de Pedidos, Reparto, Mapas, Chat, Notificaciones, Eventos y Reseñas

1. **Contradicciones en el flujo de Pedidos (`orders/`):**
   - `PedidoEstadoPage` (vista del cliente, L313-334) muestra botones *"Confirmar pedido"* y *"Buscar repartidor"*, permitiendo al cliente confirmar su propio pedido y saltar la validación del comercio (violando la regla de negocio **RN01**).
   - `OrderFlowService.resolveNoDrivers` exige `OrderStatus.lookingForDriver`, mientras que `Order.useAlternativeDeliveryMethod` y `OrderDeliveryAlternativesUseCase` exigen `OrderStatus.noDriversAvailable` (las dos pantallas reaccionan a estados opuestos).
   - `Order._canTransitionTo` y `OrderFlowService.transition` difieren sobre si `pickedUp` y `driverAssigned` pueden pasar a `cancelled`.
   - `OrderDeliveryContract` no tiene implementación concreta ni registro en DI.
2. **Reparto y Tracking GPS en tiempo real (`delivery/`):**
   - `DeliveryRequestDetailPage` (L685-688) muestra un recuadro con el texto `'Mapa ilustrativo · sin GPS real'`.
   - No existe transmisión continua de ubicación (`Geolocator.getPositionStream`) ni ubicación en segundo plano del repartidor hacia el cliente/comercio.
   - No existe **prueba de entrega** (código PIN/OTP dado al cliente, foto de entrega o firma digital) para evitar fraudes o entregas erróneas; hoy un toque en `"Confirmar entrega al cliente"` cierra el pedido sin validación.
   - Los repartidores no reciben solicitudes en tiempo real (dependen de recarga manual).
3. **Mapas y Geocodificación (`location/`):**
   - `GeolocatorLocationRepository._seedStores` hardcodea 5 comercios de Manta (`store-001`..`005`) e inventa 5 tiendas ficticias relativas si el usuario está a más de 25 km; está completamente desconectado de `StoreRepository`.
   - No hay **geocoding ni reverse-geocoding**: ingresar una dirección manual en `MapaProximoPage` siempre cae a una coordenada fija en Manta (`-0.9676534, -80.7088841`), y mover el pin en `SeleccionarDestinoEntregaPage` no actualiza el texto de la dirección (que además sugiere 7 calles fijas de Manta).
   - Distancia y ETA usan Haversine en línea recta (`10 + km * 3` min), sin rutas reales por calles (OSRM / Google Directions / Mapbox).
   - Los mapas usan directamente `https://tile.openstreetmap.org/{z}/{x}/{y}.png` sin widget de atribución obligatorio de OpenStreetMap, sin caché de tiles y con `userAgentPackageName: 'com.example.bebidas_delivery_app'` (riesgo de bloqueo por política de uso de tiles de OSM en producción).
4. **Chat y Notificaciones (`chat/` y `notifications/`):**
   - El chat es local en memoria y mantiene un botón de prueba `'Simular mensaje entrante'` en `ChatPage`.
   - **Push Notifications inexistentes:** No hay Firebase Cloud Messaging (FCM), APNs ni `flutter_local_notifications`. Sin push, comercios no se enteran de pedidos nuevos, repartidores no ven ofertas nuevas y clientes no reciben cambios de estado con la app cerrada.
   - `NotificationsController` guarda `_readIds` en memoria por instancia y se destruye al salir de `NotificationsPage` (se pierden los leídos), y `BdTopBar` no muestra el contador de no leídas en `HomePage` ni `ProfilePage`.
5. **Servicios de Eventos y Calificaciones (`event_services/` y `ratings/`):**
   - En eventos, `ConsultaServicioRepository` no tiene métodos para que el proveedor responda con una cotización formal ni para que el cliente la acepte/rechace; el botón `"Llamar"` en `DetalleFichaPage` solo muestra un `SnackBar`; no hay reservas, fechas ocupadas, contratos ni pagos de anticipos.
   - En calificaciones, `RatingRepository` únicamente soporta calificar repartidores; **no existen reseñas ni calificaciones para comercios, productos ni proveedores de eventos**.

---

## 4. Preparación Técnica de Plataformas y Despliegue

| Plataforma | Problema detectado | Archivo y línea | Acción requerida |
| :--- | :--- | :--- | :--- |
| **Android** | `namespace` y `applicationId` de plantilla (`com.example.bebidas_delivery_app`) | `android/app/build.gradle.kts:8,19`, `MainActivity.kt:1` | Definir ID único de dominio propio (ej. `com.tuempresa.bebidasdelivery`) y actualizar paquete Kotlin. |
| **Android** | **Falta permiso `INTERNET`** en manifest principal (solo está en `debug/` y `profile/`) | `android/app/src/main/AndroidManifest.xml:1-4` | Agregar `<uses-permission android:name="android.permission.INTERNET" />` o los mapas y APIs fallarán en `--release`. |
| **Android** | Firma `release` usa `signingConfigs.getByName("debug")` | `android/app/build.gradle.kts:32-38` | Generar `keystore` de producción, configurar `key.properties` fuera de Git y firmar `release`. |
| **Android** | Nombre visible `bebidas_delivery_app` e icono por defecto; falta `POST_NOTIFICATIONS` | `AndroidManifest.xml:6-8` | Cambiar `android:label`, generar iconos adaptativos reales y añadir permisos de notificaciones (Android 13+). |
| **iOS** | Bundle ID plantilla (`com.example.bebidasDeliveryApp`) y sin Team/Signing de distribución | `ios/Runner.xcodeproj/project.pbxproj:470,528,567,589` | Configurar Bundle Identifier propio, Apple Developer Team y perfiles de provisioning. |
| **iOS** | Clave `NSLocationWhenInUseUsageDescription` **duplicada** (con mojibake `ubicaciÃ³n`) y permiso `Always` declarado sin uso en segundo plano | `ios/Runner/Info.plist:5-8,15-16` | Eliminar la clave duplicada, corregir codificación UTF-8 y revisar permisos reales (solo `WhenInUse` o implementar background real para repartidores). |
| **iOS** | Sin configuración de Push (`UIBackgroundModes` / APNs) ni Deep Links (`CFBundleURLTypes`) | `ios/Runner/Info.plist`, `AppDelegate.swift` | Habilitar capacidades Push Notifications / Associated Domains en Xcode. |
| **Web** | Título, manifest y descripción de plantilla (`"A new Flutter project."`, color `#0175C2`) | `web/index.html:21,26,32`, `web/manifest.json:2-8` | Actualizar branding, metadatos SEO/PWA, colores del tema e iconos. |
| **Assets / Fuentes** | `AppTypography` declara `fontFamily: 'Inter'`, pero `pubspec.yaml` no incluye archivos de fuente ni carpeta `assets/` | `lib/app/theme/app_typography.dart`, `pubspec.yaml:67-96` | Incluir fuentes `Inter` en `assets/fonts/` o usar `google_fonts`, además de splash screen e iconos propios. |
| **Observabilidad y Backoffice** | Sin Crashlytics/Sentry, Analytics ni Panel Administrativo Web | Proyecto completo | Integrar monitoreo de errores en producción y construir un panel admin (aprobar comercios/repartidores, moderar reseñas, gestionar disputas y liquidaciones). |

---

## 5. Hoja de Ruta Recomendada hacia Producción

Para llegar a producción en poco tiempo de forma ordenada y sin romper el trabajo ya logrado:

### Fase 1: Cimientos, Backend y Seguridad (Prioridad Crítica)
1. Elegir e integrar el backend real (recomendado por velocidad de salida: **Supabase** o **Firebase + Cloud Functions**, o API REST propia) con configuración por entornos (`dev` / `prod`).
2. Implementar autenticación real: registro con **verificación de correo**, **OTP de teléfono**, **recuperación de contraseña real**, persistencia segura de sesión (`flutter_secure_storage`) y **validación obligatoria de edad +18**.
3. Envolver `OrdersRoutes` y `DeliveryOffersRoutes` en `SessionGate`/`RoleAccessGate`, eliminar/proteger botones demo de `LoginPage` y `WelcomePage`, y unificar los IDs de usuario/tienda.
4. Resolver duplicados técnicos: consolidar `InMemoryOrderRepository`, `InMemoryChatRepository`, `StoreOrdersPage`, y decidir si `delivery_offers/` se fusiona en `delivery/` o se retira.

### Fase 2: Pagos, Menús Completos, Perfiles y Negocio Core
1. **Pagos:** Integrar pasarela de pagos local (tarjeta/botón de pago), flujo completo de comprobante para transferencia bancaria, declaración de monto/vuelto para efectivo, `PaymentStatus` en `Order`, cálculo de impuestos/IVA, comisiones y generación de comprobantes/recibos.
2. **Perfiles:** Persistir libreta de direcciones y métodos de pago del cliente; agregar RUC, licencia de licores, cuenta bancaria y validación de propietario para comercios; agregar perfil/licencia/vehículo para repartidores; implementar subida de avatar y **eliminación de cuenta**.
3. **Menús y Catálogo:** Agregar `Drawer` o navegación con estado (`IndexedStack`), conectar mapa -> catálogo, completar categorías/búsqueda global de bebidas, renderizar imágenes reales, habilitar control de stock real, integrar `ValidarDisponibilidadCompraUseCase` en checkout y corregir las discrepancias de estados de pedido (`RN01` y `noDriversAvailable`).

### Fase 3: Tiempo Real, Mapas, Notificaciones y Eventos
1. Configurar **Push Notifications (FCM + APNs + `flutter_local_notifications`)** para cambios de pedido, nuevas ofertas de reparto y mensajes de chat.
2. Conectar creación automática de `DeliveryRequest` al confirmar un pedido en tienda, tracking GPS en tiempo real del repartidor y confirmación de entrega mediante **PIN/OTP o fotografía**.
3. Conectar `LocationRepository` con las tiendas reales de `StoreRepository`, integrar geocoding/reverse-geocoding real, atribución OSM / proveedor de mapas comercial y rutas reales.
4. Completar flujo de cotizaciones/reservas en `event_services/` y ampliar `ratings/` a comercios, productos y proveedores.

### Fase 4: Hardening, Legal y Despliegue a Tiendas
1. Cambiar `applicationId` / `PRODUCT_BUNDLE_IDENTIFIER` fuera de `com.example.*`, añadir `INTERNET` en `AndroidManifest.xml`, corregir `Info.plist`, configurar firma Release (Keystore + Apple Certificates) y actualizar iconos/splash/fuentes.
2. Agregar Términos y Condiciones, Política de Privacidad (requerida por tiendas), aviso legal de consumo responsable de alcohol (+18) e integrar **Sentry / Firebase Crashlytics**.
3. Ejecutar pruebas end-to-end en dispositivos físicos Android/iOS con datos reales antes de publicar en Google Play Store y Apple App Store.
