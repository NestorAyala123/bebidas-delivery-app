-- ============================================================================
-- 00012_atomic_delivery_completion.sql
-- PROPUESTA — NO APLICAR hasta validar en staging contra el esquema real.
--
-- Etapa B.3.4 — Finalización atómica de pedidos y entregas:
--   Reemplaza `public.update_order_status(uuid, public.order_status, text)` de
--   la migración 00011 para que completar un pedido (`p_status = 'delivered'`)
--   en modalidad `external_delivery` actualice también su `delivery_requests`
--   activa a `'delivered'` y dispare el trigger
--   `release_driver_on_delivery_finish` dentro de la misma transacción.
--
-- Garantías preservadas de 00011:
--   - Orden canónico de bloqueos: `delivery_requests -> orders -> profiles`.
--   - Validación de usuario autenticado y perfil activo (`profiles.is_active`).
--   - Matriz completa de transiciones válidas por `delivery_method`.
--   - Sincronización de cancelación (`orders` + `delivery_requests` + `delivery_offers`
--     + liberación del repartidor).
--   - No modifica solicitudes ya finalizadas (`delivered` / `cancelled`).
--   - `SECURITY DEFINER`, `SET search_path = ''`, `REVOKE PUBLIC, anon`,
--     `GRANT EXECUTE ... TO authenticated`.
-- ============================================================================

BEGIN;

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
    v_caller         uuid := auth.uid();
    v_caller_active  boolean;
    v_active_dr      public.delivery_requests;
    v_has_active_dr  boolean := false;
    v_order          public.orders;
    v_store_owner_id uuid;
    v_driver_id      uuid;
    v_dr_exists      boolean;
    v_allowed_matrix boolean;
BEGIN
    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para actualizar el estado del pedido.'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT p.is_active
    INTO v_caller_active
    FROM public.profiles p
    WHERE p.id = v_caller;

    IF NOT FOUND OR v_caller_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente.'
            USING ERRCODE = '42501';
    END IF;

    -- Orden canónico de bloqueos: delivery_requests -> orders -> profiles.
    -- Tanto en cancelación como en finalización ('delivered'), bloqueamos
    -- primero la solicitud de entrega activa (si existe) para evitar deadlocks.
    IF p_status IN ('cancelled', 'delivered') THEN
        SELECT * INTO v_active_dr
        FROM public.delivery_requests
        WHERE order_id = p_order_id
          AND status NOT IN ('delivered', 'cancelled')
        ORDER BY created_at DESC
        LIMIT 1
        FOR UPDATE;

        v_has_active_dr := FOUND;
    END IF;

    SELECT * INTO v_order
    FROM public.orders
    WHERE id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido % no existe.', p_order_id
            USING ERRCODE = 'P0002';
    END IF;

    IF p_status IS NULL THEN
        RAISE EXCEPTION 'invalid_status: El estado de destino es obligatorio.'
            USING ERRCODE = '22023';
    END IF;

    IF p_status = v_order.status THEN
        RAISE EXCEPTION 'invalid_transition: El pedido ya se encuentra en estado %.', p_status
            USING ERRCODE = 'P0021';
    END IF;

    IF v_order.status IN ('delivered', 'rejected', 'cancelled') THEN
        RAISE EXCEPTION 'invalid_transition: El pedido está en estado terminal %.', v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    -- Matriz completa de transiciones válidas (Order._canTransitionTo + OrderFlowService).
    v_allowed_matrix := CASE v_order.status
        WHEN 'created' THEN
            p_status IN ('confirmed', 'rejected', 'cancelled')
        WHEN 'confirmed' THEN
            p_status IN ('preparing', 'cancelled')
            OR (v_order.delivery_method = 'external_delivery' AND p_status = 'looking_for_driver')
        WHEN 'preparing' THEN
            p_status = 'cancelled'
            OR (v_order.delivery_method = 'pickup' AND p_status = 'ready_for_pickup')
            OR (v_order.delivery_method = 'store_delivery' AND p_status = 'ready_for_delivery')
            OR (v_order.delivery_method = 'external_delivery' AND p_status = 'looking_for_driver')
        WHEN 'ready_for_pickup' THEN
            p_status = 'cancelled'
            OR (v_order.delivery_method = 'pickup' AND p_status = 'picked_up')
        WHEN 'picked_up' THEN
            v_order.delivery_method = 'pickup' AND p_status = 'delivered'
        WHEN 'ready_for_delivery' THEN
            p_status = 'cancelled'
            OR (v_order.delivery_method = 'store_delivery' AND p_status = 'in_delivery')
        WHEN 'looking_for_driver' THEN
            v_order.delivery_method = 'external_delivery'
            AND p_status IN ('no_drivers_available', 'driver_assigned', 'confirmed', 'cancelled')
        WHEN 'no_drivers_available' THEN
            p_status IN ('preparing', 'cancelled')
            OR (v_order.delivery_method = 'external_delivery' AND p_status = 'looking_for_driver')
        WHEN 'driver_assigned' THEN
            v_order.delivery_method = 'external_delivery'
            AND p_status IN ('in_delivery', 'cancelled')
        WHEN 'in_delivery' THEN
            v_order.delivery_method IN ('store_delivery', 'external_delivery')
            AND p_status = 'delivered'
        ELSE false
    END;

    IF NOT v_allowed_matrix THEN
        RAISE EXCEPTION 'invalid_transition: Transición no permitida de % a % para modalidad %.',
            v_order.status, p_status, v_order.delivery_method
            USING ERRCODE = 'P0021';
    END IF;

    IF p_status = 'confirmed'
       AND v_order.delivery_method = 'external_delivery'
       AND v_order.status = 'created' THEN
        RAISE EXCEPTION 'use_confirm_dispatch: Para pedidos de repartidor externo, '
                        'usa confirm_order_and_dispatch_if_needed en lugar de '
                        'update_order_status.'
            USING ERRCODE = 'P0023';
    END IF;

    IF p_status = 'rejected' THEN
        IF p_rejection_reason IS NULL OR pg_catalog.length(pg_catalog.btrim(p_rejection_reason)) = 0 THEN
            RAISE EXCEPTION 'missing_rejection_reason: El motivo de rechazo es obligatorio.'
                USING ERRCODE = 'P0019';
        END IF;
    END IF;

    IF p_status = 'looking_for_driver' THEN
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

    SELECT owner_id INTO v_store_owner_id
    FROM public.stores
    WHERE id = v_order.store_id;

    SELECT assigned_driver_id INTO v_driver_id
    FROM public.delivery_requests
    WHERE order_id = p_order_id
      AND (
          status NOT IN ('delivered', 'cancelled')
          OR (p_status = 'delivered' AND status = 'delivered')
      )
    ORDER BY created_at DESC
    LIMIT 1;

    CASE
        WHEN p_status IN ('confirmed', 'rejected', 'preparing',
                          'ready_for_pickup', 'ready_for_delivery',
                          'no_drivers_available', 'looking_for_driver') THEN
            IF v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el comercio puede ejecutar la transición a %.', p_status
                    USING ERRCODE = 'P0020';
            END IF;

        WHEN p_status = 'picked_up' THEN
            IF v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el comercio puede marcar retiro en tienda.'
                    USING ERRCODE = 'P0020';
            END IF;

        WHEN p_status = 'cancelled' THEN
            IF v_caller <> v_order.customer_id AND v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el cliente o el comercio pueden cancelar el pedido.'
                    USING ERRCODE = 'P0020';
            END IF;

            IF v_has_active_dr THEN
                IF v_active_dr.status NOT IN ('pending_offer', 'driver_assigned') THEN
                    RAISE EXCEPTION 'invalid_request_status: No se puede cancelar el pedido porque la entrega está en estado %.', v_active_dr.status
                        USING ERRCODE = 'P0021';
                END IF;

                PERFORM pg_catalog.set_config('app.delivery_rpc_context', 'cancel', true);

                UPDATE public.delivery_requests
                SET status     = 'cancelled',
                    updated_at = pg_catalog.now()
                WHERE id = v_active_dr.id;

                PERFORM pg_catalog.set_config('app.delivery_rpc_context', '', true);

                UPDATE public.delivery_offers
                SET status       = 'expired',
                    responded_at = pg_catalog.now()
                WHERE delivery_request_id = v_active_dr.id
                  AND status = 'pending'
                  AND expires_at IS NOT NULL
                  AND expires_at <= pg_catalog.now();

                UPDATE public.delivery_offers
                SET status       = 'discarded',
                    responded_at = pg_catalog.now()
                WHERE delivery_request_id = v_active_dr.id
                  AND status = 'pending';
            END IF;

        WHEN p_status = 'driver_assigned' THEN
            IF v_driver_id IS NULL OR v_caller <> v_driver_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el repartidor asignado puede ejecutar la transición a driver_assigned.'
                    USING ERRCODE = 'P0020';
            END IF;

        WHEN p_status IN ('in_delivery', 'delivered') THEN
            IF v_order.delivery_method = 'external_delivery' THEN
                IF v_driver_id IS NULL OR v_caller <> v_driver_id THEN
                    RAISE EXCEPTION 'unauthorized: Solo el repartidor asignado puede ejecutar la transición a %.', p_status
                        USING ERRCODE = 'P0020';
                END IF;

                -- Finalización atómica: al completar el pedido external_delivery,
                -- se completa también su delivery_request activa (si aún no es terminal).
                -- El trigger AFTER UPDATE `trg_delivery_requests_release_driver`
                -- libera al repartidor en esta misma transacción.
                IF p_status = 'delivered' AND v_has_active_dr THEN
                    IF v_active_dr.status <> 'on_the_way' THEN
                        RAISE EXCEPTION 'invalid_request_status: La entrega está en estado % y debe estar en on_the_way para completarse.', v_active_dr.status
                            USING ERRCODE = 'P0021';
                    END IF;

                    UPDATE public.delivery_requests
                    SET status     = 'delivered',
                        updated_at = pg_catalog.now()
                    WHERE id = v_active_dr.id;
                END IF;
            ELSE
                IF v_caller <> v_store_owner_id THEN
                    RAISE EXCEPTION 'unauthorized: Solo el comercio puede ejecutar la transición a %.', p_status
                        USING ERRCODE = 'P0020';
                END IF;
            END IF;

        ELSE
            RAISE EXCEPTION 'invalid_status: Transición a % no reconocida por update_order_status.', p_status
                USING ERRCODE = 'P0021';
    END CASE;

    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (p_order_id, p_status, pg_catalog.now());

    UPDATE public.orders
    SET status           = p_status,
        rejection_reason = CASE
                               WHEN p_status = 'rejected'
                               THEN pg_catalog.btrim(p_rejection_reason)
                               ELSE rejection_reason
                           END,
        confirmed_at     = CASE
                               WHEN p_status = 'confirmed' AND confirmed_at IS NULL
                               THEN pg_catalog.now()
                               ELSE confirmed_at
                           END,
        updated_at       = pg_catalog.now()
    WHERE id = p_order_id;

    RETURN (
        SELECT pg_catalog.row_to_json(o)
        FROM public.orders o
        WHERE o.id = p_order_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.update_order_status(uuid, public.order_status, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_order_status(uuid, public.order_status, text)
    TO authenticated;

COMMIT;
