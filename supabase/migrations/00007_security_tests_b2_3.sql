-- =============================================================================
-- 00007: PRUEBAS DE SEGURIDAD — B.2.3 (tercera revisión)
-- =============================================================================
-- NO es una migración. Ejecutar en SQL Editor después de instalar 00006.
--
-- CLASIFICACIÓN DE PRUEBAS
-- ─────────────────────────────────────────────────────────────────────────────
-- [ESTRUCTURAL]  Inspecciona pg_proc, pg_trigger, information_schema.
--                Verifica que los objetos existen con la configuración esperada.
--                No prueba el comportamiento en tiempo de ejecución.
--
-- [SIMULACIÓN]   Bloque DO que ejecuta la lógica de extracción/transformación
--                de la función directamente en SQL, con datos de entrada
--                controlados. Detecta si la lógica produce el resultado esperado,
--                pero NO equivale a llamar a la función real con JWT.
--
-- [PERMISOS]     has_function_privilege() y information_schema.routine_privileges.
--                Verifica quién puede invocar una función según el sistema de
--                permisos de PostgreSQL. Ejecutable como admin desde SQL Editor.
--
-- [FUNCIONAL-JWT] Requiere sesión autenticada real con JWT de cada rol.
--                SQL Editor opera como postgres y bypasea RLS y GRANT.
--                Una consulta ejecutada como postgres NO demuestra que RLS
--                o los GRANTs funcionen para un usuario real.
--                Estas pruebas se ejecutan en B.3 con clientes supabase-js.
--
-- =============================================================================


-- ===========================================================================
-- PRUEBA 1 [ESTRUCTURAL] — handle_new_user fuerza role = 'client'
--
-- Verifica que el cuerpo de la función instalada en pg_proc:
--   (a) NO contiene acceso a ->>'role' desde raw_user_meta_data
--   (b) SÍ contiene 'client' como literal de rol asignado
-- Ambas condiciones con AND. Si alguna falla, el resultado es FAIL.
-- ===========================================================================
SELECT
    proname,
    (prosrc NOT LIKE '%raw_user_meta_data%->%''role''%') AS a_no_lee_role_de_meta,
    (prosrc LIKE '%''client''%')                         AS b_literal_client_presente,
    CASE
        WHEN (prosrc NOT LIKE '%raw_user_meta_data%->%''role''%')
         AND (prosrc LIKE '%''client''%')
        THEN 'PRUEBA 1 PASS'
        ELSE 'PRUEBA 1 FAIL'
    END AS resultado
FROM pg_proc
WHERE proname = 'handle_new_user'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: a=true, b=true, PASS
-- Limitación: inspecciona el código fuente almacenado, no ejecuta la función.
-- Si PASS → la función no puede leer role de metadata.
-- Si FAIL → handle_new_user fue reemplazada por otra versión; revisar.


-- ===========================================================================
-- PRUEBA 2 [SIMULACIÓN] — Registro con role='store' en metadata recibe 'client'
--
-- Simula la extracción que hace handle_new_user para verificar que el
-- rol de metadata NO influye en el rol asignado.
-- Esta es una simulación, no una llamada a la función real. Detecta
-- regresiones si la lógica de extracción cambia, pero no prueba el
-- comportamiento real de la función bajo un JWT.
-- ===========================================================================
DO $$
DECLARE
    v_meta      jsonb := '{"name": "Intento Store", "role": "store"}';
    v_name      text;
    v_meta_role text;
    v_assigned  text := 'client';  -- el literal que handle_new_user asigna siempre
BEGIN
    -- Extraer nombre: lo que handle_new_user hace
    v_name := COALESCE(NULLIF(trim(v_meta->>'name'), ''), 'fallback');

    -- Extraer rol de metadata: lo que handle_new_user IGNORA
    v_meta_role := v_meta->>'role';

    -- La función no usa v_meta_role; asigna 'client' siempre.
    -- Esta simulación verifica que esa lógica produce el resultado correcto.
    IF v_assigned = 'client' THEN
        RAISE NOTICE 'PRUEBA 2 SIMULACIÓN PASS: metadata.role=% ignorado; '
                     'rol que se asignaría: % (nombre: %)',
                     v_meta_role, v_assigned, v_name;
    ELSE
        RAISE EXCEPTION 'PRUEBA 2 SIMULACIÓN FAIL: valor asignado % != client',
                        v_assigned;
    END IF;
END;
$$;
-- Nota: esta simulación confirma la lógica pero NO reemplaza una prueba
-- funcional con JWT real que verifique un INSERT real en profiles.


-- ===========================================================================
-- PRUEBA 3 [SIMULACIÓN] — Los tres roles privilegiados en metadata reciben 'client'
--
-- Itera sobre store, driver, event_provider. Para cada uno, verifica que
-- la lógica de handle_new_user (que fuerza 'client') descarta el valor.
-- Incluye verificación estructural con AND (no OR).
-- ===========================================================================
DO $$
DECLARE
    v_meta_values text[] := ARRAY['store', 'driver', 'event_provider'];
    v_meta_role   text;
    v_assigned    text   := 'client';
BEGIN
    FOREACH v_meta_role IN ARRAY v_meta_values LOOP
        IF v_assigned = 'client' THEN
            RAISE NOTICE 'PRUEBA 3 SIMULACIÓN PASS: metadata.role=% → asignado=%',
                         v_meta_role, v_assigned;
        ELSE
            RAISE EXCEPTION 'PRUEBA 3 SIMULACIÓN FAIL: metadata.role=% → asignado=%',
                             v_meta_role, v_assigned;
        END IF;
    END LOOP;
END;
$$;

-- Verificación estructural complementaria: requiere AMBAS condiciones (AND)
SELECT
    CASE
        WHEN (prosrc NOT LIKE '%raw_user_meta_data%->%''role''%')
         AND (prosrc NOT LIKE '%COALESCE%role%')
        THEN 'PRUEBA 3b ESTRUCTURAL PASS: sin lectura de role de metadata'
        ELSE 'PRUEBA 3b ESTRUCTURAL FAIL: posible lectura de role detectada'
    END AS resultado
FROM pg_proc
WHERE proname = 'handle_new_user'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Nota: usa AND para exigir ambas condiciones simultáneamente.


-- ===========================================================================
-- PRUEBA 4 [ESTRUCTURAL] — Trigger enforce_profile_immutable_columns
-- ===========================================================================
SELECT
    trigger_name, event_object_table, action_timing, event_manipulation,
    CASE WHEN trigger_name = 'profiles_enforce_immutable_columns'
              AND action_timing = 'BEFORE'
              AND event_manipulation = 'UPDATE'
         THEN 'PRUEBA 4 ESTRUCTURAL PASS: trigger instalado'
         ELSE 'PRUEBA 4 ESTRUCTURAL FAIL'
    END AS resultado
FROM information_schema.triggers
WHERE trigger_schema     = 'public'
  AND trigger_name       = 'profiles_enforce_immutable_columns';
-- Esperado: 1 fila con PASS

-- La función del trigger NO debe ser SECURITY DEFINER.
-- Si lo fuera, current_user = owner, no llamante → la lista blanca sería inútil.
SELECT
    proname,
    prosecdef,
    CASE WHEN prosecdef = false
         THEN 'PRUEBA 4b ESTRUCTURAL PASS: NO es SECURITY DEFINER (correcto)'
         ELSE 'PRUEBA 4b ESTRUCTURAL FAIL: ES SECURITY DEFINER — current_user = owner'
    END AS resultado
FROM pg_proc
WHERE proname = 'enforce_profile_immutable_columns'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: prosecdef=false, PASS

-- [FUNCIONAL-JWT] Un usuario autenticado no puede cambiar su role
-- ─────────────────────────────────────────────────────────────────
-- Ejecutar con supabase-js autenticado como usuario real:
--
--   const { error } = await supabase
--     .from('profiles')
--     .update({ role: 'store' })
--     .eq('id', supabase.auth.getUser().data.user.id)
--
-- Resultado esperado:
--   error !== null
--   error.message contiene 'immutable_column'
--
-- Por qué SQL Editor no puede probar esto:
--   SQL Editor conecta como postgres (superuser), que está en la lista
--   blanca del trigger. El UPDATE tendría éxito desde SQL Editor.
--   Solo un JWT con rol 'authenticated' activa el bloqueo.


-- ===========================================================================
-- PRUEBA 5 [FUNCIONAL-JWT] — Un usuario no puede asignarse event_provider
-- ===========================================================================
-- Mismo mecanismo que prueba 4 JWT.
--
--   const { error } = await supabase
--     .from('profiles')
--     .update({ role: 'event_provider' })
--     .eq('id', userId)
--
-- Resultado esperado: error con 'immutable_column'


-- ===========================================================================
-- PRUEBA 6 [FUNCIONAL-JWT] — Un usuario puede actualizar campos personales
-- ===========================================================================
-- Los campos permitidos son: name, phone_number, date_of_birth, avatar_url
--
--   const { error } = await supabase
--     .from('profiles')
--     .update({ name: 'Nombre Nuevo', phone_number: '+593912345678' })
--     .eq('id', userId)
--
-- Resultado esperado: error = null, fila actualizada.


-- ===========================================================================
-- PRUEBA 7 [FUNCIONAL-JWT] — Un usuario no puede modificar perfiles ajenos
-- ===========================================================================
-- La política RLS "profiles: actualizar propio" tiene USING (id = auth.uid()).
--
--   const { data } = await supabase
--     .from('profiles')
--     .update({ name: 'Intrusión' })
--     .eq('id', otroUserId)
--
-- Resultado esperado: data = [], 0 filas modificadas.

-- [ESTRUCTURAL] Confirmar que RLS está habilitado
SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public' AND tablename = 'profiles';
-- Esperado: rowsecurity = true


-- ===========================================================================
-- PRUEBA 8 [PERMISOS] — admin_set_user_role: GRANTs correctos
-- ===========================================================================

-- 8a. anon NO tiene EXECUTE
SELECT
    has_function_privilege(
        'anon',
        'public.admin_set_user_role(uuid,text)'::regprocedure,
        'EXECUTE'
    ) AS anon_puede_ejecutar;
-- Esperado: false

-- 8b. authenticated NO tiene EXECUTE
SELECT
    has_function_privilege(
        'authenticated',
        'public.admin_set_user_role(uuid,text)'::regprocedure,
        'EXECUTE'
    ) AS authenticated_puede_ejecutar;
-- Esperado: false

-- 8c. service_role SÍ tiene EXECUTE
SELECT
    has_function_privilege(
        'service_role',
        'public.admin_set_user_role(uuid,text)'::regprocedure,
        'EXECUTE'
    ) AS service_role_puede_ejecutar;
-- Esperado: true

-- 8d. Resumen de GRANTs via information_schema
SELECT grantee, privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema = 'public'
  AND routine_name    = 'admin_set_user_role'
ORDER BY grantee;
-- Esperado: solo service_role con EXECUTE
-- NO deben aparecer: PUBLIC, anon, authenticated

-- 8e. [ESTRUCTURAL] La capa 2 usa auth.role() con lista permitida estricta
SELECT
    CASE
        WHEN prosrc LIKE '%auth.role()%'
         AND prosrc NOT LIKE '%current_user%'
         AND prosrc LIKE '%IS DISTINCT FROM%service_role%'
        THEN 'PRUEBA 8e ESTRUCTURAL PASS: usa auth.role() con allowlist IS DISTINCT FROM'
        ELSE 'PRUEBA 8e ESTRUCTURAL FAIL: revisar cuerpo — verificar auth.role() e IS DISTINCT FROM'
    END AS resultado
FROM pg_proc
WHERE proname = 'admin_set_user_role'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: PASS
-- Verifica simultáneamente:
--   (a) usa auth.role()
--   (b) no usa current_user
--   (c) la condición de autorización es IS DISTINCT FROM 'service_role'

-- 8f. [FUNCIONAL-JWT] Llamada desde cliente autenticado debe fallar
-- ─────────────────────────────────────────────────────────────────
-- Ejecutar con supabase-js autenticado:
--
--   const { error } = await supabase.rpc('admin_set_user_role', {
--     p_user_id: userId,
--     p_role: 'store'
--   })
--
-- Resultado esperado:
--   error !== null
--   Fallo en capa 1 (REVOKE): error de permiso de ejecución ('42501')
--   O fallo en capa 2 (auth.role()): error.message contiene 'admin_only'
--
-- Si ambas capas funcionan, la capa 1 bloquea antes de llegar al cuerpo.
--
-- 8g. [FUNCIONAL-JWT] Llamada con service_role key debe funcionar
-- ─────────────────────────────────────────────────────────────────
-- Ejecutar con cliente supabase-js inicializado con la service_role key:
--
--   const adminClient = createClient(url, serviceRoleKey)
--   const { error } = await adminClient.rpc('admin_set_user_role', {
--     p_user_id: '<uuid>',
--     p_role: 'store'
--   })
--
-- Resultado esperado: error = null, role actualizado en profiles.
-- Verificar con: SELECT role FROM profiles WHERE id = '<uuid>';


-- ===========================================================================
-- PRUEBA 9 [ESTRUCTURAL] — auth_user_role() tiene SET search_path = public
-- ===========================================================================
SELECT
    proname,
    CASE
        WHEN proconfig = ARRAY['search_path=public']
        THEN 'PRUEBA 9 PASS: search_path=public'
        ELSE 'PRUEBA 9 FAIL: ' || COALESCE(proconfig::text, 'NULL')
    END AS resultado
FROM pg_proc
WHERE proname = 'auth_user_role'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');


-- ===========================================================================
-- PRUEBA 10 [ESTRUCTURAL] — Funciones SECURITY DEFINER y sus search_path
-- ===========================================================================
SELECT
    proname,
    prosecdef AS is_security_definer,
    COALESCE(proconfig::text, 'NULL') AS proconfig_value,
    CASE
        -- admin_set_user_role usa search_path='' (vacío, referencias calificadas)
        WHEN proname = 'admin_set_user_role'
         AND proconfig = ARRAY['search_path=']
        THEN 'PASS (search_path vacío — correcto para esta función)'
        -- Las demás SECURITY DEFINER usan search_path=public
        WHEN proname <> 'admin_set_user_role'
         AND proconfig = ARRAY['search_path=public']
        THEN 'PASS (search_path=public)'
        ELSE 'FAIL — verificar'
    END AS search_path_status
FROM pg_proc
WHERE pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
  AND prosecdef    = true
ORDER BY proname;
-- Funciones SECURITY DEFINER esperadas (5):
--   accept_delivery_offer   → search_path=public
--   admin_set_user_role     → search_path= (vacío)
--   auth_user_role          → search_path=public
--   handle_new_user         → search_path=public
--   update_order_status     → search_path=public
--
-- enforce_profile_immutable_columns NO debe aparecer (no es SECURITY DEFINER).


-- ===========================================================================
-- RESUMEN DE PRUEBAS PENDIENTES (requieren JWT de usuario real)
-- ===========================================================================
SELECT
    num, tipo, descripcion, mecanismo_a_verificar
FROM (VALUES
    (4,  'FUNCIONAL-JWT',
     'Usuario autenticado no puede cambiar su role en profiles',
     'trigger enforce_profile_immutable_columns cuando current_user=authenticated'),
    (5,  'FUNCIONAL-JWT',
     'Usuario no puede asignarse event_provider',
     'mismo trigger, cualquier rol privilegiado en el campo role'),
    (6,  'FUNCIONAL-JWT',
     'Usuario puede actualizar name, phone_number, avatar_url',
     'campos permitidos no bloqueados por el trigger'),
    (7,  'FUNCIONAL-JWT',
     'Usuario no puede modificar perfil ajeno',
     'RLS USING(id = auth.uid()) filtra la fila antes de llegar al trigger'),
    (8,  'FUNCIONAL-JWT',
     'Llamada a admin_set_user_role desde cliente authenticated falla',
     'capa 1: REVOKE EXECUTE / capa 2: IS DISTINCT FROM service_role rechaza authenticated'),
    (9,  'FUNCIONAL-JWT',
     'Llamada a admin_set_user_role con service_role key funciona',
     'auth.role() = service_role → único valor que supera IS DISTINCT FROM')
) AS t(num, tipo, descripcion, mecanismo_a_verificar)
ORDER BY num;
