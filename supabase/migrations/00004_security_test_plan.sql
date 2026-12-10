-- =============================================================================
-- MIGRACIÓN 00004: Plan de pruebas de seguridad RLS
-- =============================================================================
-- PROPÓSITO: Documento ejecutable, NO para aplicar en producción.
--            Ejecutar en un proyecto Supabase de pruebas aislado con datos
--            de test conocidos. Ninguna sentencia aquí modifica el esquema.
--
-- CÓMO EJECUTAR:
--   1. Crear usuarios de prueba en Supabase Auth (Dashboard → Authentication).
--   2. Anotar los UUIDs generados en las variables de la sección "SETUP".
--   3. En SQL Editor, ejecutar cada bloque SET LOCAL / consulta por separado.
--   4. Verificar que el resultado coincide con el esperado en cada caso.
--
-- LIMITACIÓN CONOCIDA: Sin psql local ni entorno Docker disponible en este
--   entorno, los casos se documentan como SQL ejecutable pero no se han
--   corrido contra una instancia real. Se deben ejecutar en el proyecto
--   Supabase de desarrollo antes de aplicar en producción.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- DATOS DE REFERENCIA PARA LAS PRUEBAS
-- (Reemplazar los UUIDs con los generados al crear los usuarios de test)
-- ---------------------------------------------------------------------------

-- test_client_id    : UUID del usuario cliente de prueba
-- test_store_uid    : UUID del usuario comercio de prueba  (profiles.role = 'store')
-- test_store_id     : UUID de la tienda de prueba          (stores.id)
-- test_driver_id    : UUID del usuario repartidor de prueba
-- test_other_client : UUID de un segundo cliente (para pruebas de acceso cruzado)
-- test_order_id     : UUID de un pedido creado por test_client_id
-- test_dr_id        : UUID de una delivery_request para test_order_id
-- test_offer_id     : UUID de una oferta de test_driver_id para test_dr_id
-- test_payment_id   : UUID de un payment_record para test_order_id
-- test_conv_id      : UUID de una conversación entre test_client_id y test_store_uid

-- ---------------------------------------------------------------------------
-- CASO 1: Cliente intenta leer un pedido que no es suyo
-- RESULTADO ESPERADO: 0 filas (RLS bloquea)
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_other_client (autenticado)
-- set local role authenticated;
-- set local request.jwt.claims to '{"sub": "<test_other_client_uuid>", "role": "authenticated"}';

SELECT 'CASO 1' AS caso,
       CASE WHEN COUNT(*) = 0 THEN 'PASS: sin acceso al pedido ajeno'
            ELSE 'FAIL: cliente vio pedido ajeno'
       END AS resultado
FROM orders
WHERE id = '<test_order_id>'
  AND customer_id <> auth.uid();

-- ---------------------------------------------------------------------------
-- CASO 2: Comercio intenta actualizar directamente un pedido (UPDATE bloqueado por RLS)
-- RESULTADO ESPERADO: ERROR — "new row violates row-level security policy"
-- (La política "orders: sin update directo" bloquea todo UPDATE directo.)
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_store_uid
UPDATE orders
SET status = 'confirmed'
WHERE id = '<test_order_id>';
-- Resultado esperado: 0 rows updated (USING(false) bloquea la fila)

-- ---------------------------------------------------------------------------
-- CASO 3: Repartidor intenta aceptar una oferta que no es suya mediante RPC
-- (Una oferta creada por test_driver_id siendo llamada por test_other_driver)
-- RESULTADO ESPERADO: EXCEPTION 'unauthorized'
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_other_driver (distinto del driver_id en la oferta)
SELECT accept_delivery_offer('<test_offer_id>');
-- Resultado esperado:
--   ERROR: unauthorized: El usuario autenticado no está autorizado para aceptar esta oferta.

-- ---------------------------------------------------------------------------
-- CASO 4: Repartidor intenta marcar directamente un pago como 'paid'
-- RESULTADO ESPERADO: 0 rows updated (RLS bloquea — solo el comercio puede mover a paid)
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_driver_id
UPDATE payment_records
SET status = 'paid'
WHERE id = '<test_payment_id>';
-- Resultado esperado: 0 rows updated.
-- Razón: la política "payment_records: comercio verifica" tiene USING que
-- requiere que el pedido pertenezca a la tienda del auth.uid().
-- El repartidor no es owner_id de ninguna tienda.

-- ---------------------------------------------------------------------------
-- CASO 5: Usuario intenta cambiar su propio rol a 'store'
-- RESULTADO ESPERADO: ERROR — WITH CHECK rechaza el cambio de rol
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_client_id (rol actual: 'client')
UPDATE profiles
SET role = 'store'
WHERE id = auth.uid();
-- Resultado esperado:
--   ERROR: new row violates row-level security policy for table "profiles"
-- Razón: WITH CHECK exige que role = (SELECT role FROM profiles WHERE id = auth.uid())

-- ---------------------------------------------------------------------------
-- CASO 6: Usuario intenta modificar el precio congelado de un order_item
-- RESULTADO ESPERADO: 0 rows updated (no existe política UPDATE en order_items)
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_client_id (propietario del pedido)
UPDATE order_items
SET frozen_unit_price = 0.01
WHERE order_id = '<test_order_id>';
-- Resultado esperado: 0 rows updated.
-- Razón: no existe ninguna política UPDATE para order_items → DENY BY DEFAULT.

-- ---------------------------------------------------------------------------
-- CASO 7: Usuario intenta leer mensajes de una conversación donde no participa
-- RESULTADO ESPERADO: 0 filas
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_other_client (no es participante de test_conv_id)
SELECT 'CASO 7' AS caso,
       CASE WHEN COUNT(*) = 0 THEN 'PASS: sin acceso a mensajes ajenos'
            ELSE 'FAIL: vio mensajes de conversación ajena'
       END AS resultado
FROM chat_messages
WHERE conversation_id = '<test_conv_id>';

-- ---------------------------------------------------------------------------
-- CASO 8: Repartidor intenta leer una delivery_request que no tiene asignada
--         y que ya no está en pending_offer
-- RESULTADO ESPERADO: 0 filas
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_driver_id (no asignado a esta solicitud)
SELECT 'CASO 8' AS caso,
       CASE WHEN COUNT(*) = 0 THEN 'PASS: sin acceso a solicitud no propia'
            ELSE 'FAIL: repartidor vio solicitud ajena en estado no pendiente'
       END AS resultado
FROM delivery_requests
WHERE id = '<test_dr_id>'
  AND status NOT IN ('pending_offer')
  AND assigned_driver_id <> auth.uid();

-- ---------------------------------------------------------------------------
-- CASO 9: Comercio B intenta leer pedidos del Comercio A
-- RESULTADO ESPERADO: 0 filas
-- ---------------------------------------------------------------------------

-- Ejecutar como: test_store_b_uid (propietario de otra tienda)
SELECT 'CASO 9' AS caso,
       CASE WHEN COUNT(*) = 0 THEN 'PASS: comercio no ve pedidos ajenos'
            ELSE 'FAIL: comercio vio pedidos de otra tienda'
       END AS resultado
FROM orders
WHERE store_id = '<test_store_id>';
-- Resultado: 0 filas porque store_id pertenece al Comercio A, no a B.

-- ---------------------------------------------------------------------------
-- CASO 10: Verificar que accept_delivery_offer usa auth.uid() y no p_requester_id
-- (Test de que el parámetro fue eliminado)
-- RESULTADO ESPERADO: La función solo acepta 1 argumento
-- ---------------------------------------------------------------------------

SELECT 'CASO 10' AS caso, proname, pronargs
FROM pg_proc
WHERE proname = 'accept_delivery_offer';
-- Resultado esperado: pronargs = 1 (solo p_offer_id)
-- Si pronargs = 2, la función anterior (con p_requester_id) sigue activa.

-- ---------------------------------------------------------------------------
-- CASO 11: Validación +18 — intento de registrar usuario menor de edad
-- RESULTADO ESPERADO: ERROR 'underage'
-- ---------------------------------------------------------------------------

-- Ejecutar como service_role (bypasea RLS para simular el trigger):
UPDATE profiles
SET date_of_birth = CURRENT_DATE - INTERVAL '17 years'
WHERE id = '<test_client_id>';
-- Resultado esperado:
--   ERROR: underage: Los usuarios deben tener al menos 18 años...

-- ---------------------------------------------------------------------------
-- CASO 12: Intento de eliminar date_of_birth ya registrada
-- RESULTADO ESPERADO: ERROR 'age_immutable'
-- ---------------------------------------------------------------------------

UPDATE profiles
SET date_of_birth = NULL
WHERE id = '<test_client_id>'
  AND role = 'client';
-- Resultado esperado:
--   ERROR: age_immutable: La fecha de nacimiento no puede eliminarse una vez registrada.

-- ---------------------------------------------------------------------------
-- VERIFICACIÓN ESTRUCTURAL: Contar políticas activas por tabla
-- (Ejecutar en cualquier contexto para auditar el estado del esquema)
-- ---------------------------------------------------------------------------

SELECT
    schemaname,
    tablename,
    COUNT(*) AS total_policies,
    SUM(CASE WHEN cmd = 'SELECT' THEN 1 ELSE 0 END) AS select_policies,
    SUM(CASE WHEN cmd = 'INSERT' THEN 1 ELSE 0 END) AS insert_policies,
    SUM(CASE WHEN cmd = 'UPDATE' THEN 1 ELSE 0 END) AS update_policies,
    SUM(CASE WHEN cmd = 'DELETE' THEN 1 ELSE 0 END) AS delete_policies,
    SUM(CASE WHEN cmd = 'ALL'    THEN 1 ELSE 0 END) AS all_policies
FROM pg_policies
WHERE schemaname = 'public'
GROUP BY schemaname, tablename
ORDER BY tablename;

-- ---------------------------------------------------------------------------
-- VERIFICACIÓN: Tablas con RLS habilitado
-- ---------------------------------------------------------------------------

SELECT
    schemaname,
    tablename,
    rowsecurity AS rls_enabled,
    forcerowsecurity AS rls_forced
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;

-- ---------------------------------------------------------------------------
-- VERIFICACIÓN: Tablas SIN ninguna política (potencial gap de seguridad)
-- ---------------------------------------------------------------------------

SELECT t.tablename AS tabla_sin_politicas
FROM pg_tables t
LEFT JOIN pg_policies p ON p.tablename = t.tablename AND p.schemaname = t.schemaname
WHERE t.schemaname = 'public'
  AND p.policyname IS NULL
ORDER BY t.tablename;
-- Resultado esperado: 0 filas (todas las tablas deben tener al menos una política).
