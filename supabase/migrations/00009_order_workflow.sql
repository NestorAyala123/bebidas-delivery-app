-- =============================================================================
-- MIGRACIÓN 00009: Flujo de pedido — rechazo con motivo y reparto (v3)
-- =============================================================================
-- ESTADO: PROPUESTA — NO APLICAR hasta recibir autorización expresa.
--
-- Correcciones respecto a v2:
--
--   v3.1 — VENTANA EN looking_for_driver (punto crítico):
--     La v2 incluía 'looking_for_driver' en el WHEN general del CASE sin
--     ningún control adicional. Un comercio podía llamar:
--       update_order_status(order_id, 'looking_for_driver')
--     sobre un pedido 'external_delivery' en estado 'confirmed' y alcanzar
--     ese estado sin que existiera ninguna delivery_request activa.
--     Corrección: 'looking_for_driver' recibe su propio WHEN que verifica
--     que el pedido es 'external_delivery' Y que ya existe una
--     delivery_request activa (status NOT IN ('delivered','cancelled')).
--     Si no existe, lanza 'delivery_request_required'.
--
--   v3.2 — PROTECCIÓN DE TRANSICIONES DESDE 'created':
--     El dominio Dart (Order._canTransitionTo) solo permite desde 'created'
--     → confirmed | rejected | cancelled. Ningún otro estado es alcanzable
--     directamente desde 'created'. Se añade un bloqueo explícito antes del
--     CASE para estados que no deben alcanzarse desde 'created': preparing,
--     ready_for_*, looking_for_driver, no_drivers_available, driver_assigned,
--     in_delivery, delivered.
--
--   v3.3 — PRUEBA ESTRUCTURAL en el archivo SQL mismo:
--     Se añade una sección de verificaciones SQL ejecutables para confirmar
--     que un pedido external_delivery no puede quedar en looking_for_driver
--     sin delivery_request (V10, ejecutable desde SQL Editor).
--
-- Invariantes conservados:
--   - confirmed + external_delivery → use_confirm_dispatch (de v2).
--   - p_rejection_reason obligatorio para rejected (de v2).
--   - DROP + firma única de 3 parámetros (de v2).
--   - confirm_order_and_dispatch_if_needed como única vía de confirmación
--     para external_delivery (de v2).
--   - Atomicidad, FOR UPDATE, historial (de v2).
-- =============================================================================


-- =============================================================================
-- PASO 0: LIMPIAR LA FIRMA DE 2 PARÁMETROS DE 00002
-- =============================================================================
-- DROP elimina la función de 00002 (search_path = public, 2 params).
-- La nueva firma de 3 params con DEFAULT NULL es retrocompatible.
REVOKE ALL ON FUNCTION update_order_status(uuid, public.order_status)
    FROM PUBLIC, anon, authenticated, service_role;
DROP FUNCTION IF EXISTS update_order_status(uuid, public.order_status);


-- =============================================================================
-- A. update_order_status — firma única de 3 parámetros (retrocompatible)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.update_order_status(
    p_order_id         uuid,
    p_status           public.order_status,
    p_rejection_reason text DEFAULT NULL
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller         uuid;
    v_order          public.orders;
    v_store_owner_id uuid;
    v_driver_id      uuid;
    v_dr_exists      boolean;
BEGIN
    -- Identidad del llamante desde el JWT
    v_caller := auth.uid();
    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para actualizar el estado del pedido.'
            USING ERRCODE = 'P0001';
    END IF;

    -- Bloquear el pedido (FOR UPDATE: previene race conditions)
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido % no existe.', p_order_id
            USING ERRCODE = 'P0002';
    END IF;

    -- Resolver propietario de la tienda y repartidor activo
    SELECT owner_id INTO v_store_owner_id
      FROM public.stores WHERE id = v_order.store_id;

    SELECT assigned_driver_id INTO v_driver_id
      FROM public.delivery_requests
     WHERE order_id = p_order_id
       AND status NOT IN ('delivered', 'cancelled')
     LIMIT 1;

    -- ── v3.2: Bloqueo de transiciones inválidas desde 'created' ──────────────
    -- El dominio solo permite created → confirmed | rejected | cancelled.
    -- Bloquear cualquier otro destino cuando el pedido está en 'created'.
    IF v_order.status = 'created'
       AND p_status NOT IN ('confirmed', 'rejected', 'cancelled') THEN
        RAISE EXCEPTION 'invalid_transition: El pedido en estado ''created'' no puede pasar directamente a %. '
                        'Los únicos destinos válidos son: confirmed, rejected, cancelled.',
                        p_status
            USING ERRCODE = 'P0021';
    END IF;

    -- ── De v2: 'confirmed' + external_delivery → usar confirm_order_and_dispatch ──
    IF p_status = 'confirmed'
       AND v_order.delivery_method = 'external_delivery' THEN
        RAISE EXCEPTION 'use_confirm_dispatch: Para pedidos de repartidor externo, '
                        'usa confirm_order_and_dispatch_if_needed en lugar de '
                        'update_order_status.'
            USING ERRCODE = 'P0023';
    END IF;

    -- ── De v2: motivo de rechazo obligatorio ──────────────────────────────────
    IF p_status = 'rejected' THEN
        IF p_rejection_reason IS NULL OR length(trim(p_rejection_reason)) = 0 THEN
            RAISE EXCEPTION 'missing_rejection_reason: El motivo de rechazo es obligatorio.'
                USING ERRCODE = 'P0019';
        END IF;
    END IF;

    -- ── v3.1: 'looking_for_driver' requiere delivery_request activa ───────────
    -- Esta validación se hace ANTES del CASE de autorización para que el
    -- error semántico sea más claro que el de autorización.
    IF p_status = 'looking_for_driver' THEN
        IF v_order.delivery_method <> 'external_delivery' THEN
            RAISE EXCEPTION 'invalid_delivery_method: looking_for_driver solo aplica a pedidos de repartidor externo.'
                USING ERRCODE = 'P0024';
        END IF;
        SELECT EXISTS (
            SELECT 1 FROM public.delivery_requests
             WHERE order_id = p_order_id
               AND status NOT IN ('delivered', 'cancelled')
        ) INTO v_dr_exists;
        IF NOT v_dr_exists THEN
            RAISE EXCEPTION 'delivery_request_required: No existe una solicitud de reparto activa para '
                            'el pedido %. Usa confirm_order_and_dispatch_if_needed para crearla.',
                            p_order_id
                USING ERRCODE = 'P0025';
        END IF;
    END IF;

    -- ── Autorización según el estado de destino ───────────────────────────────
    CASE
        -- El comercio controla confirmación (non-external), rechazo y preparación
        WHEN p_status IN ('confirmed', 'rejected', 'preparing',
                          'ready_for_pickup', 'ready_for_delivery',
                          'no_drivers_available') THEN
            IF v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el comercio puede ejecutar la transición a %.', p_status
                    USING ERRCODE = 'P0020';
            END IF;

        -- looking_for_driver: comercio, pero solo si ya existe delivery_request
        -- (el control de existencia se hizo arriba; aquí solo verificamos autor)
        WHEN p_status = 'looking_for_driver' THEN
            IF v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el comercio puede ejecutar la transición a looking_for_driver.'
                    USING ERRCODE = 'P0020';
            END IF;

        WHEN p_status = 'cancelled' THEN
            IF v_caller <> v_order.customer_id AND v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el cliente o el comercio pueden cancelar el pedido.'
                    USING ERRCODE = 'P0020';
            END IF;

        WHEN p_status IN ('driver_assigned', 'in_delivery', 'delivered') THEN
            IF v_driver_id IS NULL OR v_caller <> v_driver_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el repartidor asignado puede ejecutar la transición a %.', p_status
                    USING ERRCODE = 'P0020';
            END IF;

        ELSE
            RAISE EXCEPTION 'invalid_status: Transición a % no reconocida por update_order_status.', p_status
                USING ERRCODE = 'P0021';
    END CASE;

    -- Registrar en historial
    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (p_order_id, p_status, now());

    -- Actualizar el pedido (rejection_reason atómica)
    UPDATE public.orders
       SET status           = p_status,
           rejection_reason = CASE
                                  WHEN p_status = 'rejected'
                                  THEN trim(p_rejection_reason)
                                  ELSE rejection_reason
                              END,
           confirmed_at     = CASE
                                  WHEN p_status = 'confirmed' AND confirmed_at IS NULL
                                  THEN now()
                                  ELSE confirmed_at
                              END,
           updated_at       = now()
     WHERE id = p_order_id;

    RETURN (SELECT row_to_json(o) FROM public.orders o WHERE o.id = p_order_id);
END;
$$;

-- Permisos
REVOKE EXECUTE ON FUNCTION public.update_order_status(
    uuid, public.order_status, text
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.update_order_status(
    uuid, public.order_status, text
) FROM anon;
REVOKE EXECUTE ON FUNCTION public.update_order_status(
    uuid, public.order_status, text
) FROM service_role;
GRANT EXECUTE ON FUNCTION public.update_order_status(
    uuid, public.order_status, text
) TO authenticated;


-- =============================================================================
-- B. confirm_order_and_dispatch_if_needed — única vía para external_delivery
-- =============================================================================
-- Garantiza que confirmación + delivery_request ocurren en la MISMA transacción.
-- Para 'own_delivery' y 'pickup_at_store': confirma sin crear delivery_request.
-- =============================================================================
CREATE OR REPLACE FUNCTION public.confirm_order_and_dispatch_if_needed(
    p_order_id    uuid,
    p_distance_km double precision DEFAULT NULL
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller     uuid;
    v_order      public.orders;
    v_owner_id   uuid;
    v_dr_id      uuid;
    v_ref_fare   numeric(10, 2);
    c_base_fee   constant numeric          := 1.50;
    c_per_km     constant numeric          := 0.50;
    c_max_km     constant double precision := 50.0;
BEGIN
    v_caller := auth.uid();
    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación.'
            USING ERRCODE = 'P0001';
    END IF;

    -- FOR UPDATE antes de leer el estado: evita TOCTOU
    SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido % no existe.', p_order_id
            USING ERRCODE = 'P0002';
    END IF;

    -- Solo el dueño de la tienda puede confirmar
    SELECT owner_id INTO v_owner_id
      FROM public.stores WHERE id = v_order.store_id;
    IF v_caller IS DISTINCT FROM v_owner_id THEN
        RAISE EXCEPTION 'unauthorized: Solo el comercio puede confirmar el pedido.'
            USING ERRCODE = 'P0020';
    END IF;

    -- Solo desde 'created'
    IF v_order.status <> 'created' THEN
        RAISE EXCEPTION 'invalid_transition: El pedido está en estado % y no puede confirmarse.', v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    -- Validar distancia si se proporciona
    IF p_distance_km IS NOT NULL
       AND (p_distance_km < 0 OR p_distance_km > c_max_km) THEN
        RAISE EXCEPTION 'invalid_distance: La distancia debe estar entre 0 y % km.', c_max_km
            USING ERRCODE = 'P0014';
    END IF;

    -- ── CONFIRMACIÓN ──────────────────────────────────────────────────────────
    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (p_order_id, 'confirmed', now());

    UPDATE public.orders
       SET status       = 'confirmed',
           confirmed_at = now(),
           updated_at   = now()
     WHERE id = p_order_id;

    -- ── REPARTO (solo external_delivery) ──────────────────────────────────────
    IF v_order.delivery_method = 'external_delivery' THEN

        -- Anti-duplicados explícito (el índice UNIQUE parcial es la barrera
        -- de concurrencia; esta comprobación produce un mensaje claro)
        SELECT id INTO v_dr_id
          FROM public.delivery_requests
         WHERE order_id = p_order_id
           AND status NOT IN ('delivered', 'cancelled')
         LIMIT 1;
        IF v_dr_id IS NOT NULL THEN
            RAISE EXCEPTION 'duplicate_delivery_request: Ya existe una solicitud activa para el pedido %.',
                p_order_id
                USING ERRCODE = 'P0022';
        END IF;

        -- Tarifa referencial: 1.50 + 0.50 × km (misma fórmula que DeliveryFee.calculate)
        v_ref_fare := round(
            c_base_fee + (COALESCE(p_distance_km, 0.0)::numeric * c_per_km),
            2
        );

        -- INSERT de delivery_request respetando todos los NOT NULL y CHECK:
        --   origin_address    = stores.address   (NOT NULL, CHECK length > 0)
        --   destination_addr  = orders.delivery_address (NOT NULL, CHECK length > 0)
        --   reference_fare    = calculada ≥ 0 (NOT NULL, CHECK >= 0)
        --   distance_km       = nullable en el esquema (NULL si no se proporciona)
        --   status            = DEFAULT 'pending_offer' (omitido del INSERT)
        --   assigned_driver_id = NULL implícito (correcto para pending_offer)
        INSERT INTO public.delivery_requests (
            order_id, customer_id, store_id,
            origin_address, destination_address,
            distance_km, reference_fare,
            created_at, updated_at
        )
        SELECT
            p_order_id,
            v_order.customer_id,
            v_order.store_id,
            s.address,
            v_order.delivery_address,
            p_distance_km,
            v_ref_fare,
            now(),
            now()
          FROM public.stores s
         WHERE s.id = v_order.store_id;

        -- Avanzar a 'looking_for_driver' en la MISMA transacción
        INSERT INTO public.order_status_history (order_id, status, changed_at)
        VALUES (p_order_id, 'looking_for_driver', now());

        UPDATE public.orders
           SET status     = 'looking_for_driver',
               updated_at = now()
         WHERE id = p_order_id;

    END IF;
    -- Para 'store_delivery' y 'pickup_at_store': queda en 'confirmed';
    -- el comercio avanza manualmente con update_order_status.

    RETURN (SELECT row_to_json(o) FROM public.orders o WHERE o.id = p_order_id);
END;
$$;

-- Permisos
REVOKE EXECUTE ON FUNCTION public.confirm_order_and_dispatch_if_needed(
    uuid, double precision
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.confirm_order_and_dispatch_if_needed(
    uuid, double precision
) FROM anon;
REVOKE EXECUTE ON FUNCTION public.confirm_order_and_dispatch_if_needed(
    uuid, double precision
) FROM service_role;
GRANT EXECUTE ON FUNCTION public.confirm_order_and_dispatch_if_needed(
    uuid, double precision
) TO authenticated;


-- =============================================================================
-- CONSULTAS DE VERIFICACIÓN POST-INSTALACIÓN
-- =============================================================================

-- V1. Una sola firma de update_order_status (3 parámetros, NO 2)
SELECT proname, pronargs, pg_get_function_arguments(oid) AS args,
       prosecdef, proconfig
  FROM pg_proc
 WHERE proname = 'update_order_status'
   AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: 1 fila, pronargs = 3, prosecdef = true, proconfig = '{search_path=}'

-- V2. confirm_order_and_dispatch_if_needed instalada
SELECT proname, pronargs, pg_get_function_arguments(oid) AS args,
       prosecdef, proconfig
  FROM pg_proc
 WHERE proname = 'confirm_order_and_dispatch_if_needed'
   AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: 1 fila, pronargs = 2, prosecdef = true, proconfig = '{search_path=}'

-- V3. Permisos: solo authenticated en ambas funciones
SELECT routine_name, grantee, privilege_type
  FROM information_schema.routine_privileges
 WHERE specific_schema = 'public'
   AND routine_name IN ('update_order_status',
                        'confirm_order_and_dispatch_if_needed')
 ORDER BY routine_name, grantee;
-- Esperado: solo 'authenticated' con EXECUTE.

-- V4. has_function_privilege
SELECT
    has_function_privilege('anon',
        'public.update_order_status(uuid,order_status,text)'::regprocedure,
        'EXECUTE') AS anon_puede,            -- false
    has_function_privilege('authenticated',
        'public.update_order_status(uuid,order_status,text)'::regprocedure,
        'EXECUTE') AS auth_puede,            -- true
    has_function_privilege('service_role',
        'public.update_order_status(uuid,order_status,text)'::regprocedure,
        'EXECUTE') AS sr_puede;              -- false

-- V5. [FUNCIONAL-JWT] Rechazo sin motivo → missing_rejection_reason
--   SELECT public.update_order_status('<order_id>', 'rejected', '');
--   SELECT public.update_order_status('<order_id>', 'rejected', NULL);

-- V6. [FUNCIONAL-JWT] confirmed + external_delivery vía update_order_status → use_confirm_dispatch
--   SELECT public.update_order_status('<order_ext>', 'confirmed');

-- V7. [FUNCIONAL-JWT] looking_for_driver sin delivery_request → delivery_request_required
--   (Crear un pedido external_delivery, confirmarlo con confirm_order_and_dispatch,
--   luego cancelar la delivery_request; volver a llamar:)
--   SELECT public.update_order_status('<order_ext>', 'looking_for_driver');
-- Esperado: EXCEPTION 'delivery_request_required'

-- V8. [FUNCIONAL-JWT] Transición directa desde created a preparing → invalid_transition
--   SELECT public.update_order_status('<order_created>', 'preparing');
-- Esperado: EXCEPTION 'invalid_transition: ... created ...no puede pasar directamente a preparing'

-- V9. [FUNCIONAL-JWT] Flujo external_delivery completo vía confirm_order_and_dispatch_if_needed
--   SELECT public.confirm_order_and_dispatch_if_needed('<order_ext>', 4.0);
-- Esperado:
--   orders.status = 'looking_for_driver'
--   delivery_requests: 1 fila, status = 'pending_offer'
--   order_status_history: filas created → confirmed → looking_for_driver

-- V10. [SQL-ADMIN] Verificar invariante: ningún pedido external_delivery en
--   looking_for_driver sin delivery_request activa (posible en datos previos)
SELECT o.id, o.status, o.delivery_method
  FROM public.orders o
 WHERE o.delivery_method = 'external_delivery'
   AND o.status IN ('looking_for_driver', 'confirmed')
   AND NOT EXISTS (
       SELECT 1 FROM public.delivery_requests dr
        WHERE dr.order_id = o.id
          AND dr.status NOT IN ('delivered', 'cancelled')
   );
-- Esperado tras aplicar esta migración: 0 filas.
-- Si aparecen filas: son pedidos en estado inconsistente previos a 00009.
-- Acción: ejecutar confirm_order_and_dispatch_if_needed para cada uno
-- o cancelar el pedido.
