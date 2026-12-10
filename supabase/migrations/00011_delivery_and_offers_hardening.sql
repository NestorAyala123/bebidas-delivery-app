-- ============================================================================
-- 00011_delivery_and_offers_hardening.sql
-- PROPUESTA — NO APLICAR hasta validar en staging contra el esquema real.
--
-- Auditoría y endurecimiento integral de `delivery`, `delivery_offers` y
-- sincronización con `orders` sobre el esquema 00001–00010:
--   1. Reemplazo de `one_pending_offer_per_driver_per_request` (UNIQUE global)
--      por índice único parcial `WHERE status = 'pending'` e idempotencia de
--      `idx_one_active_delivery_per_order` en `delivery_requests`.
--   2. `profiles.driver_status`, `set_driver_availability` restringido a
--      `'available'` | `'offline'` (`'busy'` exclusivo automático) y
--      `get_registered_drivers` endurecido (cuenta activa y roles autorizados).
--   3. Guardián `BEFORE UPDATE` en `delivery_requests` que valida contexto RPC
--      específico (`update_offer` | `accept` | `cancel`), protege columnas
--      inmutables y exige transiciones paso a paso (`DeliveryLifecycleService`),
--      más trigger `AFTER UPDATE` para liberar al repartidor al finalizar.
--   4. `update_customer_offer(p_delivery_request_id, p_new_offer)` con perfil
--      activo, máximo 2 decimales e integridad con `orders`.
--   5. `expire_overdue_delivery_offers`, `reject_delivery_offer`,
--      `accept_delivery_offer` (exclusivo `driver_status = 'available'`) y
--      `cancel_delivery_request` (correspondencia exacta de estados entre
--      `delivery_requests` y `orders`) con orden canónico de bloqueos
--      `delivery_requests -> orders -> delivery_offers -> profiles`.
--   6. Hardening de `update_order_status` (de 00009): perfil activo, matriz
--      completa de transiciones válidas por `delivery_method` y cancelación
--      sincronizada con `delivery_requests` y `delivery_offers`.
--   7. Permisos explícitos (`REVOKE PUBLIC, anon`, triggers revocados también
--      de `authenticated`), `SECURITY DEFINER`, `SET search_path = ''` y
--      publicación idempotente en `supabase_realtime`.
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. ÍNDICES ÚNICOS PARCIALES EN delivery_offers Y delivery_requests
-- ============================================================================

ALTER TABLE public.delivery_offers
    DROP CONSTRAINT IF EXISTS one_pending_offer_per_driver_per_request;

DROP INDEX IF EXISTS public.idx_delivery_offers_one_pending_per_driver_request;

CREATE UNIQUE INDEX idx_delivery_offers_one_pending_per_driver_request
    ON public.delivery_offers (delivery_request_id, driver_id)
    WHERE status = 'pending';

-- Garantiza en BD que un pedido nunca conserve más de una solicitud activa.
CREATE UNIQUE INDEX IF NOT EXISTS idx_one_active_delivery_per_order
    ON public.delivery_requests (order_id)
    WHERE status NOT IN ('delivered', 'cancelled');

-- ============================================================================
-- 2. DISPONIBILIDAD DE REPARTIDOR Y DIRECTORIO SEGURO
-- ============================================================================

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS driver_status public.driver_status NOT NULL DEFAULT 'offline';

CREATE OR REPLACE FUNCTION public.set_driver_availability(
    p_status public.driver_status
)
RETURNS public.driver_status
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid    uuid := auth.uid();
    v_role   public.user_role;
    v_active boolean;
    v_busy   boolean;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    -- El estado 'busy' es exclusivamente automático (al aceptar/finalizar entrega).
    IF p_status IS NULL OR p_status NOT IN ('available', 'offline') THEN
        RAISE EXCEPTION 'invalid_status: Solo se permite establecer disponibilidad en available u offline'
            USING ERRCODE = '22023';
    END IF;

    SELECT p.role, p.is_active
    INTO v_role, v_active
    FROM public.profiles p
    WHERE p.id = v_uid
    FOR UPDATE;

    IF NOT FOUND OR v_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente'
            USING ERRCODE = '42501';
    END IF;

    IF v_role <> 'driver' THEN
        RAISE EXCEPTION 'unauthorized: Solo los repartidores pueden cambiar su disponibilidad'
            USING ERRCODE = '42501';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.delivery_requests dr
        WHERE dr.assigned_driver_id = v_uid
          AND dr.status NOT IN ('delivered', 'cancelled')
    ) INTO v_busy;

    IF v_busy THEN
        RAISE EXCEPTION 'driver_busy: Tienes una entrega activa en curso'
            USING ERRCODE = 'P0025';
    END IF;

    UPDATE public.profiles
    SET driver_status = p_status,
        updated_at    = pg_catalog.now()
    WHERE id = v_uid;

    RETURN p_status;
END;
$$;

REVOKE ALL ON FUNCTION public.set_driver_availability(public.driver_status)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_driver_availability(public.driver_status)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.get_registered_drivers()
RETURNS TABLE (
    id            uuid,
    name          text,
    avatar_url    text,
    driver_status public.driver_status
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT
        p.id,
        p.name,
        p.avatar_url,
        p.driver_status
    FROM public.profiles p
    WHERE p.role = 'driver'
      AND p.is_active IS TRUE
      AND EXISTS (
          SELECT 1
          FROM public.profiles caller
          WHERE caller.id = auth.uid()
            AND caller.is_active IS TRUE
            AND caller.role IN ('client', 'store', 'driver')
      )
    ORDER BY p.name ASC;
$$;

REVOKE ALL ON FUNCTION public.get_registered_drivers()
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_registered_drivers()
    TO authenticated;

-- ============================================================================
-- 3. PROTECCIÓN DE CAMPOS INMUTABLES, TRANSICIONES Y LIBERACIÓN DE REPARTIDOR
-- ============================================================================

CREATE OR REPLACE FUNCTION public.guard_delivery_request_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid         uuid := auth.uid();
    v_role        public.user_role;
    v_active      boolean;
    v_rpc_context text := COALESCE(
        pg_catalog.current_setting('app.delivery_rpc_context', true),
        ''
    );
    v_valid_step  boolean;
BEGIN
    -- Campos estructuralmente inmutables tras el INSERT (incluso para RPCs).
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.order_id IS DISTINCT FROM OLD.order_id
       OR NEW.customer_id IS DISTINCT FROM OLD.customer_id
       OR NEW.store_id IS DISTINCT FROM OLD.store_id
       OR NEW.origin_address IS DISTINCT FROM OLD.origin_address
       OR NEW.destination_address IS DISTINCT FROM OLD.destination_address
       OR NEW.distance_km IS DISTINCT FROM OLD.distance_km
       OR NEW.reference_fare IS DISTINCT FROM OLD.reference_fare
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'immutable_field: No se pueden modificar los campos estructurales de delivery_requests'
            USING ERRCODE = '42501';
    END IF;

    -- Ninguna ruta (ni siquiera RPC) puede alterar un estado terminal.
    IF OLD.status IN ('delivered', 'cancelled') THEN
        RAISE EXCEPTION 'invalid_transition: La entrega ya está en estado terminal %', OLD.status
            USING ERRCODE = 'P0021';
    END IF;

    -- Rutas autorizadas por RPC: validan estrictamente su propia mutación.
    IF v_rpc_context = 'update_offer' THEN
        IF OLD.status <> 'pending_offer'
           OR NEW.status IS DISTINCT FROM OLD.status
           OR NEW.assigned_driver_id IS DISTINCT FROM OLD.assigned_driver_id
           OR NEW.agreed_fare_cents IS DISTINCT FROM OLD.agreed_fare_cents THEN
            RAISE EXCEPTION 'invalid_transition: Contexto update_offer solo permite actualizar initial_customer_offer en pending_offer'
                USING ERRCODE = 'P0021';
        END IF;
        NEW.updated_at := pg_catalog.now();
        RETURN NEW;
    END IF;

    IF v_rpc_context = 'accept' THEN
        IF OLD.status <> 'pending_offer'
           OR OLD.assigned_driver_id IS NOT NULL
           OR NEW.status <> 'driver_assigned'
           OR NEW.assigned_driver_id IS NULL
           OR NEW.agreed_fare_cents IS NULL
           OR NEW.agreed_fare_cents <= 0
           OR NEW.initial_customer_offer IS DISTINCT FROM OLD.initial_customer_offer THEN
            RAISE EXCEPTION 'invalid_transition: Contexto accept inválido para la solicitud'
                USING ERRCODE = 'P0021';
        END IF;
        NEW.updated_at := pg_catalog.now();
        RETURN NEW;
    END IF;

    IF v_rpc_context = 'cancel' THEN
        IF OLD.status NOT IN ('pending_offer', 'driver_assigned')
           OR NEW.status <> 'cancelled'
           OR NEW.assigned_driver_id IS DISTINCT FROM OLD.assigned_driver_id
           OR NEW.agreed_fare_cents IS DISTINCT FROM OLD.agreed_fare_cents
           OR NEW.initial_customer_offer IS DISTINCT FROM OLD.initial_customer_offer THEN
            RAISE EXCEPTION 'invalid_transition: Contexto cancel inválido para la solicitud'
                USING ERRCODE = 'P0021';
        END IF;
        NEW.updated_at := pg_catalog.now();
        RETURN NEW;
    END IF;

    -- Actualización directa (vía RLS del repartidor asignado):
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.role, p.is_active
    INTO v_role, v_active
    FROM public.profiles p
    WHERE p.id = v_uid;

    IF NOT FOUND OR v_active IS DISTINCT FROM true OR v_role <> 'driver' THEN
        RAISE EXCEPTION 'unauthorized: Cuenta de repartidor inactiva o no autorizada'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.assigned_driver_id IS DISTINCT FROM OLD.assigned_driver_id
       OR NEW.agreed_fare_cents IS DISTINCT FROM OLD.agreed_fare_cents
       OR NEW.initial_customer_offer IS DISTINCT FROM OLD.initial_customer_offer THEN
        RAISE EXCEPTION 'unauthorized: Solo el backend puede modificar asignación, tarifa o propuesta inicial'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.assigned_driver_id IS DISTINCT FROM v_uid THEN
        RAISE EXCEPTION 'unauthorized: Solo el repartidor asignado puede avanzar esta entrega'
            USING ERRCODE = '42501';
    END IF;

    v_valid_step :=
        (OLD.status = 'driver_assigned'  AND NEW.status = 'arrived_at_store')
        OR (OLD.status = 'arrived_at_store' AND NEW.status = 'picked_up')
        OR (OLD.status = 'picked_up'        AND NEW.status = 'on_the_way')
        OR (OLD.status = 'on_the_way'       AND NEW.status = 'delivered');

    IF NOT v_valid_step THEN
        RAISE EXCEPTION 'invalid_transition: Transición de entrega no permitida (% -> %)', OLD.status, NEW.status
            USING ERRCODE = 'P0021';
    END IF;

    NEW.updated_at := pg_catalog.now();
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.guard_delivery_request_update()
    FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_delivery_requests_guard_update ON public.delivery_requests;
CREATE TRIGGER trg_delivery_requests_guard_update
    BEFORE UPDATE ON public.delivery_requests
    FOR EACH ROW
    EXECUTE FUNCTION public.guard_delivery_request_update();

CREATE OR REPLACE FUNCTION public.release_driver_on_delivery_finish()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_has_other_job boolean;
BEGIN
    IF OLD.status IS DISTINCT FROM NEW.status
       AND NEW.status IN ('delivered', 'cancelled')
       AND NEW.assigned_driver_id IS NOT NULL THEN

        PERFORM 1
        FROM public.profiles p
        WHERE p.id = NEW.assigned_driver_id
        FOR UPDATE;

        SELECT EXISTS (
            SELECT 1
            FROM public.delivery_requests dr
            WHERE dr.assigned_driver_id = NEW.assigned_driver_id
              AND dr.id <> NEW.id
              AND dr.status NOT IN ('delivered', 'cancelled')
        ) INTO v_has_other_job;

        IF NOT v_has_other_job THEN
            UPDATE public.profiles
            SET driver_status = 'available',
                updated_at    = pg_catalog.now()
            WHERE id = NEW.assigned_driver_id
              AND driver_status = 'busy';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.release_driver_on_delivery_finish()
    FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_delivery_requests_release_driver ON public.delivery_requests;
CREATE TRIGGER trg_delivery_requests_release_driver
    AFTER UPDATE OF status ON public.delivery_requests
    FOR EACH ROW
    EXECUTE FUNCTION public.release_driver_on_delivery_finish();

-- ============================================================================
-- 4. OFERTA INICIAL DEL CLIENTE EN delivery_requests
-- ============================================================================

ALTER TABLE public.delivery_requests
    ADD COLUMN IF NOT EXISTS initial_customer_offer numeric(10, 2);

ALTER TABLE public.delivery_requests
    DROP CONSTRAINT IF EXISTS chk_delivery_requests_initial_customer_offer;

ALTER TABLE public.delivery_requests
    ADD CONSTRAINT chk_delivery_requests_initial_customer_offer
    CHECK (initial_customer_offer IS NULL OR initial_customer_offer > 0);

DROP FUNCTION IF EXISTS public.update_customer_offer(uuid, numeric);

CREATE OR REPLACE FUNCTION public.update_customer_offer(
    p_delivery_request_id uuid,
    p_new_offer           numeric(10, 2)
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid    uuid := auth.uid();
    v_active boolean;
    v_req    public.delivery_requests;
    v_order  public.orders;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    IF p_new_offer IS NULL
       OR p_new_offer <= 0
       OR p_new_offer > 200
       OR p_new_offer <> pg_catalog.round(p_new_offer, 2) THEN
        RAISE EXCEPTION 'invalid_offer: La propuesta debe estar entre 0.01 y 200.00 con máximo 2 decimales'
            USING ERRCODE = '22023';
    END IF;

    SELECT p.is_active
    INTO v_active
    FROM public.profiles p
    WHERE p.id = v_uid;

    IF NOT FOUND OR v_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente'
            USING ERRCODE = '42501';
    END IF;

    -- Orden canónico de bloqueos: delivery_requests -> orders.
    SELECT * INTO v_req
    FROM public.delivery_requests
    WHERE id = p_delivery_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'request_not_found: La solicitud no existe'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_req.customer_id <> v_uid THEN
        RAISE EXCEPTION 'unauthorized: Solo el cliente puede actualizar su oferta'
            USING ERRCODE = '42501';
    END IF;

    IF v_req.status <> 'pending_offer' THEN
        RAISE EXCEPTION 'invalid_request_status: No se puede actualizar la oferta en estado %', v_req.status
            USING ERRCODE = 'P0021';
    END IF;

    SELECT * INTO v_order
    FROM public.orders
    WHERE id = v_req.order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido asociado no existe'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_order.customer_id <> v_req.customer_id
       OR v_order.store_id <> v_req.store_id
       OR v_order.delivery_method <> 'external_delivery' THEN
        RAISE EXCEPTION 'integrity_error: La solicitud no corresponde a un pedido externo válido'
            USING ERRCODE = 'P0024';
    END IF;

    IF v_order.status <> 'looking_for_driver' THEN
        RAISE EXCEPTION 'invalid_order_status: El pedido está en estado % y no admite cambios de oferta', v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', 'update_offer', true);

    UPDATE public.delivery_requests
    SET initial_customer_offer = p_new_offer,
        updated_at             = pg_catalog.now()
    WHERE id = p_delivery_request_id;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', '', true);

    RETURN (
        SELECT pg_catalog.row_to_json(dr)
        FROM public.delivery_requests dr
        WHERE dr.id = p_delivery_request_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.update_customer_offer(uuid, numeric)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_customer_offer(uuid, numeric)
    TO authenticated;

-- ============================================================================
-- 5. EXPIRACIÓN PERSISTENTE, RECHAZO Y ACEPTACIÓN ATÓMICA DE OFERTAS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.expire_overdue_delivery_offers(
    p_delivery_request_id uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid     uuid := auth.uid();
    v_active  boolean;
    v_updated integer;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.is_active
    INTO v_active
    FROM public.profiles p
    WHERE p.id = v_uid;

    IF NOT FOUND OR v_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente'
            USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.delivery_requests dr
    JOIN public.stores s
        ON s.id = dr.store_id
    WHERE (p_delivery_request_id IS NULL OR dr.id = p_delivery_request_id)
      AND (
          dr.customer_id = v_uid
          OR s.owner_id = v_uid
          OR EXISTS (
              SELECT 1
              FROM public.delivery_offers o2
              WHERE o2.delivery_request_id = dr.id
                AND o2.driver_id = v_uid
                AND o2.status = 'pending'
          )
      )
    ORDER BY dr.id
    FOR UPDATE OF dr;

    UPDATE public.delivery_offers o
    SET status       = 'expired',
        responded_at = pg_catalog.now()
    FROM public.delivery_requests dr
    JOIN public.stores s
        ON s.id = dr.store_id
    WHERE o.delivery_request_id = dr.id
      AND (p_delivery_request_id IS NULL OR o.delivery_request_id = p_delivery_request_id)
      AND o.status = 'pending'
      AND o.expires_at IS NOT NULL
      AND o.expires_at <= pg_catalog.now()
      AND (
          dr.customer_id = v_uid
          OR s.owner_id = v_uid
          OR o.driver_id = v_uid
      );

    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_overdue_delivery_offers(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_overdue_delivery_offers(uuid)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.reject_delivery_offer(
    p_offer_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid        uuid := auth.uid();
    v_active     boolean;
    v_request_id uuid;
    v_req        public.delivery_requests;
    v_order      public.orders;
    v_offer      public.delivery_offers;
    v_owner_id   uuid;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.is_active
    INTO v_active
    FROM public.profiles p
    WHERE p.id = v_uid;

    IF NOT FOUND OR v_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente'
            USING ERRCODE = '42501';
    END IF;

    -- Orden canónico: delivery_requests -> orders -> delivery_offers.
    SELECT o.delivery_request_id
    INTO v_request_id
    FROM public.delivery_offers o
    WHERE o.id = p_offer_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'offer_not_found: La oferta no existe'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_req
    FROM public.delivery_requests
    WHERE id = v_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'request_not_found: La solicitud no existe'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT s.owner_id INTO v_owner_id
    FROM public.stores s
    WHERE s.id = v_req.store_id;

    IF v_uid <> v_req.customer_id AND v_uid <> v_owner_id THEN
        RAISE EXCEPTION 'unauthorized: Solo el cliente o comercio pueden rechazar ofertas'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
    FROM public.orders
    WHERE id = v_req.order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido asociado no existe'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_order.customer_id <> v_req.customer_id
       OR v_order.store_id <> v_req.store_id
       OR v_order.delivery_method <> 'external_delivery' THEN
        RAISE EXCEPTION 'integrity_error: La solicitud no corresponde a un pedido externo válido'
            USING ERRCODE = 'P0024';
    END IF;

    IF v_req.status <> 'pending_offer' OR v_req.assigned_driver_id IS NOT NULL THEN
        RAISE EXCEPTION 'invalid_request_status: La solicitud está en estado % y no admite rechazo de ofertas', v_req.status
            USING ERRCODE = 'P0021';
    END IF;

    IF v_order.status <> 'looking_for_driver' THEN
        RAISE EXCEPTION 'invalid_order_status: El pedido está en estado % y no admite negociación', v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    SELECT * INTO v_offer
    FROM public.delivery_offers
    WHERE id = p_offer_id
    FOR UPDATE;

    IF v_offer.status <> 'pending' THEN
        RAISE EXCEPTION 'offer_not_pending: La oferta ya tiene estado %', v_offer.status
            USING ERRCODE = 'P0021';
    END IF;

    IF v_offer.expires_at IS NOT NULL
       AND v_offer.expires_at <= pg_catalog.now() THEN
        RAISE EXCEPTION 'offer_expired: La oferta ha expirado'
            USING ERRCODE = 'P0021';
    END IF;

    UPDATE public.delivery_offers
    SET status       = 'rejected',
        responded_at = pg_catalog.now()
    WHERE id = p_offer_id;

    UPDATE public.delivery_offers
    SET status       = 'expired',
        responded_at = pg_catalog.now()
    WHERE delivery_request_id = v_req.id
      AND id <> p_offer_id
      AND status = 'pending'
      AND expires_at IS NOT NULL
      AND expires_at <= pg_catalog.now();

    RETURN (
        SELECT pg_catalog.row_to_json(o)
        FROM public.delivery_offers o
        WHERE o.id = p_offer_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.reject_delivery_offer(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_delivery_offer(uuid)
    TO authenticated;

CREATE OR REPLACE FUNCTION public.accept_delivery_offer(
    p_offer_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller         uuid := auth.uid();
    v_caller_active  boolean;
    v_request_id     uuid;
    v_request        public.delivery_requests;
    v_order          public.orders;
    v_offer          public.delivery_offers;
    v_driver         public.profiles;
    v_store_owner_id uuid;
    v_driver_busy    boolean;
BEGIN
    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para aceptar una oferta.'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.is_active
    INTO v_caller_active
    FROM public.profiles p
    WHERE p.id = v_caller;

    IF NOT FOUND OR v_caller_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente.'
            USING ERRCODE = '42501';
    END IF;

    -- Orden canónico de bloqueos:
    -- 1. delivery_requests -> 2. orders -> 3. delivery_offers -> 4. profiles.
    SELECT o.delivery_request_id
    INTO v_request_id
    FROM public.delivery_offers o
    WHERE o.id = p_offer_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'offer_not_found: La oferta % no existe.', p_offer_id
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_request
    FROM public.delivery_requests
    WHERE id = v_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'request_not_found: La solicitud no existe.'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT s.owner_id INTO v_store_owner_id
    FROM public.stores s
    WHERE s.id = v_request.store_id;

    IF v_caller <> v_request.customer_id AND v_caller <> v_store_owner_id THEN
        RAISE EXCEPTION 'unauthorized: El usuario autenticado no está autorizado para aceptar esta oferta.'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
    FROM public.orders
    WHERE id = v_request.order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido asociado no existe.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_order.customer_id <> v_request.customer_id
       OR v_order.store_id <> v_request.store_id
       OR v_order.delivery_method <> 'external_delivery' THEN
        RAISE EXCEPTION 'integrity_error: La solicitud no corresponde a un pedido externo válido.'
            USING ERRCODE = 'P0024';
    END IF;

    IF v_request.assigned_driver_id IS NOT NULL THEN
        RAISE EXCEPTION 'already_assigned: La solicitud ya tiene un repartidor asignado.'
            USING ERRCODE = 'P0021';
    END IF;

    IF v_request.status <> 'pending_offer' THEN
        RAISE EXCEPTION 'invalid_request_status: La solicitud está en estado % y no puede asignarse.', v_request.status
            USING ERRCODE = 'P0021';
    END IF;

    IF v_order.status <> 'looking_for_driver' THEN
        RAISE EXCEPTION 'invalid_order_status: El pedido está en estado % y no admite asignación.', v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    SELECT * INTO v_offer
    FROM public.delivery_offers
    WHERE id = p_offer_id
    FOR UPDATE;

    IF v_offer.status <> 'pending' THEN
        RAISE EXCEPTION 'offer_not_pending: La oferta ya tiene estado %.', v_offer.status
            USING ERRCODE = 'P0021';
    END IF;

    IF v_offer.expires_at IS NOT NULL
       AND v_offer.expires_at <= pg_catalog.now() THEN
        RAISE EXCEPTION 'offer_expired: La oferta ha expirado.'
            USING ERRCODE = 'P0021';
    END IF;

    -- Exclusivamente repartidores activos con driver_status = 'available'.
    SELECT * INTO v_driver
    FROM public.profiles
    WHERE id = v_offer.driver_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_driver.role <> 'driver'
       OR v_driver.is_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'driver_unavailable: El repartidor no existe, está inactivo o no tiene rol driver.'
            USING ERRCODE = '42501';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.delivery_requests dr
        WHERE dr.assigned_driver_id = v_offer.driver_id
          AND dr.id <> v_request.id
          AND dr.status NOT IN ('delivered', 'cancelled')
    ) INTO v_driver_busy;

    IF v_driver.driver_status <> 'available' OR v_driver_busy THEN
        RAISE EXCEPTION 'driver_unavailable: El repartidor no está disponible (estado: %).', v_driver.driver_status
            USING ERRCODE = 'P0025';
    END IF;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', 'accept', true);

    UPDATE public.delivery_requests
    SET assigned_driver_id = v_offer.driver_id,
        agreed_fare_cents  = v_offer.offered_fare_cents,
        status             = 'driver_assigned',
        updated_at         = pg_catalog.now()
    WHERE id = v_request.id;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', '', true);

    UPDATE public.delivery_offers
    SET status       = 'accepted',
        responded_at = pg_catalog.now()
    WHERE id = p_offer_id;

    UPDATE public.delivery_offers
    SET status       = 'expired',
        responded_at = pg_catalog.now()
    WHERE delivery_request_id = v_request.id
      AND id <> p_offer_id
      AND status = 'pending'
      AND expires_at IS NOT NULL
      AND expires_at <= pg_catalog.now();

    UPDATE public.delivery_offers
    SET status       = 'discarded',
        responded_at = pg_catalog.now()
    WHERE delivery_request_id = v_request.id
      AND id <> p_offer_id
      AND status = 'pending';

    UPDATE public.orders
    SET status     = 'driver_assigned',
        updated_at = pg_catalog.now()
    WHERE id = v_request.order_id;

    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (v_request.order_id, 'driver_assigned', pg_catalog.now());

    UPDATE public.profiles
    SET driver_status = 'busy',
        updated_at    = pg_catalog.now()
    WHERE id = v_offer.driver_id;

    RETURN (
        SELECT pg_catalog.row_to_json(dr)
        FROM public.delivery_requests dr
        WHERE dr.id = v_request.id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.accept_delivery_offer(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_delivery_offer(uuid)
    TO authenticated;

-- ============================================================================
-- 6. CANCELACIÓN AUTORIZADA Y MATRIZ COMPLETA EN update_order_status
-- ============================================================================

CREATE OR REPLACE FUNCTION public.cancel_delivery_request(
    p_delivery_request_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_uid      uuid := auth.uid();
    v_active   boolean;
    v_req      public.delivery_requests;
    v_order    public.orders;
    v_owner_id uuid;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Autenticación requerida'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.is_active
    INTO v_active
    FROM public.profiles p
    WHERE p.id = v_uid;

    IF NOT FOUND OR v_active IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unauthorized: Cuenta inactiva o inexistente'
            USING ERRCODE = '42501';
    END IF;

    -- Orden canónico: delivery_requests -> orders -> delivery_offers -> profiles.
    SELECT * INTO v_req
    FROM public.delivery_requests
    WHERE id = p_delivery_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'request_not_found: La solicitud no existe'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT s.owner_id INTO v_owner_id
    FROM public.stores s
    WHERE s.id = v_req.store_id;

    IF v_uid <> v_req.customer_id AND v_uid <> v_owner_id THEN
        RAISE EXCEPTION 'unauthorized: Solo el cliente o comercio pueden cancelar la solicitud'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
    FROM public.orders
    WHERE id = v_req.order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido asociado no existe'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_order.customer_id <> v_req.customer_id
       OR v_order.store_id <> v_req.store_id
       OR v_order.delivery_method <> 'external_delivery' THEN
        RAISE EXCEPTION 'integrity_error: La solicitud no corresponde a un pedido externo válido'
            USING ERRCODE = 'P0024';
    END IF;

    -- Validar correspondencia exacta entre estado de solicitud y pedido antes de mutar.
    IF NOT (
        (v_req.status = 'pending_offer' AND v_order.status = 'looking_for_driver')
        OR (v_req.status = 'driver_assigned' AND v_order.status = 'driver_assigned')
    ) THEN
        RAISE EXCEPTION 'state_mismatch: No se puede cancelar por estado incompatible (solicitud: %, pedido: %)',
            v_req.status, v_order.status
            USING ERRCODE = 'P0021';
    END IF;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', 'cancel', true);

    UPDATE public.delivery_requests
    SET status     = 'cancelled',
        updated_at = pg_catalog.now()
    WHERE id = p_delivery_request_id;

    PERFORM pg_catalog.set_config('app.delivery_rpc_context', '', true);

    UPDATE public.delivery_offers
    SET status       = 'expired',
        responded_at = pg_catalog.now()
    WHERE delivery_request_id = p_delivery_request_id
      AND status = 'pending'
      AND expires_at IS NOT NULL
      AND expires_at <= pg_catalog.now();

    UPDATE public.delivery_offers
    SET status       = 'discarded',
        responded_at = pg_catalog.now()
    WHERE delivery_request_id = p_delivery_request_id
      AND status = 'pending';

    UPDATE public.orders
    SET status     = 'cancelled',
        updated_at = pg_catalog.now()
    WHERE id = v_order.id;

    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (v_order.id, 'cancelled', pg_catalog.now());

    RETURN (
        SELECT pg_catalog.row_to_json(dr)
        FROM public.delivery_requests dr
        WHERE dr.id = p_delivery_request_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_delivery_request(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_delivery_request(uuid)
    TO authenticated;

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

    -- En cancelación, respetar orden canónico: delivery_requests -> orders.
    IF p_status = 'cancelled' THEN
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

-- ============================================================================
-- 7. REALTIME PARA delivery_requests Y delivery_offers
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
              AND tablename = 'delivery_requests'
        ) THEN
            ALTER PUBLICATION supabase_realtime
                ADD TABLE public.delivery_requests;
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = 'delivery_offers'
        ) THEN
            ALTER PUBLICATION supabase_realtime
                ADD TABLE public.delivery_offers;
        END IF;
    END IF;
END;
$$;

COMMIT;

-- ============================================================================
-- 8. VERIFICACIONES ESTRUCTURALES Y PRUEBAS FUNCIONALES (SOLO STAGING)
-- ============================================================================
-- A. Verificación estructural:
-- 1) Columnas: profiles.driver_status y delivery_requests.initial_customer_offer
-- SELECT table_name, column_name, data_type, is_nullable, column_default
-- FROM information_schema.columns
-- WHERE table_schema = 'public'
--   AND ((table_name = 'profiles' AND column_name = 'driver_status')
--     OR (table_name = 'delivery_requests' AND column_name = 'initial_customer_offer'));
--
-- 2) Índices únicos parciales:
-- SELECT tablename, indexname, indexdef
-- FROM pg_indexes
-- WHERE schemaname = 'public'
--   AND indexname IN (
--     'idx_delivery_offers_one_pending_per_driver_request',
--     'idx_one_active_delivery_per_order'
--   )
-- ORDER BY tablename, indexname;
--
-- 3) Ausencia del constraint global antiguo:
-- SELECT conname
-- FROM pg_constraint
-- WHERE conrelid = 'public.delivery_offers'::regclass
--   AND conname = 'one_pending_offer_per_driver_per_request'; -- Esperado: 0 filas
--
-- 4) Triggers en delivery_requests:
-- SELECT tgname, tgenabled
-- FROM pg_trigger
-- WHERE tgrelid = 'public.delivery_requests'::regclass
--   AND NOT tgisinternal
-- ORDER BY tgname;
--
-- 5) SECURITY DEFINER, search_path = '' y firmas exactas:
-- SELECT p.proname, p.prosecdef, p.proconfig,
--        pg_catalog.pg_get_function_identity_arguments(p.oid) AS args
-- FROM pg_proc p
-- JOIN pg_namespace n ON n.oid = p.pronamespace
-- WHERE n.nspname = 'public'
--   AND p.proname IN (
--     'set_driver_availability',
--     'get_registered_drivers',
--     'guard_delivery_request_update',
--     'release_driver_on_delivery_finish',
--     'update_customer_offer',
--     'expire_overdue_delivery_offers',
--     'reject_delivery_offer',
--     'accept_delivery_offer',
--     'cancel_delivery_request',
--     'update_order_status'
--   )
-- ORDER BY p.proname;
--
-- 6) Permisos EXECUTE (nunca anon/PUBLIC; triggers también revocados de authenticated):
-- SELECT routine_name, grantee, privilege_type
-- FROM information_schema.routine_privileges
-- WHERE routine_schema = 'public'
--   AND routine_name IN (
--     'set_driver_availability',
--     'get_registered_drivers',
--     'guard_delivery_request_update',
--     'release_driver_on_delivery_finish',
--     'update_customer_offer',
--     'expire_overdue_delivery_offers',
--     'reject_delivery_offer',
--     'accept_delivery_offer',
--     'cancel_delivery_request',
--     'update_order_status'
--   )
-- ORDER BY routine_name, grantee;
--
-- 7) Publicación Realtime (1 fila por tabla):
-- SELECT pubname, schemaname, tablename
-- FROM pg_catalog.pg_publication_tables
-- WHERE pubname = 'supabase_realtime'
--   AND schemaname = 'public'
--   AND tablename IN ('delivery_requests', 'delivery_offers');
