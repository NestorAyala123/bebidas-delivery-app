-- =============================================================================
-- MIGRACIÓN 00008: Función atómica para creación de pedidos (v7 — integral)
-- =============================================================================
-- ESTADO: PROPUESTA — NO APLICAR hasta recibir autorización expresa.
--
-- Hallazgos de auditoría resueltos conjuntamente:
--
--  1. base_price: la columna es numeric(10,2) CHECK (>= 0), así que lectura
--     no desborda; se añade validación defensiva (nulo/negativo/tope)
--     ANTES de asignar a v_unit_price.
--  2. container_deposit_price: validación defensiva (nulo/negativo/tope)
--     antes de acumular en v_unit_deposits y antes del congelado; RN05
--     intacta; acumulador numeric sin precisión no desborda.
--  3. Compatibilidad con OrderMapper.fromJson (inspeccionado): el mapper
--     lee id, customer_id, store_id, status, delivery_mode,
--     delivery_method, payment_method, payment_status, delivery_address,
--     containers_fee, delivery_fee, created_at, confirmed_at,
--     rejection_reason, order_items[{product_id, product_name,
--     frozen_unit_price, quantity, is_returnable, container_deposit_price}]
--     y order_status_history[{status, changed_at}]. NO lee items_subtotal
--     ni total (los recalcula); se devuelven igualmente por completitud.
--     Todos presentes en la respuesta.
--  4. Cantidades: validación del JSON ORIGINAL por elemento (no conversión
--     implícita de jsonb_to_recordset): elemento objeto; product_id
--     string con regex UUID; quantity json number cuyo texto crudo matchea
--     ^\d+$ (rechaza 6.5, "6" como string, -3, 1e2, null); rango 1..999
--     por línea y agregado. Límites 50/999 intactos.
--  5. minQuantity: máximo 10 dígitos (int4) y unitPrice máximo 13 caracteres
--     validados por LONGITUD antes de cualquier conversión; conversión a
--     numeric sin precisión; tope 99,999,999.99 antes de asignar a
--     numeric(10,2). Acumuladores numeric sin precisión. total_overflow
--     antes de insertar.
--  6. Tablas temporales: DROP IF EXISTS + referencias totalmente
--     calificadas pg_temp._* → una segunda llamada en la misma sesión o
--     transacción no colisiona; con search_path='' el prefijo explícito
--     evita que objetos de otro schema (o del usuario) interfieran.
--  7. Prioridad de precios: duplicado de minQuantity entre tiers, reglas
--     activas o inactivas → corrupt_price_data (el dominio ya lo rechaza
--     al guardar: SaveProductUseCase usa un único set tierMinimums).
--     Sin duplicados, la prioridad 'mayor minQuantity gana' no tiene
--     ambigüedad; el recorrido tiers-primero es equivalente al dominio.
--  8. Dirección: VERIFICADO que el dominio (CreateOrderInput, constructor
--     Order) y el esquema (CHECK length > 0 en orders.delivery_address)
--     exigen dirección no vacía para TODAS las modalidades, incluido
--     pickup. Se mantiene el requisito; eliminarlo violaría el CHECK.
-- =============================================================================

CREATE OR REPLACE FUNCTION public.create_order_with_items(
    p_store_id                uuid,
    p_delivery_mode           public.delivery_mode,
    p_delivery_method         public.order_delivery_method,
    p_payment_method          public.payment_method,
    p_delivery_address        text,
    p_returned_containers     integer,
    p_delivery_distance_km    double precision,
    p_items                   jsonb
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    c_max_distinct_products    constant integer := 50;
    c_max_quantity_per_product constant integer := 999;
    -- Tope de los numeric(10,2) de orders/order_items: 99,999,999.99
    c_max_amount               constant numeric := 99999999.99;
    c_uuid_pattern             constant text   := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';

    v_customer_id    uuid;
    v_dob            date;
    v_is_active      boolean;
    v_role           public.user_role;
    v_age_years      integer;
    v_store          public.stores;

    v_product_id     uuid;
    v_quantity       integer;
    v_product        public.products;

    v_unit_price     numeric(10, 2);   -- solo recibe valores ya validados
    v_tier_price     numeric;          -- sin precisión: conversión jamás desborda
    v_tier_qty_num   numeric;          -- sin precisión
    v_tier           jsonb;
    v_tier_qty_raw   text;
    v_tier_price_raw text;
    v_tier_active    text;
    v_best_min_qty   integer;
    v_seen_min_qties numeric[] := ARRAY[]::numeric[];  -- detección de duplicados

    v_item           jsonb;
    v_pid_raw        text;
    v_qty_raw        text;

    -- Acumuladores: numeric SIN precisión (el cálculo no puede desbordarse)
    v_items_subtotal numeric := 0;
    v_containers_fee numeric := 0;
    v_delivery_fee   numeric := 0;
    v_missing_fee    numeric := 0;
    v_total          numeric;

    v_required_containers integer := 0;
    v_returned        integer := 0;
    v_unit_deposits   numeric[] := ARRAY[]::numeric[];

    v_distinct_count integer;
    v_bad_qty        integer;

    v_order_id       uuid;
    v_response       json;
BEGIN
    -- ══ 1. Identidad + perfil bloqueado (FOR SHARE) + rol + edad +18 ═════
    v_customer_id := auth.uid();
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'unauthenticated: Se requiere autenticación para crear un pedido.'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT p.date_of_birth, p.is_active, p.role
      INTO v_dob, v_is_active, v_role
      FROM public.profiles p
     WHERE p.id = v_customer_id
       FOR SHARE;

    IF v_is_active IS NULL THEN
        RAISE EXCEPTION 'profile_not_found: No existe perfil para el usuario autenticado.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(v_is_active, false) THEN
        RAISE EXCEPTION 'inactive_account: La cuenta está desactivada.'
            USING ERRCODE = 'P0003';
    END IF;

    IF v_role IS DISTINCT FROM 'client' THEN
        RAISE EXCEPTION 'forbidden_role: Solo usuarios con rol client pueden crear pedidos. Rol actual: %', v_role
            USING ERRCODE = 'P0004';
    END IF;

    IF v_dob IS NULL THEN
        RAISE EXCEPTION 'age_required: El cliente debe registrar su fecha de nacimiento.'
            USING ERRCODE = 'P0005';
    END IF;
    v_age_years := (EXTRACT(YEAR FROM age(CURRENT_DATE, v_dob)))::integer;
    IF v_age_years < 18 THEN
        RAISE EXCEPTION 'underage: Se requiere al menos 18 años. Edad: %', v_age_years
            USING ERRCODE = 'P0006';
    END IF;

    -- ══ 2. Tienda bloqueada (FOR SHARE): flags RN02 congelados ═════════════
    SELECT * INTO v_store FROM public.stores s
     WHERE s.id = p_store_id AND s.is_active = true
       FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'store_not_found: El comercio no existe o no está activo.'
            USING ERRCODE = 'P0007';
    END IF;

    -- ══ 4. Par mode+method válido (pares fijos del dominio Order) ═════════
    -- Corrección (auditoría): nulidad de los ENUM antes de las
    -- combinaciones. Una columna ENUM de PostgreSQL acepta NULL; el rechazo
    -- explícito evita que NULL llegue a los controles de pares con un
    -- mensaje confuso.
    IF p_delivery_mode IS NULL THEN
        RAISE EXCEPTION 'invalid_delivery_mode: La modalidad de entrega es obligatoria.'
            USING ERRCODE = 'P0018';
    END IF;
    IF p_delivery_method IS NULL THEN
        RAISE EXCEPTION 'invalid_delivery_method: El método de entrega es obligatorio.'
            USING ERRCODE = 'P0018';
    END IF;
    IF NOT (
        (p_delivery_mode = 'pickup_at_store'  AND p_delivery_method = 'pickup')
     OR (p_delivery_mode = 'own_delivery'    AND p_delivery_method = 'store_delivery')
     OR (p_delivery_mode = 'external_driver' AND p_delivery_method = 'external_delivery')
    ) THEN
        RAISE EXCEPTION 'invalid_delivery_combination: El par delivery_mode=% / delivery_method=% no es válido.',
            p_delivery_mode, p_delivery_method
            USING ERRCODE = 'P0015';
    END IF;

    IF p_delivery_mode = 'own_delivery' AND NOT v_store.has_own_delivery THEN
        RAISE EXCEPTION 'delivery_mode_not_allowed: El comercio no ofrece delivery propio (RN02).'
            USING ERRCODE = 'P0008';
    END IF;
    IF p_delivery_mode = 'external_driver' AND NOT v_store.allows_external_delivery THEN
        RAISE EXCEPTION 'delivery_mode_not_allowed: El comercio no permite repartidores externos (RN02).'
            USING ERRCODE = 'P0008';
    END IF;
    IF p_delivery_mode = 'pickup_at_store' AND NOT v_store.allows_pickup THEN
        RAISE EXCEPTION 'delivery_mode_not_allowed: El comercio no permite retiro en local (RN02).'
            USING ERRCODE = 'P0008';
    END IF;

    -- ══ Método de pago: OBLIGATORIO en la creación (dominio) ═══════════════
    -- La columna orders.payment_method es ENUM sin NOT NULL (PostgreSQL
    -- aceptaría NULL), pero el dominio exige el método al crear el pedido:
    -- CreateOrderInput.paymentMethod es required y Order.isCheckoutReady
    -- exige isPaymentRegistered (paymentMethod != null). Corrección de
    -- auditoría: la v7 permitía NULL; se rechaza aquí de forma explícita.
    IF p_payment_method IS NULL THEN
        RAISE EXCEPTION 'invalid_payment_method: El método de pago es obligatorio (efectivo o transferencia).'
            USING ERRCODE = 'P0018';
    END IF;

    -- ══ 8. Dirección: obligatoria para TODAS las modalidades ══════════════
    -- Verificado: el dominio (CreateOrderInput / Order) y el CHECK del
    -- esquema (length > 0) la exigen también para pickup_at_store.
    IF p_delivery_address IS NULL OR length(trim(p_delivery_address)) = 0 THEN
        RAISE EXCEPTION 'invalid_address: La dirección de entrega es obligatoria.'
            USING ERRCODE = 'P0010';
    END IF;

    -- ══ 4. p_items: forma y validación ESTRICTA por elemento ═══════════════
    IF p_items IS NULL THEN
        RAISE EXCEPTION 'invalid_items: p_items no puede ser nulo.'
            USING ERRCODE = 'P0009';
    END IF;
    IF jsonb_typeof(p_items) <> 'array' THEN
        RAISE EXCEPTION 'invalid_items: p_items debe ser un array JSON.'
            USING ERRCODE = 'P0009';
    END IF;
    IF jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'invalid_items: El pedido debe tener al menos un ítem.'
            USING ERRCODE = 'P0009';
    END IF;

    -- Corrección 6: idempotencia y calificación absoluta de tablas temporales
    DROP TABLE IF EXISTS pg_temp._order_lines;
    CREATE TEMP TABLE _order_lines (
        product_id uuid NOT NULL,
        quantity   integer NOT NULL
    );

    -- Validación del JSON ORIGINAL: ninguna conversión implícita.
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
        IF jsonb_typeof(v_item) <> 'object' THEN
            RAISE EXCEPTION 'invalid_items: cada ítem debe ser un objeto JSON. Elemento: %', v_item
                USING ERRCODE = 'P0009';
        END IF;

        -- product_id: debe ser string con formato UUID
        IF jsonb_typeof(COALESCE(v_item->'product_id', 'null'::jsonb)) <> 'string' THEN
            RAISE EXCEPTION 'invalid_items: product_id debe ser una cadena. Elemento: %', v_item
                USING ERRCODE = 'P0009';
        END IF;
        v_pid_raw := v_item->>'product_id';
        IF v_pid_raw !~ c_uuid_pattern THEN
            RAISE EXCEPTION 'invalid_items: product_id no es un UUID válido: %', v_pid_raw
                USING ERRCODE = 'P0009';
        END IF;

        -- quantity: debe ser number JSON (no string), texto crudo ^\d+$
        IF jsonb_typeof(COALESCE(v_item->'quantity', 'null'::jsonb)) <> 'number' THEN
            RAISE EXCEPTION 'invalid_items: quantity debe ser un número JSON. Elemento: %', v_item
                USING ERRCODE = 'P0009';
        END IF;
        v_qty_raw := v_item->>'quantity';
        IF v_qty_raw IS NULL OR v_qty_raw !~ '^\d+$' THEN
            RAISE EXCEPTION 'invalid_items: quantity debe ser entero positivo sin signo: %', v_qty_raw
                USING ERRCODE = 'P0009';
        END IF;
        IF char_length(v_qty_raw) > 10 THEN
            RAISE EXCEPTION 'invalid_items: quantity fuera de rango: %', v_qty_raw
                USING ERRCODE = 'P0009';
        END IF;
        IF v_qty_raw::numeric < 1 OR v_qty_raw::numeric > c_max_quantity_per_product THEN
            RAISE EXCEPTION 'invalid_items: la cantidad por línea debe estar entre 1 y %: %',
                c_max_quantity_per_product, v_qty_raw
                USING ERRCODE = 'P0009';
        END IF;

        INSERT INTO pg_temp._order_lines (product_id, quantity)
        VALUES (v_pid_raw::uuid, v_qty_raw::integer);
    END LOOP;

    -- Límites: productos distintos y cantidad agregada
    SELECT count(DISTINCT product_id) INTO v_distinct_count FROM pg_temp._order_lines;
    IF v_distinct_count < 1 OR v_distinct_count > c_max_distinct_products THEN
        RAISE EXCEPTION 'invalid_items: El pedido debe tener entre 1 y % productos distintos.',
            c_max_distinct_products
            USING ERRCODE = 'P0009';
    END IF;

    SELECT count(*) INTO v_bad_qty FROM (
        SELECT sum(quantity) AS total_qty
          FROM pg_temp._order_lines GROUP BY product_id
    ) g WHERE total_qty < 1 OR total_qty > c_max_quantity_per_product;
    IF v_bad_qty > 0 THEN
        RAISE EXCEPTION 'invalid_items: La cantidad total por producto debe estar entre 1 y %.',
            c_max_quantity_per_product
            USING ERRCODE = 'P0009';
    END IF;

    DROP TABLE IF EXISTS pg_temp._order_freeze;
    CREATE TEMP TABLE _order_freeze (
        product_id        uuid NOT NULL,
        product_name      text NOT NULL,
        unit_price        numeric(10, 2) NOT NULL,
        quantity          integer NOT NULL,
        is_returnable     boolean NOT NULL,
        container_deposit numeric(10, 2) NOT NULL
    );

    -- ══ Productos: bloqueos en ORDEN + cálculo en recorrido único ══════════
    FOR v_product_id, v_quantity IN
        SELECT l.product_id, sum(l.quantity)::integer
          FROM pg_temp._order_lines l
         GROUP BY l.product_id
         ORDER BY l.product_id
    LOOP
        SELECT * INTO v_product FROM public.products pr
         WHERE pr.id = v_product_id
           FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'product_not_found: El producto % no existe.', v_product_id
                USING ERRCODE = 'P0011';
        END IF;
        IF v_product.store_id IS DISTINCT FROM p_store_id THEN
            RAISE EXCEPTION 'product_store_mismatch: El producto % no pertenece al comercio del pedido (RN07).', v_product_id
                USING ERRCODE = 'P0012';
        END IF;
        IF NOT COALESCE(v_product.is_available, false) THEN
            RAISE EXCEPTION 'product_unavailable: El producto "%" no está disponible.', v_product.name
                USING ERRCODE = 'P0013';
        END IF;

        -- ══ 1. base_price: validación defensiva ANTES de usar ════════════
        IF v_product.base_price IS NULL
           OR v_product.base_price < 0
           OR v_product.base_price > c_max_amount THEN
            RAISE EXCEPTION 'corrupt_price_data: base_price inválido en %: %', v_product_id, v_product.base_price
                USING ERRCODE = 'P0016';
        END IF;

        -- ══ 2. container_deposit_price: validación ANTES de acumular ═════
        IF v_product.container_deposit_price IS NULL
           OR v_product.container_deposit_price < 0
           OR v_product.container_deposit_price > c_max_amount THEN
            RAISE EXCEPTION 'corrupt_price_data: container_deposit_price inválido en %: %',
                v_product_id, v_product.container_deposit_price
                USING ERRCODE = 'P0016';
        END IF;

        -- ══ Estructura de los JSONB de precios ═══════════════════════════
        IF COALESCE(v_product.quantity_tiers, '[]'::jsonb) IS NULL
           OR jsonb_typeof(COALESCE(v_product.quantity_tiers, '[]'::jsonb)) <> 'array' THEN
            RAISE EXCEPTION 'corrupt_price_data: quantity_tiers del producto % no es un array JSON.', v_product_id
                USING ERRCODE = 'P0016';
        END IF;
        IF jsonb_typeof(COALESCE(v_product.price_rules, '[]'::jsonb)) <> 'array' THEN
            RAISE EXCEPTION 'corrupt_price_data: price_rules del producto % no es un array JSON.', v_product_id
                USING ERRCODE = 'P0016';
        END IF;

        v_unit_price     := v_product.base_price;
        v_best_min_qty   := 0;
        v_seen_min_qties := ARRAY[]::numeric[];

        -- ── quantity_tiers: validación por longitud, duplicados y tope ────
        FOR v_tier IN SELECT * FROM jsonb_array_elements(
            COALESCE(v_product.quantity_tiers, '[]'::jsonb)) LOOP

            IF jsonb_typeof(v_tier) <> 'object' THEN
                RAISE EXCEPTION 'corrupt_price_data: tier de % no es objeto: %', v_product_id, v_tier
                    USING ERRCODE = 'P0016';
            END IF;
            v_tier_qty_raw   := v_tier->>'minQuantity';
            v_tier_price_raw := v_tier->>'unitPrice';

            IF v_tier_qty_raw IS NULL OR v_tier_qty_raw !~ '^\d+$' THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity inválido en quantity_tiers de %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF char_length(v_tier_qty_raw) > 10 THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity excede 10 dígitos en %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF v_tier_price_raw IS NULL OR v_tier_price_raw !~ '^\d+(\.\d{1,2})?$' THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice inválido en quantity_tiers de %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF char_length(v_tier_price_raw) > 13 THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice excede 13 caracteres en %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;

            v_tier_qty_num := v_tier_qty_raw::numeric;
            v_tier_price   := v_tier_price_raw::numeric;

            IF v_tier_qty_num < 1 OR v_tier_qty_num > 2147483647 THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity fuera de rango en %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF v_tier_price > c_max_amount THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice fuera de rango en %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;

            -- Corrección 7: minQuantity duplicado → corrupto (el dominio
            -- ya lo impide al guardar; detectarlo elimina ambigüedad).
            IF v_tier_qty_num = ANY (v_seen_min_qties) THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity % duplicado en los precios de %.',
                    v_tier_qty_raw, v_product_id
                    USING ERRCODE = 'P0016';
            END IF;
            v_seen_min_qties := array_append(v_seen_min_qties, v_tier_qty_num);

            IF v_tier_qty_num::integer > v_best_min_qty
               AND v_tier_qty_num::integer <= v_quantity THEN
                v_best_min_qty := v_tier_qty_num::integer;
                v_unit_price   := round(v_tier_price, 2);
            END IF;
        END LOOP;

        -- ── price_rules: mismo rigor + isActive; duplicados compartidos ───
        FOR v_tier IN SELECT * FROM jsonb_array_elements(
            COALESCE(v_product.price_rules, '[]'::jsonb)) LOOP

            IF jsonb_typeof(v_tier) <> 'object' THEN
                RAISE EXCEPTION 'corrupt_price_data: regla de % no es objeto: %', v_product_id, v_tier
                    USING ERRCODE = 'P0016';
            END IF;
            v_tier_qty_raw   := v_tier->>'minQuantity';
            v_tier_price_raw := v_tier->>'unitPrice';
            v_tier_active    := v_tier->>'isActive';

            IF v_tier_active IS NOT NULL AND v_tier_active NOT IN ('true', 'false') THEN
                RAISE EXCEPTION 'corrupt_price_data: isActive inválido en price_rules de %: %',
                    v_product_id, v_tier_active
                    USING ERRCODE = 'P0016';
            END IF;
            IF v_tier_qty_raw IS NULL OR v_tier_qty_raw !~ '^\d+$' THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity inválido en price_rules de %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF char_length(v_tier_qty_raw) > 10 THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity excede 10 dígitos en %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF v_tier_price_raw IS NULL OR v_tier_price_raw !~ '^\d+(\.\d{1,2})?$' THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice inválido en price_rules de %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF char_length(v_tier_price_raw) > 13 THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice excede 13 caracteres en %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;

            v_tier_qty_num := v_tier_qty_raw::numeric;
            v_tier_price   := v_tier_price_raw::numeric;

            IF v_tier_qty_num < 1 OR v_tier_qty_num > 2147483647 THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity fuera de rango en price_rules de %: %',
                    v_product_id, v_tier_qty_raw
                    USING ERRCODE = 'P0016';
            END IF;
            IF v_tier_price > c_max_amount THEN
                RAISE EXCEPTION 'corrupt_price_data: unitPrice fuera de rango en price_rules de %: %',
                    v_product_id, v_tier_price_raw
                    USING ERRCODE = 'P0016';
            END IF;

            -- Duplicado contra tiers Y contra reglas (activas o no):
            -- el dominio usa un único set tierMinimums compartido.
            IF v_tier_qty_num = ANY (v_seen_min_qties) THEN
                RAISE EXCEPTION 'corrupt_price_data: minQuantity % duplicado en los precios de %.',
                    v_tier_qty_raw, v_product_id
                    USING ERRCODE = 'P0016';
            END IF;
            v_seen_min_qties := array_append(v_seen_min_qties, v_tier_qty_num);

            IF COALESCE(v_tier_active, 'true') = 'true'
               AND v_tier_qty_num::integer > v_best_min_qty
               AND v_tier_qty_num::integer <= v_quantity THEN
                v_best_min_qty := v_tier_qty_num::integer;
                v_unit_price   := round(v_tier_price, 2);
            END IF;
        END LOOP;

        -- Acumular sobre numeric ilimitado (sin 22003 posible)
        v_items_subtotal := v_items_subtotal + round(v_unit_price * v_quantity, 2);

        -- Requeridos de envase y depósitos unitarios (RN05)
        IF COALESCE(v_product.is_returnable_container, false) THEN
            v_required_containers := v_required_containers + v_quantity;
            FOR i IN 1..v_quantity LOOP
                v_unit_deposits := array_append(
                    v_unit_deposits,
                    v_product.container_deposit_price
                );
            END LOOP;
        END IF;

        INSERT INTO pg_temp._order_freeze (
            product_id, product_name, unit_price, quantity,
            is_returnable, container_deposit
        ) VALUES (
            v_product_id,
            COALESCE(v_product.name, ''),
            v_unit_price,
            v_quantity,
            COALESCE(v_product.is_returnable_container, false),
            v_product.container_deposit_price
        );
    END LOOP;

    -- ══ RN05: depósitos faltantes; clamp igual que Dart ═══════════════════
    v_returned := LEAST(
        GREATEST(COALESCE(p_returned_containers, 0), 0),
        v_required_containers
    );

    IF v_required_containers > 0 THEN
        SELECT array_agg(d ORDER BY d DESC) INTO v_unit_deposits
          FROM unnest(v_unit_deposits) AS d;

        FOR i IN 1..COALESCE(array_length(v_unit_deposits, 1), 0) LOOP
            IF i > v_returned THEN
                v_missing_fee := v_missing_fee + COALESCE(v_unit_deposits[i], 0);
            END IF;
        END LOOP;
    END IF;
    v_containers_fee := round(v_missing_fee, 2);

    -- ══ Tarifa de entrega: cálculo EXPLÍCITAMENTE numeric ═════════════════
    -- Regla: $1.50 + $0.50/km, máx 50 km, pickup sin costo.
    IF p_delivery_mode = 'pickup_at_store' THEN
        v_delivery_fee := 0;
    ELSE
        IF p_delivery_distance_km IS NULL
           OR p_delivery_distance_km < 0
           OR p_delivery_distance_km > 50.0 THEN
            RAISE EXCEPTION 'invalid_distance: La distancia de entrega debe estar entre 0 y 50 km.'
                USING ERRCODE = 'P0014';
        END IF;
        v_delivery_fee := round(
            1.50::numeric + (p_delivery_distance_km::numeric * 0.50::numeric),
            2
        );
    END IF;

    v_total := round(
        COALESCE(v_items_subtotal, 0)
      + COALESCE(v_containers_fee, 0)
      + COALESCE(v_delivery_fee, 0),
        2
    );

    -- ══ total_overflow: ANTES de insertar en numeric(10,2) ════════════════
    IF v_items_subtotal > c_max_amount
       OR v_containers_fee > c_max_amount
       OR v_delivery_fee   > c_max_amount
       OR v_total          > c_max_amount THEN
        RAISE EXCEPTION 'total_overflow: El importe del pedido supera el máximo soportado. Subtotal: %, Envases: %, Envío: %, Total: %',
            v_items_subtotal, v_containers_fee, v_delivery_fee, v_total
            USING ERRCODE = 'P0017';
    END IF;

    -- ══ Inserción atómica: pedido + historial + ítems ═════════════════════
    -- SEMÁNTICA DEL ESTADO 'created' (verificado contra el dominio):
    -- Es una SOLICITUD PRELIMINAR, no un pedido oficial. El carácter
    -- oficial solo se adquiere cuando el comercio ACEPTA (transición
    -- 'confirmed' via update_order_status, que valida que el llamante es
    -- el dueño de la tienda). Evidencia:
    --   1. OrderStatus.canSearchDriver => solo 'confirmed' (RN01): la
    --      búsqueda de repartidor queda bloqueada hasta la aceptación.
    --   2. DeliveryRequest exige isOrderConfirmedByStore (constructor,
    --      lanza si el pedido no está confirmado): esta función NO crea
    --      delivery_requests; solo el flujo del comercio puede hacerlo.
    --   3. Transiciones desde 'created' (Order._canTransitionTo): solo
    --      confirmed | rejected | cancelled. Nada comercial ocurre antes.
    --   4. CHECK confirmed_at_only_on_confirmed: 'created' tiene
    --      confirmed_at NULL — no está oficialmente aceptado.
    --   5. payment_status nace 'pending': nada se cobra en este punto.
    -- La persistencia inmediata en 'created' es, por tanto, correcta: es
    -- la solicitud que el comercio verá en su cola para aceptar o rechazar.
    INSERT INTO public.orders (
        customer_id, store_id, status,
        delivery_mode, delivery_method, payment_method,
        payment_status, delivery_address,
        items_subtotal, containers_fee, delivery_fee, total
    )
    VALUES (
        v_customer_id, p_store_id, 'created',
        p_delivery_mode, p_delivery_method, p_payment_method,
        'pending', trim(p_delivery_address),
        v_items_subtotal, v_containers_fee, v_delivery_fee, v_total
    )
    RETURNING id INTO v_order_id;

    -- SECURITY DEFINER (bypass de "sin insert directo"), igual que
    -- update_order_status: fila 'created' en la MISMA transacción.
    INSERT INTO public.order_status_history (order_id, status, changed_at)
    VALUES (v_order_id, 'created', now());

    INSERT INTO public.order_items (
        order_id, product_id, product_name,
        frozen_unit_price, quantity,
        is_returnable, container_deposit_price
    )
    SELECT
        v_order_id, f.product_id, f.product_name,
        f.unit_price, f.quantity,
        f.is_returnable, f.container_deposit
      FROM pg_temp._order_freeze f;

    -- ══ 3. Respuesta: TODOS los campos del mapper + items_subtotal ═══════
    -- El mapper recalcula subtotal y total, pero se devuelven igualmente.
    SELECT json_build_object(
        'id',                   o.id,
        'customer_id',          o.customer_id,
        'store_id',             o.store_id,
        'status',               o.status,
        'delivery_mode',        o.delivery_mode,
        'delivery_method',      o.delivery_method,
        'payment_method',       o.payment_method,
        'payment_status',       o.payment_status,
        'delivery_address',     o.delivery_address,
        'items_subtotal',       o.items_subtotal,
        'containers_fee',       o.containers_fee,
        'delivery_fee',         o.delivery_fee,
        'total',                o.total,
        'rejection_reason',     o.rejection_reason,
        'confirmed_at',         o.confirmed_at,
        'created_at',           o.created_at,
        'order_items',          COALESCE((
            SELECT json_agg(json_build_object(
                'product_id',              i.product_id,
                'product_name',            i.product_name,
                'frozen_unit_price',       i.frozen_unit_price,
                'quantity',               i.quantity,
                'is_returnable',           i.is_returnable,
                'container_deposit_price', i.container_deposit_price
            ) ORDER BY i.product_name)
              FROM public.order_items i
             WHERE i.order_id = v_order_id
        ), '[]'::json),
        'order_status_history', COALESCE((
            SELECT json_agg(json_build_object(
                'status',    h.status,
                'changed_at', h.changed_at
            ) ORDER BY h.changed_at)
              FROM public.order_status_history h
             WHERE h.order_id = v_order_id
        ), '[]'::json)
    )
      INTO v_response
      FROM public.orders o
     WHERE o.id = v_order_id;

    RETURN v_response;
END;
$$;

-- ══ Permisos: SOLO authenticated ══════════════════════════════════════════
REVOKE EXECUTE ON FUNCTION public.create_order_with_items(
    uuid, public.delivery_mode, public.order_delivery_method,
    public.payment_method, text, integer, double precision, jsonb
) FROM PUBLIC;

REVOKE EXECUTE ON FUNCTION public.create_order_with_items(
    uuid, public.delivery_mode, public.order_delivery_method,
    public.payment_method, text, integer, double precision, jsonb
) FROM anon;

REVOKE EXECUTE ON FUNCTION public.create_order_with_items(
    uuid, public.delivery_mode, public.order_delivery_method,
    public.payment_method, text, integer, double precision, jsonb
) FROM service_role;

GRANT EXECUTE ON FUNCTION public.create_order_with_items(
    uuid, public.delivery_mode, public.order_delivery_method,
    public.payment_method, text, integer, double precision, jsonb
) TO authenticated;


-- =============================================================================
-- CONSULTAS DE VERIFICACIÓN POST-INSTALACIÓN (V1–V7)
-- =============================================================================

-- V1. Firma y configuración de seguridad
SELECT proname, pronargs, pg_get_function_arguments(oid) AS args,
       prosecdef, proconfig
FROM pg_proc
WHERE proname = 'create_order_with_items'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');
-- Esperado: pronargs = 8, prosecdef = true, proconfig con search_path vacío.

-- V2. Permisos efectivos: SOLO authenticated
SELECT grantee, privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema = 'public'
  AND routine_name    = 'create_order_with_items'
ORDER BY grantee;
-- Esperado: exactamente 1 fila, authenticated con EXECUTE.

-- V3. has_function_privilege por rol
SELECT
    has_function_privilege('anon',
        'public.create_order_with_items(uuid,delivery_mode,order_delivery_method,payment_method,text,integer,double precision,jsonb)'::regprocedure,
        'EXECUTE') AS anon_puede,            -- esperado: false
    has_function_privilege('authenticated',
        'public.create_order_with_items(uuid,delivery_mode,order_delivery_method,payment_method,text,integer,double precision,jsonb)'::regprocedure,
        'EXECUTE') AS authenticated_puede,  -- esperado: true
    has_function_privilege('service_role',
        'public.create_order_with_items(uuid,delivery_mode,order_delivery_method,payment_method,text,integer,double precision,jsonb)'::regprocedure,
        'EXECUTE') AS service_role_puede;    -- esperado: false

-- V4. search_path REALMENTE vacío (dos formas legítimas según versión PG)
SELECT proname,
       CASE
         WHEN proconfig::text IN ('{search_path=}', '{search_path=""}')
         THEN 'PASS: search_path vacío (' || proconfig::text || ')'
         ELSE 'FAIL: proconfig = ' || COALESCE(proconfig::text, 'NULL')
       END AS search_path_check,
       CASE WHEN prosecdef THEN 'PASS: SECURITY DEFINER'
            ELSE 'FAIL' END AS security_definer_check
FROM pg_proc
WHERE proname = 'create_order_with_items'
  AND pronamespace = (SELECT oid FROM pg_namespace WHERE nspname = 'public');

-- V5. Historial inicial tras una llamada RPC real:
--   SELECT count(*) FROM order_status_history
--    WHERE order_id = '<uuid-devuelto>' AND status = 'created';
-- Esperado: 1

-- V6. El ACL no conservó permisos previos
SELECT grantee
FROM information_schema.routine_privileges
WHERE specific_schema = 'public'
  AND routine_name    = 'create_order_with_items'
  AND grantee IN ('PUBLIC', 'anon', 'service_role');
-- Esperado: 0 filas.

-- V7. Llamadas repetidas en la misma sesión: ejecutar la RPC dos veces
-- seguidas con el mismo cliente. La segunda llamada no debe fallar por
-- colisión de tablas temporales (DROP IF EXISTS + pg_temp calificado).
