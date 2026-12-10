-- =============================================================================
-- 00005: CONSULTAS DE VERIFICACIÓN ESTRUCTURAL — Bebidas Delivery
-- =============================================================================
-- NO es una migración. Ejecutar en SQL Editor DESPUÉS de aplicar 00001–00003.
-- Copiar cada bloque por separado. Comparar con el resultado esperado.
-- Si algún resultado difiere, DETENERSE y reportar antes de continuar.
--
-- Conteo correcto de políticas: 52 (no 53 — el informe anterior tenía un error
-- de redacción; la corrección de "orders: crear solo propio" modificó una
-- política existente, no creó una nueva).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- V1. Tablas creadas
-- Esperado: 13 filas
-- ---------------------------------------------------------------------------
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_type = 'BASE TABLE'
ORDER BY table_name;
-- Esperado (exacto, en orden alfabético):
--   chat_messages
--   conversation_participants
--   conversations
--   delivery_offers
--   delivery_requests
--   order_items
--   order_status_history
--   orders
--   payment_records
--   products
--   profiles
--   ratings
--   stores

-- ---------------------------------------------------------------------------
-- V2. Tipos ENUM creados
-- Esperado: 10 filas
-- ---------------------------------------------------------------------------
SELECT typname
FROM pg_type
WHERE typtype = 'e'
  AND typnamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
ORDER BY typname;
-- Esperado (exacto):
--   conversation_type
--   delivery_mode
--   delivery_status
--   driver_status
--   offer_status
--   order_delivery_method
--   order_status
--   payment_method
--   payment_status
--   user_role

-- ---------------------------------------------------------------------------
-- V3. RLS habilitado en todas las tablas
-- Esperado: 13 filas, todas con rowsecurity = true
-- ---------------------------------------------------------------------------
SELECT tablename,
       rowsecurity   AS rls_enabled,
       forcerowsecurity AS rls_forced
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;
-- Si cualquier fila tiene rls_enabled = false → DETENERSE.

-- ---------------------------------------------------------------------------
-- V4. Recuento de políticas RLS por tabla
-- Esperado total: 52
-- ---------------------------------------------------------------------------
SELECT tablename,
       COUNT(*) AS num_policies
FROM pg_policies
WHERE schemaname = 'public'
GROUP BY tablename
ORDER BY tablename;
-- Esperado por tabla:
--   chat_messages              4
--   conversation_participants  2
--   conversations              2
--   delivery_offers            5
--   delivery_requests          5
--   order_items                4
--   order_status_history       4
--   orders                     5
--   payment_records            5
--   products                   4
--   profiles                   4
--   ratings                    4
--   stores                     4
--                           ----
--   TOTAL                     52

SELECT COUNT(*) AS total_policies
FROM pg_policies
WHERE schemaname = 'public';
-- Esperado: 52

-- ---------------------------------------------------------------------------
-- V4b. Lista completa de políticas (nombre, tabla, operación)
-- Para comparación detallada si el total no cuadra
-- ---------------------------------------------------------------------------
SELECT policyname, tablename, cmd AS operation, permissive
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, cmd, policyname;

-- ---------------------------------------------------------------------------
-- V5. Funciones instaladas en schema public
-- Esperado: 6 funciones
-- ---------------------------------------------------------------------------
SELECT proname,
       pronargs,
       pg_get_function_arguments(oid) AS args,
       prosecdef                       AS security_definer
FROM pg_proc
WHERE pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
ORDER BY proname;
-- Esperado:
--   accept_delivery_offer             pronargs=1  args='p_offer_id uuid'          security_definer=true
--   auth_user_role                    pronargs=0  args=''                          security_definer=true
--   enforce_minimum_age               pronargs=0  args=''                          security_definer=false  (trigger)
--   handle_new_user                   pronargs=0  args=''                          security_definer=true   (trigger)
--   update_conversation_on_new_message pronargs=0 args=''                          security_definer=false  (trigger)
--   update_order_status               pronargs=2  args='p_order_id uuid, p_status order_status'  security_definer=true

-- CRÍTICO: accept_delivery_offer debe tener pronargs=1 (no 2)
-- Si pronargs=2, existe una versión anterior con p_requester_id que no fue reemplazada.
SELECT proname, pronargs, pg_get_function_arguments(oid) AS args
FROM pg_proc
WHERE proname = 'accept_delivery_offer'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: 1 fila con pronargs = 1

-- ---------------------------------------------------------------------------
-- V6. Triggers instalados
-- Esperado: 9 triggers en schema public + 1 en schema auth
-- ---------------------------------------------------------------------------
SELECT trigger_name,
       event_object_table AS tabla,
       string_agg(event_manipulation, ',' ORDER BY event_manipulation) AS eventos,
       action_timing       AS momento
FROM information_schema.triggers
WHERE trigger_schema = 'public'
GROUP BY trigger_name, event_object_table, action_timing
ORDER BY event_object_table, trigger_name;
-- Esperado (9 en public):
--   chat_messages_update_conversation    chat_messages         INSERT          AFTER
--   conversations_updated_at             conversations         UPDATE          BEFORE
--   delivery_requests_updated_at         delivery_requests     UPDATE          BEFORE
--   orders_updated_at                    orders                UPDATE          BEFORE
--   payment_records_updated_at           payment_records       UPDATE          BEFORE
--   products_updated_at                  products              UPDATE          BEFORE
--   profiles_enforce_minimum_age         profiles              INSERT,UPDATE   BEFORE
--   profiles_updated_at                  profiles              UPDATE          BEFORE
--   stores_updated_at                    stores                UPDATE          BEFORE
--
-- on_auth_user_created está en schema auth (no aparece aquí):
SELECT trigger_name, event_object_schema, event_object_table, action_timing
FROM information_schema.triggers
WHERE trigger_name = 'on_auth_user_created';
-- Esperado: 1 fila, event_object_schema = 'auth', event_object_table = 'users'

-- ---------------------------------------------------------------------------
-- V6b. Verificar trigger de mayoría de edad específicamente
-- ---------------------------------------------------------------------------
SELECT trigger_name, event_object_table, event_manipulation, action_timing
FROM information_schema.triggers
WHERE trigger_schema = 'public'
  AND trigger_name = 'profiles_enforce_minimum_age'
ORDER BY event_manipulation;
-- Esperado: 2 filas (una para INSERT, otra para UPDATE), ambas BEFORE

-- ---------------------------------------------------------------------------
-- V7. Índices con prefijo idx_
-- Esperado: 33 índices
-- ---------------------------------------------------------------------------
SELECT indexname, tablename, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname LIKE 'idx_%'
ORDER BY tablename, indexname;
-- Esperado: 33 filas

SELECT COUNT(*) AS total_idx_indexes
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname LIKE 'idx_%';
-- Esperado: 33

-- CRÍTICO: índice UNIQUE parcial — garantía contra asignación doble (RN-NEG-01)
SELECT indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname = 'idx_one_active_delivery_per_order';
-- Esperado: 1 fila con indexdef que contenga:
--   UNIQUE ... WHERE (status <> 'delivered'::delivery_status AND status <> 'cancelled'::delivery_status)
--   o equivalente con NOT IN

-- ---------------------------------------------------------------------------
-- V8. Foreign keys
-- Esperado: 25 FKs declaradas en 00001
-- ---------------------------------------------------------------------------
SELECT
    tc.table_name        AS from_table,
    kcu.column_name      AS from_column,
    ccu.table_name       AS to_table,
    ccu.column_name      AS to_column,
    rc.delete_rule
FROM information_schema.table_constraints      AS tc
JOIN information_schema.key_column_usage       AS kcu
    ON tc.constraint_name = kcu.constraint_name
    AND tc.table_schema   = kcu.table_schema
JOIN information_schema.constraint_column_usage AS ccu
    ON ccu.constraint_name = tc.constraint_name
    AND ccu.table_schema   = tc.table_schema
JOIN information_schema.referential_constraints AS rc
    ON rc.constraint_name = tc.constraint_name
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND tc.table_schema    = 'public'
ORDER BY tc.table_name, kcu.column_name;
-- Esperado (25 filas):
--   chat_messages.conversation_id       → conversations.id          CASCADE NO ACTION
--   chat_messages.sender_id             → profiles.id               RESTRICT NO ACTION
--   conversation_participants.conversation_id → conversations.id    CASCADE NO ACTION
--   conversation_participants.user_id   → profiles.id               CASCADE NO ACTION
--   conversations.order_id              → orders.id                 SET NULL NO ACTION
--   delivery_offers.delivery_request_id → delivery_requests.id      CASCADE NO ACTION
--   delivery_offers.driver_id           → profiles.id               RESTRICT NO ACTION
--   delivery_requests.assigned_driver_id → profiles.id              RESTRICT NO ACTION
--   delivery_requests.customer_id       → profiles.id               RESTRICT NO ACTION
--   delivery_requests.order_id          → orders.id                 RESTRICT NO ACTION
--   delivery_requests.store_id          → stores.id                 RESTRICT NO ACTION
--   order_items.order_id                → orders.id                 CASCADE NO ACTION
--   order_items.product_id              → products.id               SET NULL NO ACTION
--   order_status_history.order_id       → orders.id                 CASCADE NO ACTION
--   orders.customer_id                  → profiles.id               RESTRICT NO ACTION
--   orders.store_id                     → stores.id                 RESTRICT NO ACTION
--   payment_records.delivery_request_id → delivery_requests.id      RESTRICT NO ACTION
--   payment_records.order_id            → orders.id                 RESTRICT NO ACTION
--   payment_records.submitted_by        → profiles.id               RESTRICT NO ACTION
--   payment_records.verified_by         → profiles.id               RESTRICT NO ACTION
--   products.store_id                   → stores.id                 CASCADE NO ACTION
--   profiles.id                         → auth.users.id             CASCADE NO ACTION
--   ratings.customer_id                 → profiles.id               RESTRICT NO ACTION
--   ratings.delivery_request_id         → delivery_requests.id      RESTRICT NO ACTION
--   ratings.driver_id                   → profiles.id               RESTRICT NO ACTION
--   stores.owner_id                     → profiles.id               RESTRICT NO ACTION

-- ---------------------------------------------------------------------------
-- V9. CHECK constraints nombrados
-- Esperado: 13 named + ~41 inline (pg_constraint puede mostrar todos juntos)
-- ---------------------------------------------------------------------------
SELECT conname        AS constraint_name,
       conrelid::regclass AS table_name,
       pg_get_constraintdef(oid) AS expression
FROM pg_constraint
WHERE contype = 'c'
  AND connamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
ORDER BY conrelid::regclass::text, conname;
-- Los 13 constraints nombrados esperados:
--   agreed_fare_required_when_assigned   delivery_requests
--   bank_data_only_for_transfer          payment_records
--   change_only_for_cash                 payment_records
--   confirmed_at_only_on_confirmed       orders
--   customer_differs_from_driver         ratings
--   delivery_request_has_driver_when_assigned  delivery_requests
--   expires_after_created                delivery_offers
--   one_active_payment_per_order         payment_records  (UNIQUE, no CHECK)
--   one_pending_offer_per_driver_per_request  delivery_offers  (UNIQUE)
--   one_rating_per_delivery              ratings          (UNIQUE)
--   paid_requires_verification           payment_records
--   rejection_reason_only_on_rejected    orders
--   responded_after_created              delivery_offers
--   store_must_have_delivery_option      stores
--   total_equals_sum                     orders
--   verified_fields_consistent           payment_records

-- ---------------------------------------------------------------------------
-- V10. Tablas sin ninguna política (esperado: 0 filas)
-- ---------------------------------------------------------------------------
SELECT t.tablename AS tabla_sin_politicas
FROM pg_tables t
LEFT JOIN pg_policies p
    ON  p.tablename  = t.tablename
    AND p.schemaname = t.schemaname
WHERE t.schemaname = 'public'
  AND p.policyname IS NULL
ORDER BY t.tablename;
-- Esperado: 0 filas.
-- Si aparece alguna tabla → DETENERSE. Falta al menos una política.

-- ---------------------------------------------------------------------------
-- V11. RIESGO DE SEGURIDAD: escalamiento de privilegios via handle_new_user
--
-- handle_new_user lee el rol desde raw_user_meta_data sin restricción.
-- Cualquier usuario puede registrarse con role='store', role='driver' o
-- role='event_provider' pasando { data: { role: 'store' } } en signUp.
--
-- Esta consulta comprueba si existen perfiles con roles privilegiados
-- que fueron creados recientemente y podrían ser auto-asignados.
-- Ejecutar como administrador.
-- ---------------------------------------------------------------------------
SELECT id, email, role, created_at
FROM profiles
WHERE role IN ('store', 'driver', 'event_provider')
ORDER BY created_at DESC
LIMIT 20;
-- Acción requerida: verificar manualmente que cada fila corresponde
-- a un usuario aprobado. Ningún cliente real debería tener role='store'
-- o 'driver' sin aprobación administrativa.

-- ---------------------------------------------------------------------------
-- V12. Verificar que handle_new_user está restringido al schema auth
-- (el trigger no debe poder ser llamado desde el schema public)
-- ---------------------------------------------------------------------------
SELECT tgname       AS trigger_name,
       tgrelid::regclass AS on_table,
       nspname      AS trigger_schema
FROM pg_trigger t
JOIN pg_class c   ON c.oid  = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE tgname = 'on_auth_user_created';
-- Esperado: 1 fila con trigger_schema = 'auth', on_table = 'users'

-- ---------------------------------------------------------------------------
-- V13. Verificar search_path de funciones SECURITY DEFINER
-- Todas deben tener search_path fijo a 'public' para evitar path injection
-- ---------------------------------------------------------------------------
SELECT proname,
       prosecdef AS security_definer,
       proconfig  AS config   -- debe contener 'search_path=public'
FROM pg_proc
WHERE pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
  AND prosecdef = true
ORDER BY proname;
-- Esperado: accept_delivery_offer, auth_user_role, handle_new_user,
--           update_order_status con proconfig = '{search_path=public}'
-- Si proconfig es NULL en alguna → esa función es vulnerable a path injection.
-- (auth_user_role es STABLE SECURITY DEFINER; verificar que también tiene search_path)
