
-- ============================================================================
-- 00010_chat_and_ratings_hardening.sql
-- Hardening integral de Chat y compatibilidad con Ratings.
--
-- IMPORTANTE:
-- - Adaptada al esquema real de 00001 y 00003:
--   * conversations.type usa public.conversation_type.
--   * conversation_participants ya incluye role y joined_at (NOT NULL).
--   * user_role enum real: client, store, driver, event_provider (sin admin).
-- - Reemplaza explícitamente las políticas anteriores de chat.
-- - No modifica ratings, orders ni delivery_requests.
-- - No ejecutar hasta validar contra el esquema real de Supabase.
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. NORMALIZACIÓN DE ROLES EN conversation_participants
-- ============================================================================

-- Sincronizar roles reales desde profiles para filas previas.
UPDATE public.conversation_participants cp
SET role = p.role::text
FROM public.profiles p
WHERE p.id = cp.user_id
  AND cp.role IS DISTINCT FROM p.role::text;

ALTER TABLE public.conversation_participants
    ALTER COLUMN role DROP DEFAULT;

-- La lista debe coincidir exactamente con el enum real public.user_role.
ALTER TABLE public.conversation_participants
    DROP CONSTRAINT IF EXISTS chk_conv_participants_role;

ALTER TABLE public.conversation_participants
    ADD CONSTRAINT chk_conv_participants_role
    CHECK (
        role IN (
            'client',
            'store',
            'driver',
            'event_provider'
        )
    );

-- ============================================================================
-- 2. HELPER RLS NO RECURSIVO
-- ============================================================================

CREATE OR REPLACE FUNCTION public.is_conversation_participant(
    p_conversation_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.conversation_participants cp
        JOIN public.profiles p ON p.id = cp.user_id
        WHERE cp.conversation_id = p_conversation_id
          AND cp.user_id = auth.uid()
          AND p.is_active IS TRUE
    );
$$;

REVOKE ALL
ON FUNCTION public.is_conversation_participant(uuid)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.is_conversation_participant(uuid)
TO authenticated;

-- ============================================================================
-- 3. REEMPLAZO COMPLETO DE POLÍTICAS RLS Y PRIVILEGIOS DE CHAT
--
-- Se eliminan todas las políticas existentes en las tres tablas para evitar
-- que una política permisiva antigua siga concediendo acceso por OR.
-- Ratings queda fuera de esta operación.
-- ============================================================================

ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversation_participants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

-- Revocar privilegios de tabla.
REVOKE ALL PRIVILEGES
ON TABLE public.conversations
FROM PUBLIC, anon, authenticated;

REVOKE ALL PRIVILEGES
ON TABLE public.conversation_participants
FROM PUBLIC, anon, authenticated;

REVOKE ALL PRIVILEGES
ON TABLE public.chat_messages
FROM PUBLIC, anon, authenticated;

-- Revocar también posibles privilegios concedidos por columna.
DO $$
DECLARE
    v_table text;
    v_column record;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'conversations',
        'conversation_participants',
        'chat_messages'
    ]
    LOOP
        FOR v_column IN
            SELECT column_name
            FROM information_schema.columns
            WHERE table_schema = 'public'
              AND table_name = v_table
        LOOP
            EXECUTE pg_catalog.format(
                'REVOKE ALL PRIVILEGES (%I) ON TABLE public.%I FROM PUBLIC, anon, authenticated',
                v_column.column_name,
                v_table
            );
        END LOOP;
    END LOOP;
END;
$$;

-- Conceder exclusivamente los permisos necesarios.
GRANT SELECT
ON TABLE public.conversations
TO authenticated;

GRANT SELECT
ON TABLE public.conversation_participants
TO authenticated;

GRANT UPDATE (last_read_at)
ON TABLE public.conversation_participants
TO authenticated;

GRANT SELECT, INSERT
ON TABLE public.chat_messages
TO authenticated;

DO $$
DECLARE
    v_policy record;
BEGIN
    FOR v_policy IN
        SELECT schemaname, tablename, policyname
        FROM pg_catalog.pg_policies
        WHERE schemaname = 'public'
          AND tablename IN (
              'conversations',
              'conversation_participants',
              'chat_messages'
          )
    LOOP
        EXECUTE pg_catalog.format(
            'DROP POLICY %I ON %I.%I',
            v_policy.policyname,
            v_policy.schemaname,
            v_policy.tablename
        );
    END LOOP;
END;
$$;

-- conversations

CREATE POLICY "conversations_select_participants"
ON public.conversations
FOR SELECT
TO authenticated
USING (
    public.is_conversation_participant(id)
);

CREATE POLICY "conversations_insert_rpc_only"
ON public.conversations
FOR INSERT
TO authenticated
WITH CHECK (false);

CREATE POLICY "conversations_update_rpc_only"
ON public.conversations
FOR UPDATE
TO authenticated
USING (false)
WITH CHECK (false);

CREATE POLICY "conversations_delete_blocked"
ON public.conversations
FOR DELETE
TO authenticated
USING (false);

-- conversation_participants

CREATE POLICY "participants_select_conversation_members"
ON public.conversation_participants
FOR SELECT
TO authenticated
USING (
    public.is_conversation_participant(conversation_id)
);

CREATE POLICY "participants_insert_rpc_only"
ON public.conversation_participants
FOR INSERT
TO authenticated
WITH CHECK (false);

CREATE POLICY "participants_update_own_read_state"
ON public.conversation_participants
FOR UPDATE
TO authenticated
USING (
    user_id = auth.uid()
    AND public.is_conversation_participant(conversation_id)
)
WITH CHECK (
    user_id = auth.uid()
    AND public.is_conversation_participant(conversation_id)
);

CREATE POLICY "participants_delete_blocked"
ON public.conversation_participants
FOR DELETE
TO authenticated
USING (false);

-- chat_messages

CREATE POLICY "messages_select_participants"
ON public.chat_messages
FOR SELECT
TO authenticated
USING (
    public.is_conversation_participant(conversation_id)
);

CREATE POLICY "messages_insert_participants"
ON public.chat_messages
FOR INSERT
TO authenticated
WITH CHECK (
    sender_id = auth.uid()
    AND public.is_conversation_participant(conversation_id)
);

CREATE POLICY "messages_update_blocked"
ON public.chat_messages
FOR UPDATE
TO authenticated
USING (false)
WITH CHECK (false);

CREATE POLICY "messages_delete_blocked"
ON public.chat_messages
FOR DELETE
TO authenticated
USING (false);

-- ============================================================================
-- 4. PROTECCIÓN DE last_read_at Y COLUMNAS INMUTABLES
-- ============================================================================

CREATE OR REPLACE FUNCTION public.enforce_conv_participant_immutable_columns()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF NEW.conversation_id IS DISTINCT FROM OLD.conversation_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.role IS DISTINCT FROM OLD.role
       OR NEW.joined_at IS DISTINCT FROM OLD.joined_at THEN

        RAISE EXCEPTION
            'Solo se permite actualizar last_read_at'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.last_read_at IS NOT NULL
       AND NEW.last_read_at >
           (pg_catalog.now() + interval '5 seconds') THEN

        RAISE EXCEPTION
            'last_read_at no puede ser una fecha futura'
            USING ERRCODE = '22007';
    END IF;

    IF OLD.last_read_at IS NOT NULL
       AND (
           NEW.last_read_at IS NULL
           OR NEW.last_read_at < OLD.last_read_at
       ) THEN

        RAISE EXCEPTION
            'last_read_at no puede retroceder ni limpiarse'
            USING ERRCODE = '22007';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL
ON FUNCTION public.enforce_conv_participant_immutable_columns()
FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS conv_participants_immutable_columns
ON public.conversation_participants;

CREATE TRIGGER conv_participants_immutable_columns
BEFORE UPDATE ON public.conversation_participants
FOR EACH ROW
EXECUTE FUNCTION public.enforce_conv_participant_immutable_columns();

-- ============================================================================
-- 5. TRIGGER DE ACTUALIZACIÓN DE conversations
-- ============================================================================

CREATE OR REPLACE FUNCTION public.update_conversation_on_new_message()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    UPDATE public.conversations
    SET updated_at = pg_catalog.now()
    WHERE id = NEW.conversation_id;

    RETURN NEW;
END;
$$;

REVOKE ALL
ON FUNCTION public.update_conversation_on_new_message()
FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS chat_messages_update_conversation
ON public.chat_messages;

CREATE TRIGGER chat_messages_update_conversation
AFTER INSERT ON public.chat_messages
FOR EACH ROW
EXECUTE FUNCTION public.update_conversation_on_new_message();

-- ============================================================================
-- 6. NORMALIZACIÓN DE CONTEXTO Y CLAVE CANÓNICA DE PARTICIPANTES
-- ============================================================================

ALTER TABLE public.conversations
    ADD COLUMN IF NOT EXISTS participant_pair_key text;

-- Normalizar los contextos históricos.
UPDATE public.conversations
SET subject_id = CASE
        WHEN type = 'store_inquiry'
             AND NULLIF(pg_catalog.btrim(subject_id), '') ~*
                 '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            THEN pg_catalog.btrim(subject_id)::uuid::text
        ELSE NULLIF(pg_catalog.btrim(subject_id), '')
    END,
    subject_title = NULLIF(pg_catalog.btrim(subject_title), '')
WHERE subject_id IS DISTINCT FROM
      CASE
          WHEN type = 'store_inquiry'
               AND NULLIF(pg_catalog.btrim(subject_id), '') ~*
                   '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              THEN pg_catalog.btrim(subject_id)::uuid::text
          ELSE NULLIF(pg_catalog.btrim(subject_id), '')
      END
   OR subject_title IS DISTINCT FROM
      NULLIF(pg_catalog.btrim(subject_title), '');

DO $$
DECLARE
    v_anomalies integer;
    v_invalid_store_subjects integer;
    v_invalid_existing_keys integer;
    v_duplicate_groups integer;
    v_duplicate_conversations integer;
BEGIN
    -- 1. Conversaciones que no tienen exactamente dos participantes.
    SELECT pg_catalog.count(*)
    INTO v_anomalies
    FROM (
        SELECT c.id
        FROM public.conversations c
        LEFT JOIN public.conversation_participants cp
            ON cp.conversation_id = c.id
        GROUP BY c.id
        HAVING pg_catalog.count(cp.user_id) <> 2
    ) anomalies;

    -- 2. Store inquiries con subject_id que no es UUID válido.
    SELECT pg_catalog.count(*)
    INTO v_invalid_store_subjects
    FROM public.conversations c
    WHERE c.type = 'store_inquiry'
      AND NULLIF(pg_catalog.btrim(c.subject_id), '') IS NOT NULL
      AND NULLIF(pg_catalog.btrim(c.subject_id), '') !~*
          '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';

    -- 3. Detectar claves históricas que no corresponden
    -- a los participantes reales.
    SELECT pg_catalog.count(*)
    INTO v_invalid_existing_keys
    FROM public.conversations c
    LEFT JOIN (
        SELECT
            cp.conversation_id,
            pg_catalog.count(*) AS participant_count,
            pg_catalog.min(cp.user_id::text)
                || ':' ||
            pg_catalog.max(cp.user_id::text) AS actual_pair_key
        FROM public.conversation_participants cp
        GROUP BY cp.conversation_id
    ) p ON p.conversation_id = c.id
    WHERE c.participant_pair_key IS NOT NULL
      AND (
          COALESCE(p.participant_count, 0) <> 2
          OR c.participant_pair_key IS DISTINCT FROM p.actual_pair_key
      );

    RAISE NOTICE
        '00010: % conversaciones con cantidad incorrecta de participantes.',
        v_anomalies;

    RAISE NOTICE
        '00010: % store_inquiry con subject_id inválido.',
        v_invalid_store_subjects;

    RAISE NOTICE
        '00010: % claves históricas incorrectas.',
        v_invalid_existing_keys;

    -- 4. Recalcular TODAS las claves desde los participantes reales.
    -- Esto evita confiar en claves antiguas incorrectas.
    UPDATE public.conversations
    SET participant_pair_key = NULL
    WHERE participant_pair_key IS NOT NULL;

    -- 5. Asignar una sola clave canónica por contexto y pareja.
    -- La elección siempre es determinista: created_at y después id.
    WITH candidates AS (
        SELECT
            c.id,
            c.type,
            COALESCE(
                c.order_id,
                '00000000-0000-0000-0000-000000000000'::uuid
            ) AS normalized_order_id,
            COALESCE(
                pg_catalog.btrim(c.subject_id),
                ''
            ) AS normalized_subject_id,
            pg_catalog.min(cp.user_id::text)
                || ':' ||
            pg_catalog.max(cp.user_id::text) AS pair_key,
            c.created_at
        FROM public.conversations c
        JOIN public.conversation_participants cp
            ON cp.conversation_id = c.id
        GROUP BY
            c.id,
            c.type,
            c.order_id,
            c.subject_id,
            c.created_at
        HAVING pg_catalog.count(cp.user_id) = 2
    ),
    ranked AS (
        SELECT
            id,
            pair_key,
            pg_catalog.row_number() OVER (
                PARTITION BY
                    type,
                    normalized_order_id,
                    normalized_subject_id,
                    pair_key
                ORDER BY
                    created_at ASC,
                    id ASC
            ) AS rn
        FROM candidates
    )
    UPDATE public.conversations c
    SET participant_pair_key = r.pair_key
    FROM ranked r
    WHERE c.id = r.id
      AND r.rn = 1;

    -- 6. Diagnosticar duplicados reales.
    WITH candidates AS (
        SELECT
            c.id,
            c.type,
            COALESCE(
                c.order_id,
                '00000000-0000-0000-0000-000000000000'::uuid
            ) AS normalized_order_id,
            COALESCE(
                pg_catalog.btrim(c.subject_id),
                ''
            ) AS normalized_subject_id,
            pg_catalog.min(cp.user_id::text)
                || ':' ||
            pg_catalog.max(cp.user_id::text) AS pair_key
        FROM public.conversations c
        JOIN public.conversation_participants cp
            ON cp.conversation_id = c.id
        GROUP BY
            c.id,
            c.type,
            c.order_id,
            c.subject_id
        HAVING pg_catalog.count(cp.user_id) = 2
    ),
    duplicate_groups AS (
        SELECT
            type,
            normalized_order_id,
            normalized_subject_id,
            pair_key,
            pg_catalog.count(*) AS total
        FROM candidates
        GROUP BY
            type,
            normalized_order_id,
            normalized_subject_id,
            pair_key
        HAVING pg_catalog.count(*) > 1
    )
    SELECT
        pg_catalog.count(*),
        COALESCE(
            pg_catalog.sum(total - 1),
            0
        )::integer
    INTO
        v_duplicate_groups,
        v_duplicate_conversations
    FROM duplicate_groups;

    RAISE NOTICE
        '00010: % grupos duplicados; % conversaciones adicionales quedan sin clave.',
        v_duplicate_groups,
        v_duplicate_conversations;
END;
$$;

-- Recrear el índice con la expresión definitiva.
DROP INDEX IF EXISTS public.idx_conversations_unique_context_pair;

CREATE UNIQUE INDEX idx_conversations_unique_context_pair
ON public.conversations (
    type,
    (
        COALESCE(
            order_id,
            '00000000-0000-0000-0000-000000000000'::uuid
        )
    ),
    (
        COALESCE(
            pg_catalog.btrim(subject_id),
            ''
        )
    ),
    participant_pair_key
)
WHERE participant_pair_key IS NOT NULL;

-- ============================================================================
-- 7. RPC PARA CREACIÓN ATÓMICA DE CONVERSACIONES
--
-- p_type usa public.conversation_type (igual que conversations.type).
-- ============================================================================

CREATE OR REPLACE FUNCTION public.create_conversation_with_participants(
    p_type public.conversation_type,
    p_participants jsonb,
    p_order_id uuid DEFAULT NULL,
    p_subject_id text DEFAULT NULL,
    p_subject_title text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid uuid := auth.uid();
    v_conv public.conversations%ROWTYPE;

    v_item jsonb;
    v_user_id uuid;
    v_claimed_role text;
    v_real_role text;
    v_active boolean;

    v_uid_1 uuid;
    v_uid_2 uuid;
    v_role_1 text;
    v_role_2 text;

    v_client_uid uuid;
    v_store_uid uuid;
    v_driver_uid uuid;

    v_caller_included boolean := false;
    v_pair_key text;
    v_subject text :=
        NULLIF(pg_catalog.btrim(COALESCE(p_subject_id, '')), '');
    v_title text :=
        NULLIF(pg_catalog.btrim(COALESCE(p_subject_title, '')), '');

    v_order_key uuid :=
        COALESCE(
            p_order_id,
            '00000000-0000-0000-0000-000000000000'::uuid
        );

    v_subject_key text :=
        COALESCE(
            NULLIF(pg_catalog.btrim(COALESCE(p_subject_id, '')), ''),
            ''
        );

    v_participants jsonb;
    v_participant_count integer;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    IF p_type IS NULL THEN
        RAISE EXCEPTION 'Tipo de conversación inválido'
            USING ERRCODE = '22023';
    END IF;

    IF p_participants IS NULL
       OR pg_catalog.jsonb_typeof(p_participants) <> 'array'
       OR pg_catalog.jsonb_array_length(p_participants) <> 2 THEN

        RAISE EXCEPTION
            'Se requieren exactamente dos participantes'
            USING ERRCODE = '22023';
    END IF;

    FOR v_item IN
        SELECT value
        FROM pg_catalog.jsonb_array_elements(p_participants)
    LOOP
        IF v_item IS NULL
           OR pg_catalog.jsonb_typeof(v_item) <> 'object' THEN
            RAISE EXCEPTION 'Cada participante debe ser un objeto JSON válido'
                USING ERRCODE = '22023';
        END IF;

        BEGIN
            v_user_id :=
                NULLIF(
                    pg_catalog.btrim(COALESCE(v_item->>'user_id', '')),
                    ''
                )::uuid;
        EXCEPTION
            WHEN invalid_text_representation THEN
                RAISE EXCEPTION 'user_id debe ser UUID válido'
                    USING ERRCODE = '22023';
        END;

        IF v_user_id IS NULL THEN
            RAISE EXCEPTION 'Falta user_id'
                USING ERRCODE = '22023';
        END IF;

        IF v_user_id = v_uid THEN
            v_caller_included := true;
        END IF;

        SELECT
            p.role::text,
            p.is_active
        INTO
            v_real_role,
            v_active
        FROM public.profiles p
        WHERE p.id = v_user_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'El participante % no existe',
                v_user_id
                USING ERRCODE = '23503';
        END IF;

        IF v_active IS DISTINCT FROM true THEN
            RAISE EXCEPTION
                'El participante está desactivado'
                USING ERRCODE = '42501';
        END IF;

        v_claimed_role :=
            NULLIF(
                pg_catalog.btrim(COALESCE(v_item->>'role', '')),
                ''
            );

        IF v_claimed_role IS NOT NULL
           AND v_claimed_role <> v_real_role THEN
            RAISE EXCEPTION
                'El rol declarado no coincide con el perfil real'
                USING ERRCODE = '42501';
        END IF;

        IF v_uid_1 IS NULL THEN
            v_uid_1 := v_user_id;
            v_role_1 := v_real_role;
        ELSIF v_user_id = v_uid_1 THEN
            RAISE EXCEPTION 'Participantes duplicados'
                USING ERRCODE = '22023';
        ELSE
            v_uid_2 := v_user_id;
            v_role_2 := v_real_role;
        END IF;
    END LOOP;

    IF v_uid_2 IS NULL OR NOT v_caller_included THEN
        RAISE EXCEPTION
            'El usuario autenticado debe ser uno de los dos participantes'
            USING ERRCODE = '42501';
    END IF;

    v_client_uid :=
        CASE
            WHEN v_role_1 = 'client' THEN v_uid_1
            WHEN v_role_2 = 'client' THEN v_uid_2
            ELSE NULL
        END;

    v_store_uid :=
        CASE
            WHEN v_role_1 = 'store' THEN v_uid_1
            WHEN v_role_2 = 'store' THEN v_uid_2
            ELSE NULL
        END;

    v_driver_uid :=
        CASE
            WHEN v_role_1 = 'driver' THEN v_uid_1
            WHEN v_role_2 = 'driver' THEN v_uid_2
            ELSE NULL
        END;

    -- ------------------------------------------------------------
    -- STORE INQUIRY
    -- ------------------------------------------------------------

    IF p_type = 'store_inquiry' THEN
        IF p_order_id IS NOT NULL OR v_subject IS NULL THEN
            RAISE EXCEPTION
                'store_inquiry requiere subject_id y no acepta order_id'
                USING ERRCODE = '22023';
        END IF;

        IF v_client_uid IS NULL OR v_store_uid IS NULL THEN
            RAISE EXCEPTION
                'store_inquiry requiere cliente y comercio'
                USING ERRCODE = '42501';
        END IF;

        IF v_subject !~*
            '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        THEN
            RAISE EXCEPTION 'subject_id debe ser UUID válido'
                USING ERRCODE = '22023';
        END IF;

        v_subject := v_subject::uuid::text;
        v_subject_key := v_subject;

        IF NOT EXISTS (
            SELECT 1
            FROM public.stores s
            WHERE s.id = v_subject::uuid
              AND s.owner_id = v_store_uid
              AND s.is_active IS TRUE
        ) THEN
            RAISE EXCEPTION
                'La tienda no existe, está inactiva o no pertenece al participante'
                USING ERRCODE = '42501';
        END IF;

    -- ------------------------------------------------------------
    -- SERVICE INQUIRY
    -- ------------------------------------------------------------

    ELSIF p_type = 'service_inquiry' THEN
        RAISE EXCEPTION
            'service_inquiry deshabilitado: no existe una tabla verificable de servicios'
            USING ERRCODE = '42501';

    -- ------------------------------------------------------------
    -- ORDER SUPPORT
    -- ------------------------------------------------------------

    ELSIF p_type = 'order_support' THEN
        IF p_order_id IS NULL OR v_subject IS NOT NULL THEN
            RAISE EXCEPTION
                'order_support requiere order_id y no acepta subject_id'
                USING ERRCODE = '22023';
        END IF;

        IF NOT (
            (v_client_uid IS NOT NULL AND v_store_uid IS NOT NULL)
            OR
            (v_client_uid IS NOT NULL AND v_driver_uid IS NOT NULL)
            OR
            (v_store_uid IS NOT NULL AND v_driver_uid IS NOT NULL)
        ) THEN
            RAISE EXCEPTION
                'Combinación de participantes no permitida'
                USING ERRCODE = '42501';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM public.orders o
            JOIN public.stores s
                ON s.id = o.store_id
            LEFT JOIN public.delivery_requests dr
                ON dr.order_id = o.id
            WHERE o.id = p_order_id
              AND (
                  v_client_uid IS NULL
                  OR o.customer_id = v_client_uid
              )
              AND (
                  v_store_uid IS NULL
                  OR s.owner_id = v_store_uid
              )
              AND (
                  v_driver_uid IS NULL
                  OR dr.assigned_driver_id = v_driver_uid
              )
        ) THEN
            RAISE EXCEPTION
                'Los participantes no corresponden al pedido'
                USING ERRCODE = '42501';
        END IF;

    -- ------------------------------------------------------------
    -- DIRECT
    -- ------------------------------------------------------------

    ELSIF p_type = 'direct' THEN
        IF p_order_id IS NOT NULL OR v_subject IS NOT NULL THEN
            RAISE EXCEPTION
                'direct no acepta order_id ni subject_id'
                USING ERRCODE = '22023';
        END IF;

        IF v_client_uid IS NOT NULL AND v_store_uid IS NOT NULL THEN
            IF NOT EXISTS (
                SELECT 1
                FROM public.orders o
                JOIN public.stores s
                    ON s.id = o.store_id
                WHERE o.customer_id = v_client_uid
                  AND s.owner_id = v_store_uid
            ) THEN
                RAISE EXCEPTION
                    'No existe vínculo entre cliente y comercio'
                    USING ERRCODE = '42501';
            END IF;

        ELSIF v_client_uid IS NOT NULL AND v_driver_uid IS NOT NULL THEN
            IF NOT EXISTS (
                SELECT 1
                FROM public.delivery_requests dr
                WHERE dr.customer_id = v_client_uid
                  AND dr.assigned_driver_id = v_driver_uid
            ) THEN
                RAISE EXCEPTION
                    'No existe vínculo entre cliente y repartidor'
                    USING ERRCODE = '42501';
            END IF;

        ELSIF v_store_uid IS NOT NULL AND v_driver_uid IS NOT NULL THEN
            IF NOT EXISTS (
                SELECT 1
                FROM public.delivery_requests dr
                JOIN public.stores s
                    ON s.id = dr.store_id
                WHERE s.owner_id = v_store_uid
                  AND dr.assigned_driver_id = v_driver_uid
            ) THEN
                RAISE EXCEPTION
                    'No existe vínculo entre comercio y repartidor'
                    USING ERRCODE = '42501';
            END IF;

        ELSE
            RAISE EXCEPTION
                'Combinación de roles no permitida para direct'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- ------------------------------------------------------------
    -- CLAVE CANÓNICA
    -- ------------------------------------------------------------

    IF v_uid_1::text <= v_uid_2::text THEN
        v_pair_key :=
            v_uid_1::text || ':' || v_uid_2::text;
    ELSE
        v_pair_key :=
            v_uid_2::text || ':' || v_uid_1::text;
    END IF;

    -- Serializar creaciones del mismo contexto y pareja.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            p_type::text || '|'
            || v_order_key::text || '|'
            || v_subject_key || '|'
            || v_pair_key,
            0
        )
    );

    -- Reutilizar conversación existente.
    SELECT *
    INTO v_conv
    FROM public.conversations c
    WHERE c.type = p_type
      AND COALESCE(
          c.order_id,
          '00000000-0000-0000-0000-000000000000'::uuid
      ) = v_order_key
      AND COALESCE(pg_catalog.btrim(c.subject_id), '') = v_subject_key
      AND c.participant_pair_key = v_pair_key
    LIMIT 1;

    IF NOT FOUND THEN
        INSERT INTO public.conversations (
            type,
            order_id,
            subject_id,
            subject_title,
            participant_pair_key
        )
        VALUES (
            p_type,
            p_order_id,
            v_subject,
            v_title,
            v_pair_key
        )
        ON CONFLICT (
            type,
            (COALESCE(
                order_id,
                '00000000-0000-0000-0000-000000000000'::uuid
            )),
            (COALESCE(pg_catalog.btrim(subject_id), '')),
            participant_pair_key
        )
        WHERE participant_pair_key IS NOT NULL
        DO NOTHING
        RETURNING * INTO v_conv;

        -- Si hubo conflicto, recuperar la conversación canónica.
        IF NOT FOUND THEN
            SELECT *
            INTO v_conv
            FROM public.conversations c
            WHERE c.type = p_type
              AND COALESCE(
                  c.order_id,
                  '00000000-0000-0000-0000-000000000000'::uuid
              ) = v_order_key
              AND COALESCE(pg_catalog.btrim(c.subject_id), '') = v_subject_key
              AND c.participant_pair_key = v_pair_key
            LIMIT 1;
        ELSE
            INSERT INTO public.conversation_participants (
                conversation_id,
                user_id,
                role
            )
            VALUES
                (v_conv.id, v_uid_1, v_role_1),
                (v_conv.id, v_uid_2, v_role_2);
        END IF;
    END IF;

    IF v_conv.id IS NULL THEN
        RAISE EXCEPTION
            'No se pudo recuperar la conversación creada'
            USING ERRCODE = '23503';
    END IF;

    -- Comprobar que la conversación conserva exactamente los dos miembros.
    SELECT
        pg_catalog.count(*),
        pg_catalog.jsonb_agg(
            pg_catalog.jsonb_build_object(
                'conversation_id', cp.conversation_id,
                'user_id', cp.user_id,
                'role', cp.role,
                'last_read_at', cp.last_read_at,
                'joined_at', cp.joined_at
            )
            ORDER BY cp.joined_at
        )
    INTO
        v_participant_count,
        v_participants
    FROM public.conversation_participants cp
    WHERE cp.conversation_id = v_conv.id;

    IF v_participant_count <> 2 THEN
        RAISE EXCEPTION
            'La conversación existente tiene una cantidad de participantes inválida'
            USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.conversation_participants cp
        WHERE cp.conversation_id = v_conv.id
          AND cp.user_id = v_uid_1
    ) OR NOT EXISTS (
        SELECT 1
        FROM public.conversation_participants cp
        WHERE cp.conversation_id = v_conv.id
          AND cp.user_id = v_uid_2
    ) THEN
        RAISE EXCEPTION
            'Los participantes existentes no coinciden con la solicitud'
            USING ERRCODE = '23514';
    END IF;

    RETURN pg_catalog.jsonb_build_object(
        'id', v_conv.id,
        'type', v_conv.type,
        'order_id', v_conv.order_id,
        'subject_id', v_conv.subject_id,
        'subject_title', v_conv.subject_title,
        'created_at', v_conv.created_at,
        'updated_at', v_conv.updated_at,
        'conversation_participants',
            COALESCE(v_participants, '[]'::jsonb)
    );
END;
$$;

REVOKE ALL
ON FUNCTION public.create_conversation_with_participants(
    public.conversation_type,
    jsonb,
    uuid,
    text,
    text
)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.create_conversation_with_participants(
    public.conversation_type,
    jsonb,
    uuid,
    text,
    text
)
TO authenticated;

-- ============================================================================
-- 8. REALTIME
-- ============================================================================

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_catalog.pg_publication
        WHERE pubname = 'supabase_realtime'
    ) THEN
        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = 'conversations'
        ) THEN
            ALTER PUBLICATION supabase_realtime
                ADD TABLE public.conversations;
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = 'conversation_participants'
        ) THEN
            ALTER PUBLICATION supabase_realtime
                ADD TABLE public.conversation_participants;
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = 'chat_messages'
        ) THEN
            ALTER PUBLICATION supabase_realtime
                ADD TABLE public.chat_messages;
        END IF;
    END IF;
END;
$$;

COMMIT;

-- ============================================================================
-- FIN DE 00010
-- ============================================================================
