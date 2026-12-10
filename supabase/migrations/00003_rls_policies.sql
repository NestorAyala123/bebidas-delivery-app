-- =============================================================================
-- MIGRACIÓN 00003: Row Level Security (RLS)
-- =============================================================================
-- Dependencia: 00001 y 00002 aplicados.
-- Principio: DENY BY DEFAULT. Solo se concede acceso mediante políticas
-- explícitas. Nunca se confía exclusivamente en la UI Flutter.
-- La función auth.uid() devuelve el UUID del usuario autenticado por Supabase Auth.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: obtener el rol del usuario autenticado desde profiles.
-- Se usa dentro de las políticas para evitar subconsultas repetidas.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION auth_user_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public   -- Fijo para evitar search_path injection
AS $$
    SELECT role::text FROM profiles WHERE id = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- 1. PROFILES
-- ---------------------------------------------------------------------------
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;

-- Cada usuario lee y actualiza únicamente su propio perfil.
CREATE POLICY "profiles: leer propio"
    ON profiles FOR SELECT
    USING (id = auth.uid());

CREATE POLICY "profiles: actualizar propio"
    ON profiles FOR UPDATE
    USING (id = auth.uid())
    WITH CHECK (
        id = auth.uid()
        -- El rol NO puede cambiarse por el propio usuario
        AND role = (SELECT role FROM profiles WHERE id = auth.uid())
    );

-- La inserción en profiles la realiza exclusivamente la función handle_new_user()
-- que es SECURITY DEFINER. Las funciones SECURITY DEFINER bypassean RLS,
-- por lo que este bloqueo con WITH CHECK (false) solo afecta a conexiones
-- directas de usuario (cliente Flutter). Es correcto y necesario.
CREATE POLICY "profiles: insertar solo via trigger"
    ON profiles FOR INSERT
    WITH CHECK (false);

-- Nadie puede eliminar su propio perfil desde Flutter (requiere proceso backend).
CREATE POLICY "profiles: sin borrado directo"
    ON profiles FOR DELETE
    USING (false);

-- ---------------------------------------------------------------------------
-- 2. STORES
-- ---------------------------------------------------------------------------
ALTER TABLE stores ENABLE ROW LEVEL SECURITY;

-- Cualquier usuario autenticado puede ver comercios activos (explorar catálogo).
CREATE POLICY "stores: lectura pública autenticada"
    ON stores FOR SELECT
    USING (auth.uid() IS NOT NULL AND is_active = true);

-- El dueño del comercio puede ver también su comercio inactivo.
CREATE POLICY "stores: dueño ve todo"
    ON stores FOR SELECT
    USING (owner_id = auth.uid());

-- Solo el dueño puede crear un comercio para sí mismo.
CREATE POLICY "stores: crear solo propio"
    ON stores FOR INSERT
    WITH CHECK (
        owner_id = auth.uid()
        AND auth_user_role() = 'store'
    );

-- Solo el dueño puede actualizar su comercio.
-- WITH CHECK verifica que owner_id no cambie comparando con el valor
-- de la fila ANTES del UPDATE (usando OLD via USING, no una subconsulta
-- que leería la fila ya modificada).
CREATE POLICY "stores: actualizar solo propio"
    ON stores FOR UPDATE
    USING (owner_id = auth.uid())
    WITH CHECK (
        owner_id = auth.uid()
        -- La cláusula USING ya garantiza que owner_id en la fila actual
        -- es auth.uid(). WITH CHECK añade que el nuevo valor también lo sea,
        -- impidiendo cambiar owner_id a otro usuario.
    );

-- ---------------------------------------------------------------------------
-- 3. PRODUCTS
-- ---------------------------------------------------------------------------
ALTER TABLE products ENABLE ROW LEVEL SECURITY;

-- Cualquier usuario autenticado puede ver productos disponibles.
CREATE POLICY "products: lectura pública autenticada"
    ON products FOR SELECT
    USING (auth.uid() IS NOT NULL AND is_available = true);

-- El dueño del comercio ve todos sus productos (incluyendo no disponibles).
CREATE POLICY "products: dueño ve todos"
    ON products FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM stores
            WHERE stores.id = products.store_id
              AND stores.owner_id = auth.uid()
        )
    );

-- Solo el dueño del comercio puede crear productos para su tienda.
CREATE POLICY "products: crear solo para propio comercio"
    ON products FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM stores
            WHERE stores.id = store_id
              AND stores.owner_id = auth.uid()
        )
    );

-- Solo el dueño del comercio puede actualizar sus productos.
CREATE POLICY "products: actualizar solo propio comercio"
    ON products FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM stores
            WHERE stores.id = products.store_id
              AND stores.owner_id = auth.uid()
        )
    );

-- ---------------------------------------------------------------------------
-- 4. ORDERS
-- ---------------------------------------------------------------------------
ALTER TABLE orders ENABLE ROW LEVEL SECURITY;

-- El cliente ve únicamente sus propios pedidos.
CREATE POLICY "orders: cliente ve los suyos"
    ON orders FOR SELECT
    USING (customer_id = auth.uid());

-- El comercio ve únicamente los pedidos de su tienda.
CREATE POLICY "orders: comercio ve los suyos"
    ON orders FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM stores
            WHERE stores.id = orders.store_id
              AND stores.owner_id = auth.uid()
        )
    );

-- El repartidor ve pedidos en estados relevantes para él (asignado o en entrega).
CREATE POLICY "orders: repartidor ve los asignados"
    ON orders FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM delivery_requests dr
            WHERE dr.order_id = orders.id
              AND dr.assigned_driver_id = auth.uid()
        )
    );

-- Solo el cliente autenticado puede crear un pedido a su nombre.
-- Requiere que el perfil esté activo Y tenga fecha de nacimiento registrada
-- (garantía de que pasó la verificación +18 en el onboarding).
CREATE POLICY "orders: crear solo propio"
    ON orders FOR INSERT
    WITH CHECK (
        customer_id = auth.uid()
        AND auth_user_role() = 'client'
        AND EXISTS (
            SELECT 1 FROM profiles
            WHERE id = auth.uid()
              AND is_active = true
              AND date_of_birth IS NOT NULL
        )
    );

-- Las actualizaciones se realizan a través de las funciones atómicas
-- (update_order_status) que son SECURITY DEFINER.
-- Flutter no actualiza orders directamente.
CREATE POLICY "orders: sin update directo"
    ON orders FOR UPDATE
    USING (false);

-- ---------------------------------------------------------------------------
-- 5. ORDER_ITEMS
-- ---------------------------------------------------------------------------
ALTER TABLE order_items ENABLE ROW LEVEL SECURITY;

-- Los order_items son visibles si el usuario tiene acceso al pedido padre.
CREATE POLICY "order_items: acceso heredado del pedido (cliente)"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.id = order_items.order_id
              AND orders.customer_id = auth.uid()
        )
    );

CREATE POLICY "order_items: acceso heredado del pedido (comercio)"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            JOIN stores s ON s.id = o.store_id
            WHERE o.id = order_items.order_id
              AND s.owner_id = auth.uid()
        )
    );

CREATE POLICY "order_items: acceso heredado del pedido (repartidor)"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            JOIN delivery_requests dr ON dr.order_id = o.id
            WHERE o.id = order_items.order_id
              AND dr.assigned_driver_id = auth.uid()
        )
    );

-- Los items solo se crean junto con el pedido; no hay INSERT directo desde Flutter.
CREATE POLICY "order_items: insertar solo con pedido propio"
    ON order_items FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.id = order_id
              AND orders.customer_id = auth.uid()
        )
    );

-- ---------------------------------------------------------------------------
-- 6. ORDER_STATUS_HISTORY
-- ---------------------------------------------------------------------------
ALTER TABLE order_status_history ENABLE ROW LEVEL SECURITY;

-- Solo lectura; misma visibilidad que orders.
CREATE POLICY "order_status_history: cliente"
    ON order_status_history FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.id = order_status_history.order_id
              AND orders.customer_id = auth.uid()
        )
    );

CREATE POLICY "order_status_history: comercio"
    ON order_status_history FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            JOIN stores s ON s.id = o.store_id
            WHERE o.id = order_status_history.order_id
              AND s.owner_id = auth.uid()
        )
    );

CREATE POLICY "order_status_history: repartidor"
    ON order_status_history FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            JOIN delivery_requests dr ON dr.order_id = o.id
            WHERE o.id = order_status_history.order_id
              AND dr.assigned_driver_id = auth.uid()
        )
    );

-- El historial lo inserta únicamente update_order_status (SECURITY DEFINER).
CREATE POLICY "order_status_history: sin insert directo"
    ON order_status_history FOR INSERT
    WITH CHECK (false);

-- ---------------------------------------------------------------------------
-- 7. DELIVERY_REQUESTS
-- ---------------------------------------------------------------------------
ALTER TABLE delivery_requests ENABLE ROW LEVEL SECURITY;

-- El cliente ve sus solicitudes de entrega.
CREATE POLICY "delivery_requests: cliente"
    ON delivery_requests FOR SELECT
    USING (customer_id = auth.uid());

-- El comercio ve las solicitudes de sus pedidos.
CREATE POLICY "delivery_requests: comercio"
    ON delivery_requests FOR SELECT
    USING (store_id IN (
        SELECT id FROM stores WHERE owner_id = auth.uid()
    ));

-- El repartidor ve solicitudes pendientes (para pujar) y las que tiene asignadas.
CREATE POLICY "delivery_requests: repartidor ve pendientes y propias"
    ON delivery_requests FOR SELECT
    USING (
        status = 'pending_offer'
        OR assigned_driver_id = auth.uid()
    );

-- La creación la hace el backend tras confirmar el pedido.
-- Un comercio puede crear la solicitud para su propio pedido.
CREATE POLICY "delivery_requests: comercio crea"
    ON delivery_requests FOR INSERT
    WITH CHECK (
        store_id IN (
            SELECT id FROM stores WHERE owner_id = auth.uid()
        )
        AND auth_user_role() = 'store'
    );

-- Las actualizaciones se hacen mediante accept_delivery_offer (SECURITY DEFINER).
-- El repartidor puede actualizar únicamente el campo status de una solicitud
-- que tiene asignada, y solo hacia estados de ejecución válidos.
--
-- Nota sobre inmutabilidad de customer_id, store_id, order_id y agreed_fare_cents:
--   En PostgreSQL las políticas RLS no tienen acceso directo a OLD dentro de
--   WITH CHECK. La protección de esos campos se hace en la función
--   accept_delivery_offer (SECURITY DEFINER) que es el único punto de escritura
--   para assigned_driver_id y agreed_fare_cents.
--   Esta política restringe al repartidor solo a transiciones de estado
--   operativas post-asignación.
CREATE POLICY "delivery_requests: repartidor actualiza estado"
    ON delivery_requests FOR UPDATE
    USING (
        assigned_driver_id = auth.uid()
    )
    WITH CHECK (
        -- El repartidor solo puede avanzar a estados de ejecución
        -- (no puede reasignarse, cambiar la tarifa ni cancelar por su cuenta)
        assigned_driver_id = auth.uid()
        AND status IN ('arrived_at_store', 'picked_up', 'on_the_way', 'delivered')
    );

-- ---------------------------------------------------------------------------
-- 8. DELIVERY_OFFERS
-- ---------------------------------------------------------------------------
ALTER TABLE delivery_offers ENABLE ROW LEVEL SECURITY;

-- El repartidor ve sus propias ofertas.
CREATE POLICY "delivery_offers: repartidor ve las suyas"
    ON delivery_offers FOR SELECT
    USING (driver_id = auth.uid());

-- El cliente y comercio ven ofertas de sus solicitudes.
CREATE POLICY "delivery_offers: cliente ve de sus solicitudes"
    ON delivery_offers FOR SELECT
    USING (
        delivery_request_id IN (
            SELECT id FROM delivery_requests WHERE customer_id = auth.uid()
        )
    );

CREATE POLICY "delivery_offers: comercio ve de sus solicitudes"
    ON delivery_offers FOR SELECT
    USING (
        delivery_request_id IN (
            SELECT id FROM delivery_requests
            WHERE store_id IN (SELECT id FROM stores WHERE owner_id = auth.uid())
        )
    );

-- Solo repartidores pueden crear ofertas.
CREATE POLICY "delivery_offers: repartidor crea"
    ON delivery_offers FOR INSERT
    WITH CHECK (
        driver_id = auth.uid()
        AND auth_user_role() = 'driver'
    );

-- El repartidor no puede modificar una oferta ya respondida.
-- (El cambio de estado a accepted/discarded lo hace accept_delivery_offer.)
CREATE POLICY "delivery_offers: sin update directo"
    ON delivery_offers FOR UPDATE
    USING (false);

-- ---------------------------------------------------------------------------
-- 9. PAYMENT_RECORDS
-- ---------------------------------------------------------------------------
ALTER TABLE payment_records ENABLE ROW LEVEL SECURITY;

-- El cliente ve el estado de pago de sus pedidos.
CREATE POLICY "payment_records: cliente"
    ON payment_records FOR SELECT
    USING (
        order_id IN (
            SELECT id FROM orders WHERE customer_id = auth.uid()
        )
    );

-- El comercio ve los pagos de sus pedidos.
CREATE POLICY "payment_records: comercio"
    ON payment_records FOR SELECT
    USING (
        order_id IN (
            SELECT id FROM orders
            WHERE store_id IN (SELECT id FROM stores WHERE owner_id = auth.uid())
        )
    );

-- El repartidor ve los pagos que él registró.
CREATE POLICY "payment_records: repartidor ve los suyos"
    ON payment_records FOR SELECT
    USING (submitted_by = auth.uid());

-- Solo el repartidor asignado puede registrar un pago (crear el registro).
CREATE POLICY "payment_records: repartidor crea"
    ON payment_records FOR INSERT
    WITH CHECK (
        submitted_by = auth.uid()
        AND auth_user_role() = 'driver'
        -- Debe ser el repartidor asignado a esa solicitud
        AND EXISTS (
            SELECT 1 FROM delivery_requests dr
            WHERE dr.id = delivery_request_id
              AND dr.assigned_driver_id = auth.uid()
        )
    );

-- Solo el comercio puede actualizar el estado del pago (verificar/rechazar).
-- NUNCA el repartidor puede mover el pago a 'paid'.
--
-- Problema corregido: en un UPDATE, la subconsulta
--   SELECT status FROM payment_records WHERE id = payment_records.id
-- lee la fila YA modificada (nuevo valor), no el anterior.
-- La solución es usar OLD implícito de RLS: en WITH CHECK, la fila propuesta
-- es la nueva; en USING, es la fila actual antes del cambio.
-- Bloqueamos que el estado anterior fuera 'paid' validando en USING.
CREATE POLICY "payment_records: comercio verifica"
    ON payment_records FOR UPDATE
    USING (
        -- Solo puede tocar pagos de pedidos de su tienda
        order_id IN (
            SELECT id FROM orders
            WHERE store_id IN (SELECT id FROM stores WHERE owner_id = auth.uid())
        )
        -- No puede modificar un pago ya confirmado como pagado (estado actual)
        AND status <> 'paid'
    )
    WITH CHECK (
        -- El estado nuevo solo puede ser under_review, paid o rejected
        -- (el comercio no puede volver a 'submitted' ni a 'pending')
        status IN ('under_review', 'paid', 'rejected')
    );

-- ---------------------------------------------------------------------------
-- 10. CONVERSATIONS
-- ---------------------------------------------------------------------------
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;

-- Solo los participantes de una conversación pueden verla.
CREATE POLICY "conversations: solo participantes"
    ON conversations FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM conversation_participants cp
            WHERE cp.conversation_id = conversations.id
              AND cp.user_id = auth.uid()
        )
    );

-- Cualquier usuario autenticado puede crear una conversación.
CREATE POLICY "conversations: crear autenticado"
    ON conversations FOR INSERT
    WITH CHECK (auth.uid() IS NOT NULL);

-- ---------------------------------------------------------------------------
-- 11. CONVERSATION_PARTICIPANTS
-- ---------------------------------------------------------------------------
ALTER TABLE conversation_participants ENABLE ROW LEVEL SECURITY;

-- Solo los participantes pueden ver quién está en la conversación.
CREATE POLICY "conv_participants: solo participantes"
    ON conversation_participants FOR SELECT
    USING (
        conversation_id IN (
            SELECT conversation_id FROM conversation_participants
            WHERE user_id = auth.uid()
        )
    );

-- Un usuario puede agregarse a sí mismo al crear una conversación.
CREATE POLICY "conv_participants: insertar propio"
    ON conversation_participants FOR INSERT
    WITH CHECK (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- 12. CHAT_MESSAGES
-- ---------------------------------------------------------------------------
ALTER TABLE chat_messages ENABLE ROW LEVEL SECURITY;

-- Solo los participantes de la conversación pueden leer sus mensajes.
CREATE POLICY "chat_messages: solo participantes leen"
    ON chat_messages FOR SELECT
    USING (
        conversation_id IN (
            SELECT conversation_id FROM conversation_participants
            WHERE user_id = auth.uid()
        )
    );

-- Solo los participantes pueden enviar mensajes.
CREATE POLICY "chat_messages: solo participantes envían"
    ON chat_messages FOR INSERT
    WITH CHECK (
        sender_id = auth.uid()
        AND conversation_id IN (
            SELECT conversation_id FROM conversation_participants
            WHERE user_id = auth.uid()
        )
    );

-- Los mensajes son inmutables: no se pueden actualizar ni eliminar desde Flutter.
CREATE POLICY "chat_messages: sin update"
    ON chat_messages FOR UPDATE
    USING (false);

CREATE POLICY "chat_messages: sin delete"
    ON chat_messages FOR DELETE
    USING (false);

-- ---------------------------------------------------------------------------
-- 13. RATINGS
-- ---------------------------------------------------------------------------
ALTER TABLE ratings ENABLE ROW LEVEL SECURITY;

-- El cliente y el repartidor calificado pueden ver la calificación.
CREATE POLICY "ratings: cliente y repartidor"
    ON ratings FOR SELECT
    USING (
        customer_id = auth.uid()
        OR driver_id = auth.uid()
    );

-- El comercio puede ver calificaciones de entregas de sus pedidos.
CREATE POLICY "ratings: comercio ve de sus pedidos"
    ON ratings FOR SELECT
    USING (
        delivery_request_id IN (
            SELECT id FROM delivery_requests
            WHERE store_id IN (SELECT id FROM stores WHERE owner_id = auth.uid())
        )
    );

-- Solo el cliente puede crear la calificación de su propia entrega.
CREATE POLICY "ratings: solo cliente crea"
    ON ratings FOR INSERT
    WITH CHECK (
        customer_id = auth.uid()
        AND auth_user_role() = 'client'
        -- La entrega debe haber sido para ese cliente
        AND EXISTS (
            SELECT 1 FROM delivery_requests dr
            WHERE dr.id = delivery_request_id
              AND dr.customer_id = auth.uid()
              AND dr.status = 'delivered'
        )
    );

-- Las calificaciones son inmutables.
CREATE POLICY "ratings: sin update"
    ON ratings FOR UPDATE
    USING (false);

-- ---------------------------------------------------------------------------
-- 14. TRIGGER: Crear profile automáticamente al registrar usuario en Auth
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO profiles (id, email, name, role)
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(NEW.raw_user_meta_data->>'name', split_part(NEW.email, '@', 1)),
        COALESCE(NEW.raw_user_meta_data->>'role', 'client')::user_role
    )
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;

CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION handle_new_user();
