-- =============================================================================
-- MIGRACIÓN 00006: Hardening de seguridad — roles y campos reservados
-- Tercera revisión (B.2.3 final)
-- =============================================================================
-- Aplica SOBRE el esquema instalado por 00001–00003.
-- NO re-ejecutar 00001–00003. Esta migración es incremental.
-- Idempotente: segura ante re-ejecución accidental.
--
-- Cambios respecto a la segunda revisión:
--   D (admin_set_user_role): sustituye current_user por auth.role() como
--     comprobación interna. current_user dentro de SECURITY DEFINER es el
--     OWNER de la función, no el llamante real. auth.role() lee el claim
--     'role' del JWT inyectado por PostgREST, que sí identifica al llamante.
--     Lista permitida estricta: solo 'service_role' puede ejecutar la función
--     por API. NULL y cualquier otro valor son rechazados.
--   A (handle_new_user): añade prefijos explícitos (public., auth.) como
--     defensa en profundidad adicional sobre SET search_path = public.
--   C (trigger): reduce lista blanca a solo los tres roles con motivo
--     real de UPDATE en profiles (service_role, postgres, supabase_admin).
--
-- =============================================================================
-- MODELO DE IDENTIDAD EN SUPABASE / POSTGREST
-- =============================================================================
--
-- Supabase tiene tres capas de identidad que se comportan distinto:
--
-- 1. Rol PostgreSQL (current_user / session_user)
--    ┌───────────────────┬──────────────────────────────────────────────────┐
--    │ current_user      │ Contexto                                         │
--    ├───────────────────┼──────────────────────────────────────────────────┤
--    │ anon              │ Petición API sin autenticar (anon key)           │
--    │ authenticated     │ Petición API con JWT de usuario                  │
--    │ service_role      │ Petición API con service_role key                │
--    │ postgres          │ SQL Editor del Dashboard, conexión DBA directa   │
--    │ supabase_admin    │ Operaciones internas de Supabase                 │
--    └───────────────────┴──────────────────────────────────────────────────┘
--
--    ADVERTENCIA: dentro de una función SECURITY DEFINER, current_user
--    devuelve el OWNER de la función, NO el llamante. No sirve para
--    identificar al llamante dentro de SECURITY DEFINER.
--
--    session_user también es incorrecto en el contexto de PostgREST: refleja
--    el rol del pool de conexiones (authenticator), no el del llamante real.
--
-- 2. JWT claim 'role' → accesible con auth.role()
--    PostgREST inyecta el claim 'role' del JWT en request.jwt.claims y
--    cambia el rol de sesión. auth.role() lee ese claim directamente.
--    ┌───────────────────┬──────────────────────────────────────────────────┐
--    │ auth.role()       │ Quién llama                                      │
--    ├───────────────────┼──────────────────────────────────────────────────┤
--    │ 'anon'            │ Petición sin autenticar                          │
--    │ 'authenticated'   │ Petición con JWT de usuario válido               │
--    │ 'service_role'    │ Petición con service_role key  ← único permitido │
--    │ NULL              │ Conexión directa a PostgreSQL (SQL Editor, etc.) │
--    └───────────────────┴──────────────────────────────────────────────────┘
--
--    auth.role() ES CORRECTO dentro de SECURITY DEFINER porque lee
--    request.jwt.claims, que PostgREST establece antes de llamar a la
--    función y que el owner no puede modificar.
--
-- 3. auth.uid() → UUID del usuario del JWT
--    NULL para anon, service_role y conexiones directas.
--    UUID para usuarios autenticados.
--    Insuficiente solo para distinguir anon de service_role.
--
-- =============================================================================
-- DECISIONES DE search_path
-- =============================================================================
--
-- Funciones SECURITY DEFINER con SET search_path = public:
--   handle_new_user, auth_user_role, update_order_status
--   Razón: acceden a 'profiles' sin prefijo. Con search_path = public,
--   'profiles' resuelve a public.profiles de forma segura.
--   Supabase gestionado no permite a usuarios crear objetos con nombres
--   que colisionen con los builtins de pg_catalog.
--   Se añaden prefijos explícitos (public.profiles) como segunda defensa.
--
-- admin_set_user_role con SET search_path = '':
--   Usa referencias completamente calificadas: public.profiles, public.user_role.
--   auth.role() y auth.uid() están en el schema 'extensions' de Supabase
--   (expuestas como funciones del schema auth); se prefijan con auth.
--   search_path = '' elimina cualquier riesgo residual de shadowing.
--
-- enforce_profile_immutable_columns sin SECURITY DEFINER:
--   current_user refleja al llamante real (correcto para un trigger).
--   No accede a tablas externas; solo lee NEW/OLD del trigger.
--   SET search_path = '' sin impacto funcional; se mantiene como buena
--   práctica igualmente.
-- =============================================================================


-- ---------------------------------------------------------------------------
-- A. CORREGIR handle_new_user()
--
-- Fuerza role = 'client' siempre. Ignora raw_user_meta_data->>'role'.
-- Se añade el prefijo public.profiles como defensa en profundidad.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO public.profiles (id, email, name, role)
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(
            NULLIF(trim(NEW.raw_user_meta_data->>'name'), ''),
            split_part(NEW.email, '@', 1)
        ),
        'client'::public.user_role   -- FORZADO: ignorar cualquier valor en metadata
    )
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;
-- El trigger on_auth_user_created ya existe en schema auth. No se recrea.


-- ---------------------------------------------------------------------------
-- B. CORREGIR auth_user_role()
--
-- Redefinir con SET search_path = public y prefijo explícito.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION auth_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT role::text
    FROM public.profiles
    WHERE id = auth.uid()
$$;


-- ---------------------------------------------------------------------------
-- C. PROTEGER COLUMNAS RESERVADAS DE profiles EN UPDATE
--
-- Sin SECURITY DEFINER: current_user refleja al llamante real.
-- Lista blanca: service_role, postgres, supabase_admin.
--
-- Justificación de cada rol:
--   service_role   → Backend Edge Functions, scripts de mantenimiento.
--                    Tiene uso legítimo de UPDATE en profiles.
--   postgres       → SQL Editor del Dashboard, migraciones, DBA directo.
--                    Superuser; necesita actualizar profiles en mantenimiento.
--   supabase_admin → Operaciones internas de provisionamiento de Supabase.
--                    No controlable por usuarios; es un rol del sistema.
--
-- Excluidos de la lista (con justificación):
--   supabase_replication_admin → replicación lógica, no UPDATEs en profiles.
--   pgsodium_keyholder         → gestión de claves de cifrado, no profiles.
--   authenticated              → usuario normal; bloquear campos reservados.
--   anon                       → sin autenticar; bloquear todo.
--
-- Columnas bloqueadas para todos los roles no admin:
--   role, is_active, email_verified, email, created_at
--
-- Columnas que el usuario SÍ puede modificar:
--   name, phone_number, date_of_birth, avatar_url
--   (updated_at es gestionado automáticamente por moddatetime)
--
-- Uso de IS DISTINCT FROM en lugar de <>:
--   <> devuelve NULL cuando algún operando es NULL (NULL <> NULL = NULL).
--   IS DISTINCT FROM siempre devuelve un booleano.
--   Necesario para columnas que pueden ser NULL (email_verified, etc.).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_profile_immutable_columns()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_caller text := current_user;
    -- En un trigger sin SECURITY DEFINER, current_user = rol del llamante real.
    -- Desde PostgREST: anon | authenticated | service_role
    -- Desde SQL Editor: postgres
    -- Desde operaciones internas: supabase_admin
BEGIN
    -- Permitir operaciones desde los únicos tres roles con uso legítimo
    -- de UPDATE en profiles. Cualquier otro rol (incluidos anon y authenticated)
    -- llegará al bloque de protección más abajo.
    IF v_caller IN ('service_role', 'postgres', 'supabase_admin') THEN
        RETURN NEW;
    END IF;

    -- Para todos los demás roles (anon, authenticated, otros):
    -- bloquear cambios en columnas de control del sistema.

    IF NEW.role IS DISTINCT FROM OLD.role THEN
        RAISE EXCEPTION 'immutable_column: El campo "role" no puede modificarse directamente. '
                        'Contacta al administrador.';
    END IF;

    IF NEW.is_active IS DISTINCT FROM OLD.is_active THEN
        RAISE EXCEPTION 'immutable_column: El campo "is_active" es de control '
                        'administrativo y no puede modificarse directamente.';
    END IF;

    IF NEW.email_verified IS DISTINCT FROM OLD.email_verified THEN
        RAISE EXCEPTION 'immutable_column: El campo "email_verified" es gestionado '
                        'automáticamente y no puede modificarse directamente.';
    END IF;

    IF NEW.email IS DISTINCT FROM OLD.email THEN
        RAISE EXCEPTION 'immutable_column: El campo "email" debe actualizarse a través '
                        'de Supabase Auth, no directamente en el perfil.';
    END IF;

    IF NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'immutable_column: El campo "created_at" es inmutable.';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_enforce_immutable_columns ON profiles;

CREATE TRIGGER profiles_enforce_immutable_columns
    BEFORE UPDATE ON profiles
    FOR EACH ROW EXECUTE FUNCTION enforce_profile_immutable_columns();


-- ---------------------------------------------------------------------------
-- D. FUNCIÓN ADMINISTRATIVA: admin_set_user_role()
--
-- Único mecanismo autorizado para asignar roles privilegiados después del
-- registro público. Protegida por DOBLE BARRERA independiente.
--
-- ── CAPA 1: REVOKE / GRANT ──────────────────────────────────────────────
--   PostgreSQL otorga EXECUTE a PUBLIC al crear cualquier función.
--   REVOKE FROM PUBLIC elimina ese permiso de base.
--   REVOKE FROM anon y authenticated son explícitos como documentación clara.
--   GRANT TO service_role concede el único acceso por API autorizado.
--   postgres es superuser y no necesita GRANT, pero puede ejecutarla
--   desde SQL Editor sin restricción.
--   Esta capa opera ANTES de que el cuerpo de la función empiece a ejecutarse.
--
-- ── CAPA 2: auth.role() dentro del cuerpo — lista permitida estricta ────
--   Por qué NO se usa current_user dentro de SECURITY DEFINER:
--     Dentro de SECURITY DEFINER, current_user = OWNER de la función
--     (el rol PostgreSQL que la creó), NO el llamante. Usar current_user
--     aquí haría que la comprobación siempre viera el owner y nunca
--     bloqueara a nadie, independientemente de quién llame.
--
--   Por qué auth.role() ES correcto aquí:
--     PostgREST inyecta el claim 'role' del JWT en request.jwt.claims
--     antes de ejecutar la función. auth.role() lee ese claim. Esto
--     ocurre en la misma transacción que la llamada a la función y no
--     puede ser modificado por el owner ni por el llamante una vez
--     establecido por PostgREST.
--
--   Lista permitida estricta (allowlist):
--     Solo se permite auth.role() = 'service_role'.
--     Cualquier otro valor —incluyendo 'anon', 'authenticated' y NULL—
--     es rechazado. NULL ocurre en conexiones directas como postgres
--     (SQL Editor); esas operaciones deben hacerse directamente sobre la
--     tabla, no a través de esta función expuesta por API.
--     Valores posibles via API:
--       'anon'          → rechazar
--       'authenticated' → rechazar
--       'service_role'  → único valor permitido
--     Conexión directa (SQL Editor, postgres):
--       NULL            → rechazar (usar UPDATE directo como postgres)
--
--   Las dos capas son independientes:
--     Capa 1 impide la invocación directa por anon y authenticated.
--     Capa 2 rechaza cualquier llamante cuyo auth.role() no sea
--     exactamente 'service_role', incluso si eludiera la capa 1.
--
-- ── VALIDACIÓN DE PARÁMETROS ────────────────────────────────────────────
--   p_user_id NULL → excepción.
--   p_role NULL o fuera del ENUM → excepción.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION admin_set_user_role(
    p_user_id uuid,
    p_role    text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_jwt_role text := auth.role();
    -- auth.role() lee el claim 'role' del JWT inyectado por PostgREST.
    -- Dentro de SECURITY DEFINER esto es correcto; auth.role() no depende
    -- del owner sino del JWT del llamante real.
BEGIN
    -- Capa 2: lista permitida estricta (allowlist).
    -- Solo auth.role() = 'service_role' puede continuar.
    -- NULL (conexión directa como postgres / SQL Editor) también es rechazado:
    -- esas operaciones deben ejecutarse directamente como postgres, no a
    -- través de esta función expuesta por API.
    IF v_jwt_role IS DISTINCT FROM 'service_role' THEN
        RAISE EXCEPTION 'admin_only: se requiere el rol JWT service_role. '
                        'Rol JWT detectado: %', v_jwt_role;
    END IF;

    -- Validar parámetro p_user_id
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'invalid_argument: p_user_id no puede ser NULL.';
    END IF;

    -- Validar parámetro p_role (incluyendo NULL)
    IF p_role IS NULL OR p_role NOT IN ('client', 'store', 'driver', 'event_provider') THEN
        RAISE EXCEPTION 'invalid_role: "%" no es un rol válido. '
                        'Valores permitidos: client, store, driver, event_provider.',
                        p_role;
    END IF;

    -- Verificar que el perfil existe
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'user_not_found: No existe un perfil con id %.', p_user_id;
    END IF;

    -- Actualizar el rol. Este UPDATE pasa por el trigger
    -- enforce_profile_immutable_columns. Desde este contexto,
    -- current_user = owner de la función (no es anon/authenticated),
    -- por lo que el trigger lo bloqueará a menos que el owner sea
    -- un rol de la lista blanca del trigger.
    --
    -- NOTA: el owner de esta función debe ser 'postgres' o 'supabase_admin'
    -- (el rol que ejecuta las migraciones). Si el owner fuera 'authenticated',
    -- el trigger lo bloquearía. En Supabase, las migraciones las ejecuta
    -- 'postgres', por lo que el owner será 'postgres'.
    UPDATE public.profiles
    SET role = p_role::public.user_role
    WHERE id = p_user_id;
END;
$$;

-- Capa 1: gestión de permisos de ejecución.
REVOKE EXECUTE ON FUNCTION admin_set_user_role(uuid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION admin_set_user_role(uuid, text) FROM anon;
REVOKE EXECUTE ON FUNCTION admin_set_user_role(uuid, text) FROM authenticated;
GRANT  EXECUTE ON FUNCTION admin_set_user_role(uuid, text) TO service_role;


-- =============================================================================
-- CONSULTAS DE VERIFICACIÓN POST-INSTALACIÓN
-- Ejecutar en SQL Editor después de aplicar esta migración.
-- =============================================================================

-- V-A. handle_new_user: no lee role de metadata
SELECT
    proname,
    CASE
        WHEN prosrc NOT LIKE '%raw_user_meta_data%->%''role''%'
         AND prosrc LIKE '%''client''%'
        THEN 'PASS: fuerza client, no lee role de metadata'
        ELSE 'FAIL: revisar cuerpo'
    END AS resultado
FROM pg_proc
WHERE proname = 'handle_new_user'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');

-- V-B. auth_user_role: tiene SET search_path = public
SELECT proname,
       CASE WHEN proconfig = ARRAY['search_path=public']
            THEN 'PASS' ELSE 'FAIL: ' || COALESCE(proconfig::text,'NULL') END AS resultado
FROM pg_proc
WHERE proname = 'auth_user_role'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');

-- V-C. Trigger instalado y función NO es SECURITY DEFINER
SELECT trigger_name, action_timing, event_manipulation
FROM information_schema.triggers
WHERE trigger_schema = 'public'
  AND trigger_name   = 'profiles_enforce_immutable_columns'
  AND action_timing  = 'BEFORE';
-- Esperado: 1 fila

SELECT proname, prosecdef
FROM pg_proc
WHERE proname = 'enforce_profile_immutable_columns'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: prosecdef = false

-- V-D. admin_set_user_role: SECURITY DEFINER, search_path vacío, usa auth.role()
SELECT proname, prosecdef,
       CASE WHEN proconfig = ARRAY['search_path=']
            THEN 'PASS: search_path vacío'
            ELSE 'FAIL: ' || COALESCE(proconfig::text,'NULL') END AS search_path_status,
       CASE WHEN prosrc LIKE '%auth.role()%'
            THEN 'PASS: usa auth.role()'
            ELSE 'FAIL: no usa auth.role()' END AS usa_auth_role
FROM pg_proc
WHERE proname = 'admin_set_user_role'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: prosecdef=true, PASS en ambas

-- V-D2. Permisos de ejecución de admin_set_user_role
SELECT grantee, privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema = 'public'
  AND routine_name    = 'admin_set_user_role'
ORDER BY grantee;
-- Esperado: solo service_role con EXECUTE
-- NO deben aparecer: PUBLIC, anon, authenticated

-- V-E. Todas las funciones SECURITY DEFINER
SELECT proname, prosecdef,
       COALESCE(proconfig::text, 'NULL') AS proconfig
FROM pg_proc
WHERE pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public')
  AND prosecdef = true
ORDER BY proname;
-- Funciones SECURITY DEFINER esperadas:
--   accept_delivery_offer    → search_path=public
--   admin_set_user_role      → search_path=  (vacío)
--   auth_user_role           → search_path=public
--   handle_new_user          → search_path=public
--   update_order_status      → search_path=public
-- enforce_profile_immutable_columns NO debe aparecer (no es SECURITY DEFINER)

-- V-F. Rol activo en SQL Editor
SELECT current_user AS rol_en_sql_editor, auth.role() AS jwt_role;
-- Esperado: current_user='postgres', jwt_role=NULL
-- auth.role() = NULL en SQL Editor: admin_set_user_role rechazará la llamada.
-- Las operaciones administrativas desde SQL Editor deben hacerse con
-- UPDATE directo en public.profiles, no a través de admin_set_user_role.

-- V-ADMIN. Auditoría de cuentas con roles privilegiados
SELECT p.id, p.email, p.role, p.created_at,
       au.raw_user_meta_data->>'role' AS meta_role_at_signup
FROM public.profiles p
JOIN auth.users au ON au.id = p.id
WHERE p.role IN ('store', 'driver', 'event_provider')
ORDER BY p.created_at DESC;
-- Si aparecen filas: verificar manualmente.
-- Para degradar (como postgres desde SQL Editor, UPDATE directo):
--   UPDATE public.profiles SET role = 'client' WHERE id = '<uuid>';
-- (admin_set_user_role requiere JWT service_role; no funciona desde SQL Editor)
