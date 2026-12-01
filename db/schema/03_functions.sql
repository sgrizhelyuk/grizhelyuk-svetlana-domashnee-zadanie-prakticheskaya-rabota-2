-- 03_functions.sql
-- Процедуры и функции схемы grizhelyuk_food (FOOD-102..FOOD-108).
-- Все объекты создаются с явным search_path, чтобы работать под любой ролью.

SET search_path TO grizhelyuk_food, exts;

-- FOOD-104. add_product — добавление блюда
-- BR-5.1: ресторан и категория должны существовать.
-- BR-5.3: цена неотрицательна (проверяется и здесь, и CHECK-ом).

CREATE OR REPLACE PROCEDURE add_product(
    p_restaurant_id       uuid,
    p_product_category_id uuid,
    p_name                varchar,
    p_price               numeric,
    p_rating              numeric,
    p_status              product_status,
    p_description         text,
    p_photo_url           text DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path = grizhelyuk_food, exts
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM restaurant WHERE restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'add_product: ресторан % не существует', p_restaurant_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM product_category
                   WHERE product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'add_product: категория % не существует', p_product_category_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'add_product: цена должна быть неотрицательной (передано %)', p_price
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_name IS NULL OR p_name = '' THEN
        RAISE EXCEPTION 'add_product: название блюда не может быть пустым'
            USING ERRCODE = 'check_violation';
    END IF;

    INSERT INTO product (product_name, product_category_id, price, restaurant_id,
                         photo_url, rating, status, description)
    VALUES (p_name, p_product_category_id, p_price, p_restaurant_id,
            p_photo_url, p_rating, p_status, p_description);
END;
$$;

-- FOOD-103. erase_test_data — полная очистка данных
-- Порядок удаления — от зависимых таблиц к родительским (иначе FK).
-- Типы, функции, представления и триггеры не затрагиваются.
-- Повторный вызов не падает.

CREATE OR REPLACE PROCEDURE erase_test_data()
LANGUAGE plpgsql
SET search_path = grizhelyuk_food, exts
AS $$
BEGIN
    DELETE FROM review;
    DELETE FROM payment;
    DELETE FROM order_structure;
    DELETE FROM "order";
    DELETE FROM courier_pay;
    DELETE FROM product;
    DELETE FROM restaurant;
    DELETE FROM client_address;
    DELETE FROM client;
    DELETE FROM address;
    DELETE FROM product_category;
    DELETE FROM courier;
END;
$$;

-- FOOD-102. insert_test_data — генератор тестовых данных
-- BR-11.7: value*1 — client, courier, product_category, restaurant;
--          value*5 — address, product, order, review, payment;
--          из value*5 адресов value — под рестораны, value*4 — под клиентов.
-- BR-10.7: история courier_pay за последние 6 месяцев, согласованная с BR-10.2.
-- BR-6.6: минимум один активный курьер.
-- Процедура не вызывает других процедур/функций схемы (samples §10).
-- Может вызываться многократно: имена и телефоны строятся от текущего count(*).

CREATE OR REPLACE PROCEDURE insert_test_data(value int)
LANGUAGE plpgsql
SET search_path = grizhelyuk_food, exts
AS $$
DECLARE
    v_base_cat      int;
    v_base_addr     int;
    v_base_rest     int;
    v_base_client   int;
    v_base_courier  int;
    v_base_prod     int;

    v_cat_ids       uuid[] := '{}';
    v_addr_ids      uuid[] := '{}';
    v_rest_ids      uuid[] := '{}';
    v_client_ids    uuid[] := '{}';
    v_courier_ids   uuid[] := '{}';
    v_prod_ids      uuid[] := '{}';
    v_order_ids     uuid[] := '{}';
    v_order_rest    uuid[] := '{}';
    v_order_client  uuid[] := '{}';
    v_order_ts      timestamp[] := '{}';

    v_id            uuid;
    v_i             int;
    v_j             int;
    v_k             int;
    v_n             int;
    v_rnd           numeric;

    v_hire          date;
    v_dismiss       date;
    v_status        courier_status;
    v_statuses      courier_status[];
    v_pay_types     payment_type[];
    v_order_status  order_status;
    v_ts            timestamp;
    v_amount        numeric(12,2);
    v_total         numeric(12,2);
    v_rest          uuid;
    v_client        uuid;
    v_addr          uuid;
    v_courier       uuid;

    v_month         timestamp;
    v_cnt           int;
    v_sum           numeric(14,2);
    v_coeff         numeric(2,1);

    v_products      uuid[];
    v_etype         review_entity_type;
    v_eid           uuid;
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'insert_test_data: параметр value должен быть >= 1 (передано %)', value;
    END IF;

    -- 1. Справочники без FK: product_category, courier

    v_base_cat := (SELECT count(*) FROM product_category);
    FOR v_i IN 1..value LOOP
        INSERT INTO product_category (product_category_name)
        VALUES ('Категория ' || (v_base_cat + v_i))
        RETURNING product_category_id INTO v_id;
        v_cat_ids := v_cat_ids || v_id;
    END LOOP;

    v_base_courier := (SELECT count(*) FROM courier);
    -- Активные статусы получаем из enum_range(), исключая 'уволен' (BR-6.2, FOOD-102).
    v_statuses := ARRAY(
        SELECT s FROM unnest(enum_range(NULL::courier_status)) AS s
        WHERE s <> 'уволен'
    );
    FOR v_i IN 1..value LOOP
        -- Каждый четвёртый курьер (начиная с 4-го) — уволенный, но не все:
        -- при value <= 3 все остаются активными (BR-6.6).
        IF value > 3 AND v_i % 4 = 0 THEN
            -- Найм и увольнение — в пределах последних 180 дней (AC FOOD-102)
            v_hire := current_date - (1 + floor(random() * 170)::int);
            v_dismiss := v_hire + floor(random() * (current_date - v_hire + 1))::int;
            INSERT INTO courier (fio, phone_number, status, hire_date, dismissal_date, coefficient)
            VALUES ('Курьер ' || (v_base_courier + v_i),
                    '+7' || lpad((v_base_courier + v_i)::text, 10, '0'),
                    'уволен',
                    v_hire,
                    v_dismiss,
                    0.1)
            RETURNING courier_id INTO v_id;
        ELSE
            v_status := v_statuses[1 + floor(random() * cardinality(v_statuses))::int];
            INSERT INTO courier (fio, phone_number, status, hire_date, dismissal_date, coefficient)
            VALUES ('Курьер ' || (v_base_courier + v_i),
                    '+7' || lpad((v_base_courier + v_i)::text, 10, '0'),
                    v_status,
                    current_date - (1 + floor(random() * 170)::int),
                    NULL,
                    0.1)
            RETURNING courier_id INTO v_id;
        END IF;
        v_courier_ids := v_courier_ids || v_id;
    END LOOP;

    -- 2. address: value*5, первые value — ресторанные, остальные клиентские

    v_base_addr := (SELECT count(*) FROM address);
    FOR v_i IN 1..value * 5 LOOP
        INSERT INTO address (street, house_number, apartment_office)
        VALUES ('Улица ' || (v_base_addr + v_i),
                ((v_base_addr + v_i) % 250 + 1)::text,
                CASE WHEN v_i <= value THEN NULL
                     ELSE ((v_base_addr + v_i) % 120 + 1)::text END)
        RETURNING address_id INTO v_id;
        v_addr_ids := v_addr_ids || v_id;
    END LOOP;

    -- 3. restaurant: value, каждому свой адрес (BR-3.3)

    v_base_rest := (SELECT count(*) FROM restaurant);
    FOR v_i IN 1..value LOOP
        INSERT INTO restaurant (restaurant_name, address_id, description,
                                work_start, work_end, company_details)
        VALUES ('Ресторан ' || (v_base_rest + v_i),
                v_addr_ids[v_i],
                'Описание ресторана ' || (v_base_rest + v_i),
                '09:00', '23:00',
                'ИНН ' || lpad((v_base_rest + v_i)::text, 10, '0'))
        RETURNING restaurant_id INTO v_id;
        v_rest_ids := v_rest_ids || v_id;
    END LOOP;

    -- 4. client: value (логин и телефон уникальны, BR-2.2)

    v_base_client := (SELECT count(*) FROM client);
    FOR v_i IN 1..value LOOP
        INSERT INTO client (login, password, phone_number)
        VALUES ('client_' || (v_base_client + v_i),
                md5(random()::text),
                '+7' || lpad((v_base_client + v_i)::text, 10, '0'))
        RETURNING client_id INTO v_id;
        v_client_ids := v_client_ids || v_id;
    END LOOP;

    -- 5. client_address: value*4 адресов на value клиентов (по 4 каждому)

    FOR v_i IN 1..value LOOP
        FOR v_k IN 1..4 LOOP
            INSERT INTO client_address (client_id, address_id)
            VALUES (v_client_ids[v_i],
                    v_addr_ids[value + (v_i - 1) * 4 + v_k]);
        END LOOP;
    END LOOP;

    -- 6. product: value*5, по 5 на ресторан, рейтинг NULL до отзывов (BR-9.7)

    v_base_prod := (SELECT count(*) FROM product);
    FOR v_i IN 1..value * 5 LOOP
        INSERT INTO product (product_name, product_category_id, price, restaurant_id,
                             photo_url, rating, status, description)
        VALUES ('Блюдо ' || (v_base_prod + v_i),
                v_cat_ids[1 + floor(random() * value)::int],
                round((100 + random() * 900)::numeric, 2),
                v_rest_ids[((v_i - 1) % value) + 1],
                NULL, NULL, 'доступно',
                'Описание блюда ' || (v_base_prod + v_i))
        RETURNING product_id INTO v_id;
        v_prod_ids := v_prod_ids || v_id;
    END LOOP;

    -- 7. order: value*5; адрес — из адресов клиента (BR-7.4);
    --    даты в пределах последних 180 дней

    FOR v_i IN 1..value * 5 LOOP
        v_rest   := v_rest_ids[1 + floor(random() * value)::int];
        v_client := v_client_ids[1 + floor(random() * value)::int];
        v_courier := v_courier_ids[1 + floor(random() * value)::int];

        -- адрес клиента: блок из 4 адресов на клиента
        v_j := 1 + floor(random() * 4)::int;
        v_addr := v_addr_ids[
            value
            + (array_position(v_client_ids, v_client) - 1) * 4
            + v_j
        ];

        v_ts := localtimestamp
                - (random() * 175)::int * interval '1 day'
                - (random() * 24)::int * interval '1 hour';

        v_rnd := random();
        IF v_rnd < 0.75 THEN
            v_order_status := 'доставлен';
        ELSIF v_rnd < 0.85 THEN
            v_order_status := 'в_доставке';
        ELSIF v_rnd < 0.93 THEN
            v_order_status := 'готовится';
        ELSIF v_rnd < 0.97 THEN
            v_order_status := 'создан';
        ELSE
            v_order_status := 'отменён';
        END IF;

        v_amount := round((1000 + random() * 4000)::numeric, 2);

        INSERT INTO "order" (courier_id, client_id, address_id, restaurant_id,
                             order_timestamp, delivery_timestamp, order_amount,
                             status, pay_status, description)
        VALUES (v_courier, v_client, v_addr, v_rest,
                v_ts,
                CASE WHEN v_order_status = 'доставлен'
                     THEN v_ts + interval '45 minutes' END,
                v_amount,
                v_order_status,
                -- Для каждого заказа ниже создаётся успешная попытка оплаты,
                -- поэтому агрегированный статус по BR-8.7 — всегда 'оплачен'.
                'оплачен'::order_pay_status,
                NULL)
        RETURNING order_id INTO v_id;

        v_order_ids    := v_order_ids || v_id;
        v_order_rest   := v_order_rest || v_rest;
        v_order_client := v_order_client || v_client;
        v_order_ts     := v_order_ts || v_ts;
    END LOOP;

    -- 8. order_structure: 1..3 уникальных блюда ресторана заказа (BR-7.3, 7.16)

    FOR v_i IN 1..value * 5 LOOP
        SELECT array_agg(product_id ORDER BY random())
        INTO v_products
        FROM product
        WHERE restaurant_id = v_order_rest[v_i];

        v_n := 1 + floor(random() * 3)::int;
        IF v_n > coalesce(array_length(v_products, 1), 0) THEN
            v_n := coalesce(array_length(v_products, 1), 0);
        END IF;

        FOR v_k IN 1..v_n LOOP
            INSERT INTO order_structure (order_id, product_id, restaurant_id, quantity)
            VALUES (v_order_ids[v_i], v_products[v_k], v_order_rest[v_i],
                    round((0.5 + random() * 2.5)::numeric, 3));
        END LOOP;
    END LOOP;

    -- 9. payment: одна успешная попытка на заказ (BR-8.1, BR-8.4)

    FOR v_i IN 1..value * 5 LOOP
        SELECT total_amount INTO v_total
        FROM "order" WHERE order_id = v_order_ids[v_i];

        INSERT INTO payment (order_id, payment_type, amount, transaction_id,
                             transaction_timestamp, status)
        VALUES (v_order_ids[v_i],
                (enum_range(NULL::payment_type))[
                    1 + floor(random() * cardinality(enum_range(NULL::payment_type)))::int],
                v_total,
                exts.uuid_generate_v4(),
                v_order_ts[v_i] + interval '2 minutes',
                'успех');
    END LOOP;

    -- 10. review: value*5, по одному на заказ; объект — заказ / ресторан / блюдо
    --     (BR-9.1..9.5). Рейтинги product/restaurant обновляет триггер.

    FOR v_i IN 1..value * 5 LOOP
        v_client := v_order_client[v_i];
        v_rest   := v_order_rest[v_i];

        CASE v_i % 3
            WHEN 0 THEN
                v_etype := 'заказ';
                v_eid   := v_order_ids[v_i];
            WHEN 1 THEN
                v_etype := 'ресторан';
                v_eid   := v_rest;
            ELSE
                v_etype := 'блюдо';
                SELECT product_id INTO v_eid
                FROM order_structure
                WHERE order_id = v_order_ids[v_i]
                ORDER BY product_id
                LIMIT 1;
        END CASE;

        INSERT INTO review (client_id, order_id, entity_id, entity_type,
                            description, photo_url, rating, review_timestamp)
        VALUES (v_client, v_order_ids[v_i], v_eid, v_etype,
                'Отзыв ' || v_i, NULL,
                (1 + floor(random() * 5))::numeric(2,1),
                v_order_ts[v_i] + interval '1 day');
    END LOOP;

    -- 11. courier_pay: последние 6 месяцев (BR-10.2, BR-10.7)
    --     amount = коэффициент × сумма комиссий доставленных заказов месяца

    v_month := date_trunc('month', current_date) - interval '5 months';
    WHILE v_month <= date_trunc('month', current_date) LOOP
        FOREACH v_courier IN ARRAY v_courier_ids LOOP
            SELECT count(*), coalesce(sum(o.commission), 0)
            INTO v_cnt, v_sum
            FROM "order" o
            WHERE o.courier_id = v_courier
              AND o.status = 'доставлен'
              AND date_trunc('month', o.order_timestamp) = v_month;

            v_coeff := CASE
                WHEN v_cnt <= 150 THEN 0.1
                WHEN v_cnt <= 250 THEN 0.2
                WHEN v_cnt <= 500 THEN 0.3
                ELSE 0.5
            END;

            INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
            VALUES (extract(year  FROM v_month)::int,
                    extract(month FROM v_month)::int,
                    v_courier,
                    round(v_sum * v_coeff, 2),
                    v_coeff)
            ON CONFLICT (year, month, courier_id) DO UPDATE
                SET amount = excluded.amount,
                    coefficient_used = excluded.coefficient_used;
        END LOOP;
        v_month := v_month + interval '1 month';
    END LOOP;

    -- 12. courier.coefficient — на следующий месяц по итогам текущего (BR-10.2)
    --     Уволенным коэффициент не обновляется (BR-10.6).

    UPDATE courier c
       SET coefficient = CASE
               WHEN s.cnt <= 150 THEN 0.1
               WHEN s.cnt <= 250 THEN 0.2
               WHEN s.cnt <= 500 THEN 0.3
               ELSE 0.5
           END
      FROM (
            SELECT c2.courier_id, count(o.order_id) AS cnt
            FROM courier c2
            LEFT JOIN "order" o
                   ON o.courier_id = c2.courier_id
                  AND o.status = 'доставлен'
                  AND date_trunc('month', o.order_timestamp) = date_trunc('month', current_date)
            GROUP BY c2.courier_id
      ) s
     WHERE s.courier_id = c.courier_id
       AND c.status <> 'уволен';
END;
$$;

-- FOOD-106. get_statistic — статистика по ресторанам
-- Контракт колонок: restaurant_name, best_product_name, total_amount,
-- avg_amount, best_user (BR-13.2).
-- BR-11.8: без LATERAL, без оконных функций, без повторных сканов таблиц.

CREATE OR REPLACE FUNCTION get_statistic()
RETURNS TABLE (
    restaurant_name   varchar,
    best_product_name varchar,
    total_amount      numeric,
    avg_amount        numeric,
    best_user         varchar
)
LANGUAGE sql
STABLE
SET search_path = grizhelyuk_food, exts
AS $$
    WITH order_agg AS (
        SELECT o.restaurant_id,
               sum(o.total_amount) AS total_amount,
               avg(o.total_amount) AS avg_amount
        FROM "order" o
        WHERE o.status = 'доставлен'
        GROUP BY o.restaurant_id
    ),
    product_agg AS (
        SELECT o.restaurant_id, p.product_id, p.product_name,
               sum(os.quantity) AS qty
        FROM "order" o
        JOIN order_structure os ON os.order_id = o.order_id
        JOIN product p           ON p.product_id = os.product_id
        WHERE o.status = 'доставлен'
        GROUP BY o.restaurant_id, p.product_id, p.product_name
    ),
    best_product AS (
        SELECT DISTINCT ON (pa.restaurant_id)
               pa.restaurant_id, pa.product_name
        FROM product_agg pa
        ORDER BY pa.restaurant_id, pa.qty DESC, random()
    ),
    client_agg AS (
        SELECT o.restaurant_id, c.client_id, c.login,
               count(*) AS orders_cnt
        FROM "order" o
        JOIN client c ON c.client_id = o.client_id
        WHERE o.status = 'доставлен'
        GROUP BY o.restaurant_id, c.client_id, c.login
    ),
    best_client AS (
        SELECT DISTINCT ON (ca.restaurant_id)
               ca.restaurant_id, ca.login
        FROM client_agg ca
        ORDER BY ca.restaurant_id, ca.orders_cnt DESC, random()
    )
    SELECT r.restaurant_name,
           bp.product_name,
           coalesce(oa.total_amount, 0),
           coalesce(oa.avg_amount, 0),
           bc.login
    FROM restaurant r
    LEFT JOIN order_agg    oa ON oa.restaurant_id = r.restaurant_id
    LEFT JOIN best_product bp ON bp.restaurant_id = r.restaurant_id
    LEFT JOIN best_client  bc ON bc.restaurant_id = r.restaurant_id
    ORDER BY r.restaurant_name;
$$;

-- FOOD-107. courier_salary — зарплата курьеров за текущий месяц
-- BR-10.2: зарплата = коэффициент × сумма комиссий доставленных заказов месяца;
--          новый коэффициент — по количеству доставок (0-150/151-250/251-500/500+).
-- BR-10.6: уволенные получают зарплату, но коэффициент не обновляется.
-- Повторный вызов обновляет запись месяца, а не создаёт дубликат (BR-10.3).

CREATE OR REPLACE PROCEDURE courier_salary()
LANGUAGE plpgsql
SET search_path = grizhelyuk_food, exts
AS $$
DECLARE
    v_year  int := extract(year  FROM current_date)::int;
    v_month int := extract(month FROM current_date)::int;
BEGIN
    -- Зарплата и применённый коэффициент (текущий коэффициент курьера)
    INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
    SELECT v_year,
           v_month,
           c.courier_id,
           round(coalesce(sum(o.commission), 0) * c.coefficient, 2),
           c.coefficient
    FROM courier c
    LEFT JOIN "order" o
           ON o.courier_id = c.courier_id
          AND o.status = 'доставлен'
          AND date_trunc('month', o.order_timestamp) = date_trunc('month', current_date)
    GROUP BY c.courier_id, c.coefficient
    ON CONFLICT (year, month, courier_id) DO UPDATE
        SET amount = excluded.amount,
            coefficient_used = excluded.coefficient_used;

    -- Новый коэффициент на следующий месяц — только работающим (BR-10.6)
    UPDATE courier c
       SET coefficient = CASE
               WHEN s.cnt <= 150 THEN 0.1
               WHEN s.cnt <= 250 THEN 0.2
               WHEN s.cnt <= 500 THEN 0.3
               ELSE 0.5
           END
      FROM (
            SELECT c2.courier_id, count(o.order_id) AS cnt
            FROM courier c2
            LEFT JOIN "order" o
                   ON o.courier_id = c2.courier_id
                  AND o.status = 'доставлен'
                  AND date_trunc('month', o.order_timestamp) = date_trunc('month', current_date)
            GROUP BY c2.courier_id
      ) s
     WHERE s.courier_id = c.courier_id
       AND c.status <> 'уволен';
END;
$$;
