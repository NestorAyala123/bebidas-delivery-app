# Supabase — Bebidas Delivery

## Estructura

```
supabase/
  migrations/
    00001_initial_schema.sql                 Tablas, tipos, relaciones y trigger +18
    00002_indexes_and_atomic_assignment.sql  Índices, accept_delivery_offer y update_order_status
    00003_rls_policies.sql                   Row Level Security y trigger de Auth
    00004_security_test_plan.sql             Plan de pruebas SQL (no aplicar en producción)
  README.md                                  Este documento
```

---

## Orden de aplicación

Las migraciones se aplican en orden numérico. Cada una depende de la anterior.

1. `00001` — extensiones, tipos, tablas, constraints y trigger `enforce_minimum_age`
2. `00002` — índices, función `accept_delivery_offer` (corregida), `update_order_status` (con autorización)
3. `00003` — RLS, trigger `handle_new_user`
4. `00004` — **NO aplicar**: es el plan de pruebas SQL de seguridad

**Cómo aplicar en Supabase Dashboard:**
1. Ir a *SQL Editor* en el panel del proyecto `bebidas-delivery`.
2. Abrir cada archivo en orden (00001 → 00002 → 00003), pegar el contenido y ejecutar.
3. Verificar que no hay errores antes de continuar con el siguiente.
4. El archivo 00004 se ejecuta manualmente en un entorno de pruebas, no en producción.

**Cómo aplicar con Supabase CLI (cuando esté configurado):**
```bash
supabase db push
```
supabase db push
```

---

## Relaciones y cardinalidades

```
auth.users (1) ──── (1) profiles
profiles   (1) ──── (N) stores               [owner_id]
stores     (1) ──── (N) products             [store_id]
profiles   (1) ──── (N) orders               [customer_id]  ← el cliente
stores     (1) ──── (N) orders               [store_id]     ← el comercio
orders     (1) ──── (N) order_items          [order_id] CASCADE
orders     (1) ──── (N) order_status_history [order_id] CASCADE
orders     (1) ──── (1) delivery_requests    [order_id] activo (índice UNIQUE parcial)
delivery_requests (1) ── (N) delivery_offers [delivery_request_id] CASCADE
delivery_requests (N) ── (1) profiles        [assigned_driver_id] ← repartidor
orders     (1) ──── (1) payment_records      [order_id] UNIQUE
payment_records   (N) ── (1) profiles        [submitted_by]  ← repartidor
payment_records   (N) ── (1) profiles        [verified_by]   ← comercio
conversations  (N) ── (N) profiles           via conversation_participants
conversations  (1) ──── (N) chat_messages    [conversation_id] CASCADE
delivery_requests (1) ── (1) ratings         [delivery_request_id] UNIQUE
```

---

## Correspondencia Dart ↔ SQL

| Entidad Dart | Tabla SQL | Notas |
|---|---|---|
| `AppUser` / `IdentityContract` | `profiles` | `id = auth.users.id` |
| `UserRole` (enum) | `user_role` (PG ENUM) | Valores en snake_case |
| `Store` | `stores` | `ownerId → owner_id` |
| `Product` | `products` | `quantityTiers` y `priceRules` como JSONB (RN04) |
| `Order` | `orders` | `paymentStatus` añadido; `total` con CHECK de integridad |
| `OrderItem` | `order_items` | `frozenUnitPrice → frozen_unit_price` (RN08) |
| `OrderStatus` (enum) | `order_status` (PG ENUM) | Valores en snake_case |
| `OrderStatusChange` | `order_status_history` | Inmutable; INSERT solo via función |
| `DeliveryRequest` | `delivery_requests` | `agreedFareInCents → agreed_fare_cents` |
| `DeliveryStatus` (enum) | `delivery_status` (PG ENUM) | |
| `DeliveryOffer` (delivery/) | `delivery_offers` | Importes en centavos enteros |
| `OfferStatus` (enum) | `offer_status` (PG ENUM) | |
| `Driver` | `profiles` WHERE `role = 'driver'` | No tabla separada; estado en delivery_requests activas |
| `DriverStatus` (enum) | Inferido de `delivery_requests` activas | Ver nota sobre DriverStatus |
| `PaymentMethod` (enum) | `payment_method` (PG ENUM) | `cash`, `transfer` |
| `Conversation` | `conversations` | |
| `ConversationParticipant` | `conversation_participants` | |
| `ChatMessage` | `chat_messages` | |
| `Rating` | `ratings` | |
| `ReturnableContainer` | Campo en `products` | `is_returnable_container`, `container_deposit_price` |
| `PriceRule` | JSONB en `products.price_rules` | Embebido; evita JOIN para lectura de catálogo |
| `QuantityPricingTier` | JSONB en `products.quantity_tiers` | Mismo motivo |

---

## Decisiones de diseño

### DriverStatus no tiene tabla propia
El estado operativo del repartidor (`available`, `busy`, `offline`) se infiere de sus
`delivery_requests` activas en lugar de guardarse en un campo separado. Un repartidor
está `busy` si tiene una `delivery_request` con `status IN ('driver_assigned',
'arrived_at_store', 'picked_up', 'on_the_way')` y `assigned_driver_id = id`.
Esto evita desincronización entre el campo y la realidad de la asignación.
Si se necesita un `driver_status` explícito para presencia (online/offline), se puede
agregar como campo a `profiles` sin romper el esquema actual.

### PriceRule y QuantityPricingTier como JSONB
Embeber los tramos de precio en el producto evita dos JOINs adicionales en cada
lectura del catálogo. Las reglas de negocio RN04 se aplican en el dominio Dart antes
de persistir; PostgreSQL solo guarda el resultado. Si en el futuro se necesitan
consultas analíticas sobre los tramos, se pueden extraer a tablas propias sin
cambiar el esquema principal.

### UNIQUE parcial en delivery_requests
```sql
CREATE UNIQUE INDEX idx_one_active_delivery_per_order
    ON delivery_requests(order_id)
    WHERE status NOT IN ('delivered', 'cancelled');
```
Un pedido puede tener múltiples solicitudes a lo largo del tiempo
(si la primera se cancela), pero solo una activa simultáneamente.
Este índice lo garantiza sin lógica de aplicación.

### accept_delivery_offer como SECURITY DEFINER
La función usa `FOR UPDATE` para bloquear la fila de la solicitud, garantizando
atomicidad incluso ante llamadas concurrentes. `SECURITY DEFINER` permite bypassar
las políticas RLS internas durante la ejecución sin exponer la clave `service_role`
al cliente Flutter. Flutter llama a la función con `supabase.rpc(...)` usando la
clave `anon`, y la función valida autorización internamente.

### payment_records: separado de orders
El pago es un proceso asíncrono que ocurre después de la entrega. Mantenerlo
en una tabla separada permite el ciclo `submitted → underReview → paid/rejected`
sin modificar el pedido directamente. La columna `orders.payment_status` se
actualiza en sincronía mediante trigger o función (a implementar en B.3).

### Trigger handle_new_user
Supabase Auth no crea automáticamente una fila en `profiles`. El trigger
`on_auth_user_created` lo hace al registrar el usuario, tomando `name` y `role`
de `raw_user_meta_data`. Flutter debe pasar estos datos en el momento del registro.

---

## Reglas de negocio protegidas en SQL

| Regla | Mecanismo SQL |
|---|---|
| RN01: comercio confirma antes de buscar repartidor | `delivery_requests` solo la crea el comercio (RLS); la función `accept_delivery_offer` verifica que el pedido esté confirmado |
| RN02: modalidades de entrega del comercio | `CHECK store_must_have_delivery_option` en `stores` |
| RN04: precios por volumen | JSONB `quantity_tiers` + `price_rules` en `products` |
| RN05: depósito de envases faltantes | `is_returnable_container` y `container_deposit_price` en `products`; `container_deposit_price` en `order_items` (congelado) |
| RN07: carrito de un solo comercio | `orders.store_id` NOT NULL; los `order_items` heredan via FK |
| RN08: precios congelados | `order_items.frozen_unit_price` y `product_name` inmutables tras INSERT |
| Sin asignación doble | `UNIQUE INDEX idx_one_active_delivery_per_order` + `FOR UPDATE` en `accept_delivery_offer` |
| Pago confirmado solo por comercio | RLS `payment_records: comercio verifica`: solo el `owner_id` del store puede mover a `paid` |
| Referencia de transferencia ≠ pago confirmado | `status = 'submitted'` al crear; solo el comercio mueve a `paid` (RLS) |
| Calificación única por entrega | `UNIQUE (delivery_request_id)` en `ratings` |
| Cliente no califica su propia entrega | `CHECK customer_id <> driver_id` en `ratings` |
| Rol de usuario no modificable por el propio usuario | RLS `profiles: actualizar propio` con `WITH CHECK (role = current_role)` |

---

## Políticas RLS por tabla

| Tabla | Operación | Actor | Condición |
|---|---|---|---|
| `profiles` | SELECT | Usuario | `id = auth.uid()` |
| `profiles` | UPDATE | Usuario | `id = auth.uid()` y rol no cambia |
| `stores` | SELECT | Autenticado | `is_active = true` |
| `stores` | SELECT | Dueño | `owner_id = auth.uid()` |
| `stores` | INSERT/UPDATE | Dueño | `owner_id = auth.uid()` y `role = 'store'` |
| `products` | SELECT | Autenticado | `is_available = true` |
| `products` | SELECT/UPDATE/INSERT | Dueño | via `stores.owner_id` |
| `orders` | SELECT | Cliente | `customer_id = auth.uid()` |
| `orders` | SELECT | Comercio | via `stores.owner_id` |
| `orders` | SELECT | Repartidor | via `delivery_requests.assigned_driver_id` |
| `orders` | INSERT | Cliente | `customer_id = auth.uid()` y `role = 'client'` |
| `order_items` | SELECT/INSERT | Heredado | Via `orders` del pedido padre |
| `delivery_requests` | SELECT | Cliente/Comercio/Repartidor | Según su relación con la solicitud |
| `delivery_requests` | INSERT | Comercio | Via `stores.owner_id` |
| `delivery_requests` | UPDATE | Repartidor | Solo si es el `assigned_driver_id` |
| `delivery_offers` | SELECT | Driver/Cliente/Comercio | Según su relación |
| `delivery_offers` | INSERT | Repartidor | `driver_id = auth.uid()` y `role = 'driver'` |
| `delivery_offers` | UPDATE | Nadie directo | Via función `accept_delivery_offer` |
| `payment_records` | SELECT | Cliente/Comercio/Repartidor | Según su relación con el pedido |
| `payment_records` | INSERT | Repartidor asignado | `submitted_by = auth.uid()` y es el `assigned_driver_id` |
| `payment_records` | UPDATE | Comercio | Solo estados `under_review`, `paid`, `rejected` |
| `conversations` | SELECT | Participante | Via `conversation_participants` |
| `chat_messages` | SELECT/INSERT | Participante | Via `conversation_participants` |
| `ratings` | INSERT | Cliente | `customer_id = auth.uid()` y entrega `delivered` |

---

## Riesgos y decisiones pendientes

1. **Verificación +18**: `profiles.date_of_birth` está definido pero la validación
   de que el usuario tiene 18 o más se debe aplicar en Flutter (al registrar) y
   también en una función o trigger PostgreSQL al crear pedidos de un cliente
   cuya fecha de nacimiento indique minoría de edad. Esta validación no está
   implementada todavía y es un bloqueador legal.

2. **Supabase Realtime**: Las tablas `orders`, `delivery_requests` y `chat_messages`
   necesitan habilitarse para Realtime en el Dashboard de Supabase
   (*Database → Replication*). Esto no se hace en SQL sino en la configuración
   del proyecto.

3. **Supabase Storage**: Los comprobantes de transferencia (`payment_records.voucher_url`)
   requieren un bucket en Supabase Storage con políticas de acceso restringido.
   Se define en B.3 junto con la implementación de la subida de archivos.

4. **Función accept_delivery_offer y store_id**: ~~Decisión pendiente.~~
   **RESUELTO en B.2.1**: La función ya no acepta `p_requester_id` como parámetro.
   Usa `auth.uid()` directamente y resuelve `stores.owner_id` via JOIN interno.

5. **Emails de verificación**: Supabase Auth maneja la verificación de correo.
   El campo `profiles.email_verified` se debe sincronizar con `auth.users.email_confirmed_at`
   mediante un trigger adicional (a implementar en B.3).

6. **Eliminación de cuenta**: `profiles FOR DELETE` está bloqueado por RLS.
   La eliminación real requiere una función `SECURITY DEFINER` que borre el
   usuario de `auth.users` (en cascada a `profiles`) previa re-autenticación.
   Esto se implementa en la etapa de autenticación (B.3).

---

## Correcciones aplicadas en B.2.1

### C1 — `accept_delivery_offer`: autorización real via `auth.uid()`

**Problema original**: la función aceptaba `p_requester_id` como parámetro UUID
y comparaba ese valor con `delivery_requests.store_id` (UUID de tienda, no de persona).
Un atacante podía pasar el UUID de cualquier otro usuario como `p_requester_id`.

**Corrección**:
- Eliminado el parámetro `p_requester_id`.
- La función obtiene la identidad del llamante de `auth.uid()` directamente.
  Supabase propaga el JWT del usuario al contexto de la función incluso siendo
  `SECURITY DEFINER`.
- La autorización resuelve `store_id → stores.owner_id` via JOIN interno.
- Añadido `SET search_path = public` para evitar ataques de path injection.

**Firma anterior**: `accept_delivery_offer(p_offer_id uuid, p_requester_id uuid)`  
**Firma corregida**: `accept_delivery_offer(p_offer_id uuid)`

**Impacto en Flutter**: la llamada RPC cambia de:
```dart
supabase.rpc('accept_delivery_offer', params: {
  'p_offer_id': offerId,
  'p_requester_id': userId,   // ELIMINADO — era el problema
})
```
a:
```dart
supabase.rpc('accept_delivery_offer', params: {
  'p_offer_id': offerId,
})
```
Flutter no pasa la identidad; Supabase la toma del token JWT de la sesión activa.

### C2 — `update_order_status`: autorización real via `auth.uid()`

**Problema original**: el parámetro `p_actor_id` se declaraba pero nunca se
usaba. Cualquier usuario autenticado podía cambiar el estado de cualquier pedido.

**Corrección**:
- Eliminado `p_actor_id`.
- La función determina la identidad del llamante de `auth.uid()`.
- Validación por estado de destino:
  - Estados del comercio (`confirmed`, `rejected`, `preparing`, etc.): requiere ser el `owner_id` de la tienda.
  - `cancelled`: el cliente o el comercio.
  - Estados del repartidor (`driver_assigned`, `in_delivery`, `delivered`): requiere ser el `assigned_driver_id`.
- Añadido `SET search_path = public`.

### C3 — Validación +18 en PostgreSQL

**Problema original**: `date_of_birth` existía como columna opcional sin
ninguna validación de servidor.

**Corrección** (en 00001):
- Trigger `profiles_enforce_minimum_age` (`BEFORE INSERT OR UPDATE`).
- Obligatoriedad de `date_of_birth` para `role = 'client'`.
- Cálculo exacto con `age(CURRENT_DATE, date_of_birth)` (considera día y mes, no solo año).
- Bloqueo de eliminación de fecha ya registrada (`age_immutable`).
- Bloqueo de fechas futuras y de más de 120 años.
- Independiente de la UI Flutter: se aplica en PostgreSQL para cualquier ruta de escritura.

**Integración con Supabase Auth**: Flutter debe pasar `date_of_birth` en
`raw_user_meta_data` al registrar, y la función `handle_new_user` la escribe
en `profiles`. Alternativamente, el perfil se completa en un paso posterior al
registro. El trigger valida en ambos casos.

### C4 — `stores: actualizar propio`: self-reference eliminada

**Problema**: `WITH CHECK (owner_id = (SELECT owner_id FROM stores WHERE id = stores.id))`
leía la fila *nueva* (ya modificada) en lugar de la *actual*, haciendo la
restricción inefectiva contra cambios de `owner_id`.

**Corrección**: eliminada la subconsulta. `WITH CHECK (owner_id = auth.uid())`
es suficiente: `USING` ya exige que la fila actual tenga `owner_id = auth.uid()`,
y `WITH CHECK` exige que la fila resultante también lo tenga.

### C5 — `payment_records: comercio verifica`: self-reference en status

**Problema**: la subconsulta `SELECT status FROM payment_records WHERE id = payment_records.id`
dentro de `WITH CHECK` leía el estado ya actualizado, no el anterior.

**Corrección**: el bloqueo de modificar pagos ya `paid` se mueve a `USING`:
`AND status <> 'paid'`. `USING` evalúa la fila *antes* del UPDATE, que es
exactamente el comportamiento correcto.

### C6 — `delivery_requests: repartidor actualiza estado`: columnas restringidas

**Problema**: la política `WITH CHECK` anterior no impedía que el repartidor
modificara `customer_id`, `store_id`, `order_id` o `agreed_fare_cents`.

**Corrección**: `WITH CHECK` limita el `status` resultante a únicamente los
estados de ejecución operativa (`arrived_at_store`, `picked_up`, `on_the_way`,
`delivered`). Los campos de identidad y tarifa los protege la función
`accept_delivery_offer` (único punto de escritura para esos campos).

---

## Limitación de pruebas

Las pruebas de seguridad (00004) son casos SQL reproducibles documentados pero
**no ejecutados** contra una instancia real. No hay `psql` ni Docker disponibles
en este entorno de trabajo. Las pruebas deben correrse en el proyecto Supabase
de desarrollo antes de aplicar las migraciones en producción, siguiendo las
instrucciones del archivo `00004_security_test_plan.sql`.
