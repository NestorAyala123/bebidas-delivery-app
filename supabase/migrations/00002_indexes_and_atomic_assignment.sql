-- =============================================================================
-- MIGRACIÓN 00002: Índices, restricciones adicionales y función atómica
-- =============================================================================
-- Dependencia: 00001_initial_schema.sql aplicado
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. ÍNDICES DE CONSULTA FRECUENTE
-- ---------------------------------------------------------------------------

-- profiles
CREATE INDEX idx_profiles_role      ON profiles(role);
CREATE INDEX idx_profiles_is_active ON profiles(is_active);

-- stores
CREATE INDEX idx_stores_owner_id  ON stores(owner_id);
CREATE INDEX idx_stores_is_open   ON stores(is_open);
CREATE INDEX idx_stores_location  ON stores(latitude, longitude)
    WHERE latitude IS NOT NULL AND longitude IS NOT NULL;

-- products
CREATE INDEX idx_products_store_id    ON products(store_id);
CREATE INDEX idx_products_available   ON products(store_id, is_available);

-- orders
CREATE INDEX idx_orders_customer_id  ON orders(customer_id);
CREATE INDEX idx_orders_store_id     ON orders(store_id);
CREATE INDEX idx_orders_status       ON orders(status);
CREATE INDEX idx_orders_created_at   ON orders(created_at DESC);

-- order_items
CREATE INDEX idx_order_items_order_id   ON order_items(order_id);
CREATE INDEX idx_order_items_product_id ON order_items(product_id);

-- order_status_history
CREATE INDEX idx_order_status_history_order_id  ON order_status_history(order_id);
CREATE INDEX idx_order_status_history_changed_at ON order_status_history(changed_at DESC);

-- delivery_requests
CREATE INDEX idx_delivery_requests_order_id    ON delivery_requests(order_id);
CREATE INDEX idx_delivery_requests_customer_id ON delivery_requests(customer_id);
CREATE INDEX idx_delivery_requests_store_id    ON delivery_requests(store_id);
CREATE INDEX idx_delivery_requests_driver_id   ON delivery_requests(assigned_driver_id);
CREATE INDEX idx_delivery_requests_status      ON delivery_requests(status);

-- RN-NEG-01: solo puede existir una solicitud activa por pedido.
-- Los estados terminales son 'delivered' y 'cancelled'; todos los demás son activos.
-- Un índice UNIQUE parcial sobre los no-terminales garantiza la unicidad en base de datos.
CREATE UNIQUE INDEX idx_one_active_delivery_per_order
    ON delivery_requests(order_id)
    WHERE status NOT IN ('delivered', 'cancelled');

-- delivery_offers
CREATE INDEX idx_delivery_offers_request_id ON delivery_offers(delivery_request_id);
CREATE INDEX idx_delivery_offers_driver_id  ON delivery_offers(driver_id);
CREATE INDEX idx_delivery_offers_status     ON delivery_offers(status);

-- payment_records
CREATE INDEX idx_payment_records_order_id  ON payment_records(order_id);
CREATE INDEX idx_payment_records_driver_id ON payment_records(submitted_by);
CREATE INDEX idx_payment_records_status    ON payment_records(status);

-- conversations
CREATE INDEX idx_conversations_order_id ON conversations(order_id);

-- conversation_participants
CREATE INDEX idx_conv_participants_user_id ON conversation_participants(user_id);

-- chat_messages
CREATE INDEX idx_chat_messages_conversation_id ON chat_messages(conversation_id);
CREATE INDEX idx_chat_messages_sender_id       ON chat_messages(sender_id);
CREATE INDEX idx_chat_messages_created_at      ON chat_messages(conversation_id, created_at ASC);

-- ratings
CREATE INDEX idx_ratings_driver_id ON ratings(driver_id);

-- ---------------------------------------------------------------------------
-- 2. FUNCIÓN ATÓMICA DE ACEPTACIÓN DE OFERTA
--
-- Garantía: ninguna cantidad de llamadas concurrentes puede producir doble
-- asignación. Usa SELECT ... FOR UPDATE para bloquear la fila de la solicitud
-- durante la transacción.
--
-- Mapeada en Flutter a: supabase.rpc('accept_delivery_offer', params: {'p_offer_id': '...'})
--
-- Autorización: derivada de auth.uid() — NO de un parámetro enviado por el cliente.
--   Supabase propaga el JWT del llamante incluso dentro de funciones SECURITY DEFINER
--   a través de auth.uid(). No se acepta un requester_id externo para evitar
--   que un usuario autenticado suplante la identidad de otro.
--
-- Un usuario está autorizado si:
--   - Es el customer_id de la delivery_request (cliente del pedido), O
--   - Es el owner_id de la tienda referenciada por store_id de la delivery_request
--     (propietario del comercio, NO el UUID de la tienda).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION accept_delivery_offer(
    p_offer_id  uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public   -- Evitar search_path injection
AS $$
DECLARE
    v_caller    uuid;
    v_offer     delivery_offers;
    v_request   delivery_requests;
    v_store_owner_id uuid;
BEGIN
    -- 0. Obtener la identidad del llamante desde el JWT (nunca de un parámetro)
    v_caller := auth.uid();

    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para aceptar una oferta.';
    END IF;

    -- 1. Leer y validar la oferta
    SELECT * INTO v_offer
    FROM delivery_offers
    WHERE id = p_offer_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'offer_not_found: La oferta % no existe.', p_offer_id;
    END IF;

    IF v_offer.status <> 'pending' THEN
        RAISE EXCEPTION 'offer_not_pending: La oferta ya tiene estado %.', v_offer.status;
    END IF;

    -- 2. Bloquear la solicitud de forma exclusiva (previene carrera concurrente)
    SELECT * INTO v_request
    FROM delivery_requests
    WHERE id = v_offer.delivery_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'request_not_found: La solicitud no existe.';
    END IF;

    -- 3. Verificar autorización:
    --    El llamante debe ser el customer_id O el owner_id de la tienda.
    --    Se resuelve store_id → stores.owner_id para no confundir UUID de tienda
    --    con UUID de persona.
    SELECT owner_id INTO v_store_owner_id
    FROM stores
    WHERE id = v_request.store_id;

    IF v_caller <> v_request.customer_id AND v_caller <> v_store_owner_id THEN
        RAISE EXCEPTION 'unauthorized: El usuario autenticado no está autorizado para aceptar esta oferta.';
    END IF;

    -- 4. Verificar que la solicitud aún no tiene repartidor (idempotencia ante concurrencia)
    IF v_request.assigned_driver_id IS NOT NULL THEN
        RAISE EXCEPTION 'already_assigned: La solicitud ya tiene un repartidor asignado.';
    END IF;

    -- 5. Verificar que la solicitud está en estado válido para asignación
    IF v_request.status <> 'pending_offer' THEN
        RAISE EXCEPTION 'invalid_request_status: La solicitud está en estado % y no puede asignarse.', v_request.status;
    END IF;

    -- 6. Asignar el repartidor a la solicitud
    UPDATE delivery_requests
    SET
        assigned_driver_id = v_offer.driver_id,
        agreed_fare_cents   = v_offer.offered_fare_cents,
        status              = 'driver_assigned',
        updated_at          = now()
    WHERE id = v_request.id;

    -- 7. Marcar la oferta ganadora como aceptada
    UPDATE delivery_offers
    SET
        status       = 'accepted',
        responded_at = now()
    WHERE id = p_offer_id;

    -- 8. Descartar todas las demás ofertas pendientes de esta solicitud
    UPDATE delivery_offers
    SET
        status       = 'discarded',
        responded_at = now()
    WHERE delivery_request_id = v_request.id
      AND id <> p_offer_id
      AND status = 'pending';

    -- 9. Actualizar el estado del pedido a driver_assigned
    UPDATE orders
    SET
        status     = 'driver_assigned',
        updated_at = now()
    WHERE id = v_request.order_id;

    -- 10. Tocar profiles del repartidor para updated_at
    --     (El estado operativo se infiere de delivery_requests activas; ver README.)
    UPDATE profiles
    SET updated_at = now()
    WHERE id = v_offer.driver_id;

    -- Devolver la solicitud actualizada como JSON
    RETURN (
        SELECT row_to_json(dr)
        FROM delivery_requests dr
        WHERE dr.id = v_request.id
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. FUNCIÓN: Registrar cambio de estado de pedido (con historial)
--
-- Autorización via auth.uid():
--   - 'confirmed' / 'rejected': solo el owner_id de la tienda del pedido.
--   - 'cancelled': solo el customer_id del pedido (antes de que esté en entrega).
--   - Transiciones de preparación/entrega: solo el owner_id de la tienda.
--   - Transiciones del repartidor (arrived_at_store, picked_up, on_the_way,
--     delivered): solo el assigned_driver_id de la delivery_request activa.
--
-- La validación completa de transiciones permitidas se mantiene en el dominio
-- Dart (OrderFlowService). Esta función solo verifica identidad del actor.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION update_order_status(
    p_order_id  uuid,
    p_status    order_status
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_caller         uuid;
    v_order          orders;
    v_store_owner_id uuid;
    v_driver_id      uuid;
BEGIN
    -- 0. Identidad del llamante desde el JWT
    v_caller := auth.uid();

    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para actualizar el estado del pedido.';
    END IF;

    -- 1. Bloquear el pedido
    SELECT * INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'order_not_found: El pedido % no existe.', p_order_id;
    END IF;

    -- 2. Resolver el dueño de la tienda y el repartidor asignado (si existe)
    SELECT owner_id INTO v_store_owner_id
    FROM stores WHERE id = v_order.store_id;

    SELECT assigned_driver_id INTO v_driver_id
    FROM delivery_requests
    WHERE order_id = p_order_id
      AND status NOT IN ('delivered', 'cancelled')
    LIMIT 1;

    -- 3. Validar autorización según el estado de destino
    CASE
        -- El comercio confirma o rechaza
        WHEN p_status IN ('confirmed', 'rejected', 'preparing',
                          'ready_for_pickup', 'ready_for_delivery',
                          'looking_for_driver', 'no_drivers_available') THEN
            IF v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el comercio puede ejecutar la transición a %.', p_status;
            END IF;

        -- El cliente cancela (solo en estados no terminales pre-entrega)
        WHEN p_status = 'cancelled' THEN
            IF v_caller <> v_order.customer_id AND v_caller <> v_store_owner_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el cliente o el comercio pueden cancelar el pedido.';
            END IF;

        -- El repartidor avanza los estados de ejecución de la entrega
        WHEN p_status IN ('driver_assigned', 'in_delivery', 'delivered') THEN
            IF v_driver_id IS NULL OR v_caller <> v_driver_id THEN
                RAISE EXCEPTION 'unauthorized: Solo el repartidor asignado puede ejecutar la transición a %.', p_status;
            END IF;

        ELSE
            RAISE EXCEPTION 'invalid_status: Transición a % no reconocida por update_order_status.', p_status;
    END CASE;

    -- 4. Registrar en historial (inmutable)
    INSERT INTO order_status_history(order_id, status, changed_at)
    VALUES (p_order_id, p_status, now());

    -- 5. Actualizar el pedido
    UPDATE orders
    SET
        status       = p_status,
        confirmed_at = CASE
                           WHEN p_status = 'confirmed' AND confirmed_at IS NULL THEN now()
                           ELSE confirmed_at
                       END,
        updated_at   = now()
    WHERE id = p_order_id;

    RETURN (SELECT row_to_json(o) FROM orders o WHERE o.id = p_order_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. FUNCIÓN: Trigger para propagar updated_at en conversations
--    cuando se inserta un mensaje nuevo.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION update_conversation_on_new_message()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE conversations
    SET updated_at = now()
    WHERE id = NEW.conversation_id;
    RETURN NEW;
END;
$$;

CREATE TRIGGER chat_messages_update_conversation
    AFTER INSERT ON chat_messages
    FOR EACH ROW EXECUTE FUNCTION update_conversation_on_new_message();
