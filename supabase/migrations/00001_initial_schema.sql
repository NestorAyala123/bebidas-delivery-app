-- =============================================================================
-- MIGRACIÓN 00001: Esquema inicial de Bebidas Delivery
-- =============================================================================
-- Aplica con: Supabase Dashboard → SQL Editor, o Supabase CLI
-- Dependencias previas: ninguna (primera migración)
-- Orden: ejecutar completo en una sola transacción
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 0. EXTENSIONES
-- ---------------------------------------------------------------------------
-- pgcrypto: gen_random_uuid() para PKs
-- moddatetime: actualización automática de updated_at
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "moddatetime";

-- ---------------------------------------------------------------------------
-- 1. TIPOS ENUMERADOS
--    Mapeo exacto con los enums Dart del dominio.
-- ---------------------------------------------------------------------------

-- UserRole (app_user.dart / role.dart)
CREATE TYPE user_role AS ENUM (
    'client',
    'store',
    'driver',
    'event_provider'
);

-- OrderStatus (order_status.dart)
CREATE TYPE order_status AS ENUM (
    'created',
    'confirmed',
    'rejected',
    'preparing',
    'ready_for_pickup',
    'picked_up',
    'ready_for_delivery',
    'looking_for_driver',
    'no_drivers_available',
    'driver_assigned',
    'in_delivery',
    'delivered',
    'cancelled'
);

-- DeliveryMode (delivery_mode.dart)
CREATE TYPE delivery_mode AS ENUM (
    'own_delivery',
    'external_driver',
    'pickup_at_store'
);

-- OrderDeliveryMethod (order_delivery_method.dart)
CREATE TYPE order_delivery_method AS ENUM (
    'pickup',
    'store_delivery',
    'external_delivery'
);

-- PaymentMethod (payment_method.dart) — solo efectivo y transferencia v1
CREATE TYPE payment_method AS ENUM (
    'cash',
    'transfer'
);

-- PaymentStatus — modelo explícito descrito en la misión
CREATE TYPE payment_status AS ENUM (
    'pending',
    'submitted',
    'under_review',
    'paid',
    'rejected',
    'refunded'
);

-- DeliveryStatus (delivery_status.dart)
CREATE TYPE delivery_status AS ENUM (
    'pending_offer',
    'driver_assigned',
    'arrived_at_store',
    'picked_up',
    'on_the_way',
    'delivered',
    'cancelled'
);

-- OfferStatus (offer_status.dart)
CREATE TYPE offer_status AS ENUM (
    'pending',
    'accepted',
    'rejected',
    'discarded',
    'expired'
);

-- DriverStatus (driver_status.dart)
CREATE TYPE driver_status AS ENUM (
    'available',
    'busy',
    'offline'
);

-- ConversationType (conversation.dart)
CREATE TYPE conversation_type AS ENUM (
    'direct',
    'order_support',
    'store_inquiry',
    'service_inquiry'
);

-- ---------------------------------------------------------------------------
-- 2. PROFILES
--    Extiende auth.users de Supabase Auth.
--    id == auth.users.id  →  ON DELETE CASCADE.
-- ---------------------------------------------------------------------------
CREATE TABLE profiles (
    id              uuid        PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email           text        NOT NULL,
    name            text        NOT NULL CHECK (length(trim(name)) > 0),
    phone_number    text        CHECK (phone_number ~ '^\+?[0-9]{7,15}$'),
    role            user_role   NOT NULL,
    -- Verificación de mayoría de edad +18 (campo requerido para clientes)
    date_of_birth   date,
    is_active       boolean     NOT NULL DEFAULT true,
    avatar_url      text,
    -- Estado de verificación de correo (Supabase Auth lo gestiona)
    email_verified  boolean     NOT NULL DEFAULT false,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now()
);

-- Trigger updated_at automático
CREATE TRIGGER profiles_updated_at
    BEFORE UPDATE ON profiles
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- TRIGGER: Validación de mayoría de edad +18
--
-- Diseño de dos pasos:
--   PASO 1 — handle_new_user (00003) inserta el profile sin date_of_birth.
--             El perfil nace con is_active = false. El cliente aún no puede
--             realizar pedidos.
--   PASO 2 — Flutter envía date_of_birth en la pantalla de onboarding.
--             El trigger valida la edad y activa el perfil.
--
-- Por qué dos pasos: Supabase Auth crea auth.users antes de que Flutter
-- pueda enviar campos adicionales. El trigger on_auth_user_created se
-- ejecuta inmediatamente y no tiene acceso a date_of_birth en ese momento.
--
-- Reglas aplicadas:
--   - En INSERT: si es cliente Y date_of_birth ya viene en el INSERT
--     (registro manual via service_role o migración), se valida la edad.
--     Si date_of_birth es NULL en un INSERT, se permite (perfil incompleto).
--   - En UPDATE: si el cliente actualiza date_of_birth, se valida.
--   - Una vez registrada, date_of_birth no puede borrarse.
--   - Fecha no puede ser futura ni mayor a 120 años.
--
-- El control de acceso (impedir pedidos sin perfil activo) se implementa
-- en las políticas RLS de orders: el INSERT de un pedido requiere que
-- el profile del cliente tenga is_active = true Y date_of_birth no sea NULL.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION enforce_minimum_age()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    -- Solo aplica a clientes
    IF NEW.role = 'client' THEN

        -- Permitir INSERT sin date_of_birth (perfil incompleto en paso 1)
        -- La validación completa ocurre cuando Flutter envía la fecha (UPDATE)
        IF NEW.date_of_birth IS NULL THEN
            -- En INSERT: perfil incompleto, permitido
            IF TG_OP = 'INSERT' THEN
                RETURN NEW;
            END IF;
            -- En UPDATE: si ya tenía fecha, no puede borrarla
            IF TG_OP = 'UPDATE' AND OLD.date_of_birth IS NOT NULL THEN
                RAISE EXCEPTION 'age_immutable: La fecha de nacimiento no puede eliminarse una vez registrada.';
            END IF;
            -- En UPDATE desde NULL a NULL: perfil aún incompleto, permitido
            RETURN NEW;
        END IF;

        -- A partir de aquí NEW.date_of_birth IS NOT NULL: validar

        -- Fecha de nacimiento no puede ser futura
        IF NEW.date_of_birth > CURRENT_DATE THEN
            RAISE EXCEPTION 'invalid_birth_date: La fecha de nacimiento no puede ser una fecha futura.';
        END IF;

        -- Fecha de nacimiento razonablemente histórica (máximo 120 años)
        IF NEW.date_of_birth < CURRENT_DATE - INTERVAL '120 years' THEN
            RAISE EXCEPTION 'invalid_birth_date: La fecha de nacimiento no es válida.';
        END IF;

        -- Cálculo exacto de edad: age() devuelve un interval con años, meses y días
        IF (EXTRACT(YEAR FROM age(CURRENT_DATE, NEW.date_of_birth)))::integer < 18 THEN
            RAISE EXCEPTION 'underage: Los usuarios deben tener al menos 18 años para registrarse como clientes.';
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER profiles_enforce_minimum_age
    BEFORE INSERT OR UPDATE ON profiles
    FOR EACH ROW EXECUTE FUNCTION enforce_minimum_age();

-- ---------------------------------------------------------------------------
-- 3. STORES
--    Un comercio pertenece a un profile con role='store'.
-- ---------------------------------------------------------------------------
CREATE TABLE stores (
    id                      uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id                uuid        NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    name                    text        NOT NULL CHECK (length(trim(name)) > 0),
    description             text        NOT NULL DEFAULT '',
    address                 text        NOT NULL CHECK (length(trim(address)) > 0),
    latitude                double precision,
    longitude               double precision,
    phone                   text        NOT NULL DEFAULT '',
    image_url               text,
    is_open                 boolean     NOT NULL DEFAULT false,
    -- RN02: modalidades de entrega permitidas por el comercio
    has_own_delivery        boolean     NOT NULL DEFAULT false,
    allows_external_delivery boolean    NOT NULL DEFAULT true,
    allows_pickup           boolean     NOT NULL DEFAULT true,
    -- Horarios como JSON: { "monday": "09:00-22:00", ... }
    opening_hours           jsonb       NOT NULL DEFAULT '{}',
    is_active               boolean     NOT NULL DEFAULT true,
    created_at              timestamptz NOT NULL DEFAULT now(),
    updated_at              timestamptz NOT NULL DEFAULT now(),
    -- CHECK: un comercio debe ofrecer al menos una modalidad de entrega
    CONSTRAINT store_must_have_delivery_option
        CHECK (has_own_delivery OR allows_external_delivery OR allows_pickup)
);

CREATE TRIGGER stores_updated_at
    BEFORE UPDATE ON stores
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 4. PRODUCTS
--    Pertenecen a un comercio (RN07: un producto ↔ una tienda).
-- ---------------------------------------------------------------------------
CREATE TABLE products (
    id                       uuid           PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id                 uuid           NOT NULL REFERENCES stores(id) ON DELETE CASCADE,
    name                     text           NOT NULL CHECK (length(trim(name)) > 0),
    description              text           NOT NULL DEFAULT '',
    -- RN08: precio base (los pedidos congelan el precio en order_items)
    base_price               numeric(10, 2) NOT NULL CHECK (base_price >= 0),
    image_url                text,
    is_available             boolean        NOT NULL DEFAULT true,
    -- RN05: envases retornables
    is_returnable_container  boolean        NOT NULL DEFAULT false,
    container_deposit_price  numeric(10, 2) NOT NULL DEFAULT 0.00
                                            CHECK (container_deposit_price >= 0),
    -- RN04: tramos de precio por volumen almacenados como JSON
    -- Formato: [{"minQuantity": 6, "unitPrice": 2.00}, ...]
    quantity_tiers           jsonb          NOT NULL DEFAULT '[]',
    -- Reglas de precio adicionales (complementan quantity_tiers)
    -- Formato: [{"id":"..","productId":"..","minQuantity":12,"unitPrice":1.80,"isActive":true}]
    price_rules              jsonb          NOT NULL DEFAULT '[]',
    created_at               timestamptz    NOT NULL DEFAULT now(),
    updated_at               timestamptz    NOT NULL DEFAULT now()
);

CREATE TRIGGER products_updated_at
    BEFORE UPDATE ON products
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 5. ORDERS
--    Núcleo transaccional. Creado por el cliente.
-- ---------------------------------------------------------------------------
CREATE TABLE orders (
    id                   uuid                   PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id          uuid                   NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    store_id             uuid                   NOT NULL REFERENCES stores(id)   ON DELETE RESTRICT,
    status               order_status           NOT NULL DEFAULT 'created',
    delivery_mode        delivery_mode          NOT NULL,
    delivery_method      order_delivery_method  NOT NULL,
    payment_method       payment_method,                        -- NULL hasta que el cliente seleccione
    -- Estado de pago separado del estado del pedido
    payment_status       payment_status         NOT NULL DEFAULT 'pending',
    delivery_address     text                   NOT NULL CHECK (length(trim(delivery_address)) > 0),
    -- Importes congelados al crear el pedido (RN08)
    items_subtotal       numeric(10, 2)         NOT NULL CHECK (items_subtotal >= 0),
    containers_fee       numeric(10, 2)         NOT NULL DEFAULT 0.00 CHECK (containers_fee >= 0),
    delivery_fee         numeric(10, 2)         NOT NULL DEFAULT 0.00 CHECK (delivery_fee >= 0),
    total                numeric(10, 2)         NOT NULL CHECK (total >= 0),
    rejection_reason     text,
    confirmed_at         timestamptz,
    created_at           timestamptz            NOT NULL DEFAULT now(),
    updated_at           timestamptz            NOT NULL DEFAULT now(),
    -- Integridad: solo pedidos rechazados tienen motivo
    CONSTRAINT rejection_reason_only_on_rejected
        CHECK (
            (status = 'rejected' AND rejection_reason IS NOT NULL AND length(trim(rejection_reason)) > 0)
            OR (status <> 'rejected')
        ),
    -- Integridad: solo pedidos confirmados tienen confirmed_at
    CONSTRAINT confirmed_at_only_on_confirmed
        CHECK (
            (status IN ('confirmed','preparing','ready_for_pickup','picked_up',
                        'ready_for_delivery','looking_for_driver','no_drivers_available',
                        'driver_assigned','in_delivery','delivered')
             AND confirmed_at IS NOT NULL)
            OR (status IN ('created','rejected','cancelled'))
        ),
    -- Integridad: total = items_subtotal + containers_fee + delivery_fee
    CONSTRAINT total_equals_sum
        CHECK (
            total = items_subtotal + containers_fee + delivery_fee
        )
);

CREATE TRIGGER orders_updated_at
    BEFORE UPDATE ON orders
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 6. ORDER_ITEMS
--    Líneas del pedido con precio congelado (RN08).
--    ON DELETE CASCADE: eliminar el pedido elimina sus items.
-- ---------------------------------------------------------------------------
CREATE TABLE order_items (
    id                       uuid           PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id                 uuid           NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id               uuid           REFERENCES products(id) ON DELETE SET NULL,
    -- RN08: nombre y precio congelados en el momento de crear el pedido
    product_name             text           NOT NULL CHECK (length(trim(product_name)) > 0),
    frozen_unit_price        numeric(10, 2) NOT NULL CHECK (frozen_unit_price >= 0),
    quantity                 integer        NOT NULL CHECK (quantity > 0),
    -- RN05: depósito del envase congelado igual que el precio
    is_returnable            boolean        NOT NULL DEFAULT false,
    container_deposit_price  numeric(10, 2) NOT NULL DEFAULT 0.00
                                            CHECK (container_deposit_price >= 0),
    created_at               timestamptz    NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 7. ORDER_STATUS_HISTORY
--    Auditoría inmutable de cada transición de estado.
-- ---------------------------------------------------------------------------
CREATE TABLE order_status_history (
    id          uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id    uuid          NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    status      order_status  NOT NULL,
    changed_at  timestamptz   NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 8. DELIVERY_REQUESTS
--    Una por pedido (UNIQUE order_id activo).
--    RN01: solo se crea después de que el comercio confirma el pedido.
-- ---------------------------------------------------------------------------
CREATE TABLE delivery_requests (
    id                   uuid             PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id             uuid             NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    customer_id          uuid             NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    store_id             uuid             NOT NULL REFERENCES stores(id)  ON DELETE RESTRICT,
    origin_address       text             NOT NULL CHECK (length(trim(origin_address)) > 0),
    destination_address  text             NOT NULL CHECK (length(trim(destination_address)) > 0),
    distance_km          double precision CHECK (distance_km >= 0),
    reference_fare       numeric(10, 2)   NOT NULL CHECK (reference_fare >= 0),
    status               delivery_status  NOT NULL DEFAULT 'pending_offer',
    assigned_driver_id   uuid             REFERENCES profiles(id) ON DELETE RESTRICT,
    -- Tarifa acordada en centavos enteros (alineado con DeliveryOffer.agreedFareInCents)
    agreed_fare_cents    integer          CHECK (agreed_fare_cents > 0 AND agreed_fare_cents <= 10000000),
    created_at           timestamptz      NOT NULL DEFAULT now(),
    updated_at           timestamptz      NOT NULL DEFAULT now(),
    -- RN-NEG-01: evitar múltiples solicitudes activas para el mismo pedido.
    -- Una solicitud es activa si su estado no es terminal (delivered o cancelled).
    -- Implementado como índice UNIQUE parcial (ver migración 00002).
    CONSTRAINT delivery_request_has_driver_when_assigned
        CHECK (
            (status IN ('driver_assigned','arrived_at_store','picked_up','on_the_way','delivered')
             AND assigned_driver_id IS NOT NULL)
            OR (status IN ('pending_offer','cancelled'))
        ),
    CONSTRAINT agreed_fare_required_when_assigned
        CHECK (
            (status IN ('driver_assigned','arrived_at_store','picked_up','on_the_way','delivered')
             AND agreed_fare_cents IS NOT NULL)
            OR (status IN ('pending_offer','cancelled'))
        )
);

CREATE TRIGGER delivery_requests_updated_at
    BEFORE UPDATE ON delivery_requests
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 9. DELIVERY_OFFERS
--    Ofertas presentadas por repartidores.
--    Importes en centavos enteros (alineado con DeliveryOffer en Dart).
-- ---------------------------------------------------------------------------
CREATE TABLE delivery_offers (
    id                     uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    delivery_request_id    uuid          NOT NULL REFERENCES delivery_requests(id) ON DELETE CASCADE,
    driver_id              uuid          NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    driver_name            text          NOT NULL CHECK (length(trim(driver_name)) > 0),
    reference_fare_cents   integer       NOT NULL CHECK (reference_fare_cents > 0 AND reference_fare_cents <= 10000000),
    offered_fare_cents     integer       NOT NULL CHECK (offered_fare_cents > 0 AND offered_fare_cents <= 10000000),
    comment                text,
    status                 offer_status  NOT NULL DEFAULT 'pending',
    responded_at           timestamptz,
    expires_at             timestamptz,
    created_at             timestamptz   NOT NULL DEFAULT now(),
    -- Una oferta no puede responderse antes de crearse
    CONSTRAINT responded_after_created
        CHECK (responded_at IS NULL OR responded_at >= created_at),
    -- Oferta expirada no puede expirar antes de crearse
    CONSTRAINT expires_after_created
        CHECK (expires_at IS NULL OR expires_at >= created_at),
    -- Un repartidor no puede tener dos ofertas pendientes para la misma solicitud
    CONSTRAINT one_pending_offer_per_driver_per_request
        UNIQUE NULLS NOT DISTINCT (delivery_request_id, driver_id)
        -- Este UNIQUE aplica a todas las filas; el filtro de pendientes
        -- se gestiona a nivel de aplicación y función atómica (00002).
);

-- ---------------------------------------------------------------------------
-- 10. PAYMENT_RECORDS
--     Registros de pago contra entrega (efectivo y transferencia).
--     El repartidor registra, el comercio verifica. Nunca auto-confirmar.
-- ---------------------------------------------------------------------------
CREATE TABLE payment_records (
    id                   uuid            PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id             uuid            NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    delivery_request_id  uuid            REFERENCES delivery_requests(id) ON DELETE RESTRICT,
    -- Repartidor que registra el pago
    submitted_by         uuid            NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    method               payment_method  NOT NULL,
    -- Importes en centavos para exactitud aritmética
    amount_cents         integer         NOT NULL CHECK (amount_cents > 0),
    -- Vuelto: solo aplica para efectivo
    change_due_cents     integer         CHECK (change_due_cents >= 0),
    -- Datos de transferencia bancaria
    bank_name            text,
    reference_code       text,
    voucher_url          text,           -- URL en Supabase Storage
    -- Estado del pago: el comercio es el único que puede mover a 'paid'
    status               payment_status  NOT NULL DEFAULT 'submitted',
    -- Comercio que verifica
    verified_by          uuid            REFERENCES profiles(id) ON DELETE RESTRICT,
    verified_at          timestamptz,
    notes                text,
    created_at           timestamptz     NOT NULL DEFAULT now(),
    updated_at           timestamptz     NOT NULL DEFAULT now(),
    -- Integridad: el vuelto solo tiene sentido para efectivo
    CONSTRAINT change_only_for_cash
        CHECK (change_due_cents IS NULL OR method = 'cash'),
    -- Integridad: datos bancarios solo para transferencia
    CONSTRAINT bank_data_only_for_transfer
        CHECK (
            method = 'transfer'
            OR (bank_name IS NULL AND reference_code IS NULL AND voucher_url IS NULL)
        ),
    -- Integridad: verified_by y verified_at se establecen juntos
    CONSTRAINT verified_fields_consistent
        CHECK (
            (verified_by IS NOT NULL AND verified_at IS NOT NULL)
            OR (verified_by IS NULL AND verified_at IS NULL)
        ),
    -- Integridad: el pago verificado debe tener verificador
    CONSTRAINT paid_requires_verification
        CHECK (
            status NOT IN ('paid', 'rejected', 'refunded')
            OR verified_by IS NOT NULL
        ),
    -- Evitar registrar el mismo pago dos veces para el mismo pedido
    CONSTRAINT one_active_payment_per_order
        UNIQUE (order_id)
);

CREATE TRIGGER payment_records_updated_at
    BEFORE UPDATE ON payment_records
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 11. CONVERSATIONS
--    Hilos de chat entre participantes autorizados.
-- ---------------------------------------------------------------------------
CREATE TABLE conversations (
    id             uuid                PRIMARY KEY DEFAULT gen_random_uuid(),
    type           conversation_type   NOT NULL,
    -- Contexto opcional: pedido, tienda o servicio
    order_id       uuid                REFERENCES orders(id) ON DELETE SET NULL,
    subject_id     text,               -- ID opaco: storeId o serviceId
    subject_title  text,               -- Label humano
    created_at     timestamptz         NOT NULL DEFAULT now(),
    updated_at     timestamptz         NOT NULL DEFAULT now()
);

CREATE TRIGGER conversations_updated_at
    BEFORE UPDATE ON conversations
    FOR EACH ROW EXECUTE FUNCTION moddatetime(updated_at);

-- ---------------------------------------------------------------------------
-- 12. CONVERSATION_PARTICIPANTS
--    Quién puede leer y escribir en cada conversación.
-- ---------------------------------------------------------------------------
CREATE TABLE conversation_participants (
    conversation_id  uuid         NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    user_id          uuid         NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    role             text         NOT NULL DEFAULT 'member',
    last_read_at     timestamptz,
    joined_at        timestamptz  NOT NULL DEFAULT now(),
    PRIMARY KEY (conversation_id, user_id)
);

-- ---------------------------------------------------------------------------
-- 13. CHAT_MESSAGES
--    Mensajes de texto dentro de una conversación.
-- ---------------------------------------------------------------------------
CREATE TABLE chat_messages (
    id               uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    conversation_id  uuid         NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    sender_id        uuid         NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    sender_name      text         NOT NULL DEFAULT '',
    content          text         NOT NULL CHECK (length(trim(content)) > 0),
    is_read          boolean      NOT NULL DEFAULT false,
    created_at       timestamptz  NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 14. RATINGS
--    Calificación del cliente al repartidor por una entrega.
--    Un deliveryRequestId ↔ una sola calificación (UNIQUE).
-- ---------------------------------------------------------------------------
CREATE TABLE ratings (
    id                   uuid     PRIMARY KEY DEFAULT gen_random_uuid(),
    delivery_request_id  uuid     NOT NULL REFERENCES delivery_requests(id) ON DELETE RESTRICT,
    customer_id          uuid     NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    driver_id            uuid     NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    score                integer  NOT NULL CHECK (score BETWEEN 1 AND 5),
    comment              text     CHECK (comment IS NULL OR length(comment) <= 500),
    created_at           timestamptz NOT NULL DEFAULT now(),
    -- Una sola calificación por entrega
    CONSTRAINT one_rating_per_delivery UNIQUE (delivery_request_id),
    -- RN-RATING: el cliente no puede calificar su propia entrega
    CONSTRAINT customer_differs_from_driver CHECK (customer_id <> driver_id)
);
