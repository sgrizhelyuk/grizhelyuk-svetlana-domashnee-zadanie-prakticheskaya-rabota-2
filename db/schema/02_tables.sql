-- 02_tables.sql
-- В комментариях указано, какое бизнес-правило (BR-N.M) учтено.
-- Порядок создания — от справочников к зависимым таблицам (из-за FK).

SET search_path TO grizhelyuk_food, exts;

-- 1. client — клиент сервиса
-- BR-2.1: регистрация по логину, паролю и телефону.
-- BR-2.6: ФИО клиента не хранится — идентификация по логину и телефону.

CREATE TABLE client (
    client_id     uuid         NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1 Все ID — UUID
    login         varchar(50)  NOT NULL,                                 -- BR-2.1 Клиент регистрируется по логину, паролю и номеру телефона
    password      char(32)     NOT NULL,                                 -- BR-2.3 (MD5-хэш)
    phone_number  char(12)     NOT NULL,                                 -- BR-2.1

    CONSTRAINT client_pkey        PRIMARY KEY (client_id),
    CONSTRAINT client_login_uk    UNIQUE (login),                        -- BR-2.2 Логин уникален
    CONSTRAINT client_phone_uk    UNIQUE (phone_number),                 -- BR-2.2 Телефон уникален
    CONSTRAINT client_login_nn    CHECK (login <> ''),                   -- BR-11.3 Логин не может быть пустым
    CONSTRAINT client_password_md5 CHECK (password ~ '^[0-9a-f]{32}$'),  -- BR-2.3 Валидация пароля
    CONSTRAINT client_phone_fmt   CHECK (phone_number ~ '^\+7[0-9]{10}$')-- BR-2.1, BR-11.6 Валидация номера телефона
);

-- 2. address — физический адрес
-- BR-3.1: улица, номер дома, квартира/офис.
-- BR-3.2: квартира/офис необязательна.

CREATE TABLE address (
    address_id        uuid         NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    street            varchar(100) NOT NULL,                                 -- BR-3.1 Адрес описывается улицей, номером дома и квартирой/офисом
    house_number      varchar(20)  NOT NULL,                                 -- BR-3.1
    apartment_office  varchar(20)  NULL,                                     -- BR-3.2 Квартира/офис — необязательна

    CONSTRAINT address_pkey       PRIMARY KEY (address_id),
    CONSTRAINT address_street_nn  CHECK (street <> ''),                      -- BR-11.3 Улица не может быть пустой строкой
    CONSTRAINT address_house_nn   CHECK (house_number <> '')                 -- BR-11.3 Номер дома не может быть пустой строкой
);

-- 3. client_address — M:N «у клиента несколько адресов»
-- BR-2.4: у клиента может быть несколько адресов, адрес может быть у разных клиентов.
-- BR-2.5: один и тот же адрес нельзя привязать к одному клиенту дважды (PK).
-- BR-3.5: адрес не удаляется — удаление клиента не каскадируется в address.

CREATE TABLE client_address (
    client_id   uuid NOT NULL,
    address_id  uuid NOT NULL,

    CONSTRAINT client_address_pkey PRIMARY KEY (client_id, address_id),   -- BR-2.5
    CONSTRAINT client_address_client_fk
        FOREIGN KEY (client_id) REFERENCES client (client_id)
        ON DELETE CASCADE,                                       -- BR-3.5: удаляется только привязка, адрес остаётся
    CONSTRAINT client_address_address_fk
        FOREIGN KEY (address_id) REFERENCES address (address_id)
        ON DELETE RESTRICT                                       -- BR-3.5: адрес не удаляется, пока на него ссылаются
);

-- 4. restaurant — ресторан-партнёр
-- BR-4.1: название, описание, реквизиты, рейтинг, статус.
-- BR-3.3: у ресторана ровно один адрес; два ресторана не делят адрес (UNIQUE).
-- BR-4.2: рейтинг 0..5. BR-4.4: work_end > work_start.
-- BR-9.7: рейтинг = NULL, пока нет отзывов.

CREATE TABLE restaurant (
    restaurant_id   uuid             NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    restaurant_name varchar(100)     NOT NULL,                                 -- BR-4.1
    address_id      uuid             NOT NULL,                                 -- BR-3.3
    description     text             NOT NULL,                                 -- BR-4.1
    work_start      time             NOT NULL,                                 -- BR-4.4
    work_end        time             NOT NULL,                                 -- BR-4.4
    company_details text             NOT NULL,                                 -- BR-4.5 Реквизиты — поле с юридической информацией (ИНН, ОГРН, расчётный счёт)
    rating          numeric(3,2)     NULL,                                     -- BR-9.7 (NULL без отзывов)
    status          restaurant_status NOT NULL DEFAULT 'активен',              -- BR-4.3

    CONSTRAINT restaurant_pkey        PRIMARY KEY (restaurant_id),
    CONSTRAINT restaurant_address_uk  UNIQUE (address_id),                     -- BR-3.3, BR-3.4
    CONSTRAINT restaurant_address_fk
        FOREIGN KEY (address_id) REFERENCES address (address_id)
        ON DELETE RESTRICT,                                                    -- BR-3.5
    CONSTRAINT restaurant_rating_chk  CHECK (rating BETWEEN 0 AND 5),          -- BR-4.2
    CONSTRAINT restaurant_hours_chk   CHECK (work_end > work_start),           -- BR-4.4 Время закрытия позже времени открытия
    CONSTRAINT restaurant_name_nn     CHECK (restaurant_name <> '')            -- BR-11.3
);

-- 5. courier — курьер сервиса
-- BR-6.1: ФИО, телефон, статус, даты найма/увольнения, коэффициент.
-- BR-6.2: статус. BR-6.3: уволенный обязан иметь dismissal_date.
-- BR-6.4: коэффициент 0.1..0.5. BR-6.5: изначальный коэффициент 0.1.

CREATE TABLE courier (
    courier_id     uuid           NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    fio            varchar(150)   NOT NULL,                                 -- BR-6.1
    phone_number   char(12)       NOT NULL,                                 -- BR-6.1
    status         courier_status  NOT NULL DEFAULT 'свободен',              -- BR-6.2 Статус курьера - по умолчанию определено как "свободен"
    hire_date      date           NOT NULL,                                 -- BR-6.1
    dismissal_date date           NULL,                                     -- BR-6.3 Работающий курьер не обязан иметь дату увольнения
    coefficient    numeric(2,1)   NOT NULL DEFAULT 0.1,                     -- BR-6.4, BR-6.5 Изначальный коэффициент нового курьера — 0.1

    CONSTRAINT courier_pkey          PRIMARY KEY (courier_id),
    CONSTRAINT courier_fio_nn        CHECK (fio <> ''),                      -- BR-11.3
    CONSTRAINT courier_phone_fmt     CHECK (phone_number ~ '^\+7[0-9]{10}$'), -- BR-6.1, BR-11.6 Валидация телефонного номера
    CONSTRAINT courier_coefficient_chk CHECK (coefficient BETWEEN 0.1 AND 0.5), -- BR-6.4 Коэффициент курьера — число от 0.1 до 0.5 включительно
    CONSTRAINT courier_dismissed_chk
        CHECK (status <> 'уволен' OR dismissal_date IS NOT NULL),            -- BR-6.3 Если курьер уволен, то обязательна дата увольнения
    CONSTRAINT courier_dates_chk
        CHECK (dismissal_date IS NULL OR dismissal_date >= hire_date)        -- BR-6.3 (логика дат)
);

-- 6. courier_pay — ежемесячная выплата курьеру
-- BR-10.1: зарплата раз в месяц. BR-10.3: одна запись на курьера в месяц (PK).
-- BR-10.4: сумма неотрицательна.
-- PK (year, month, courier_id) также обеспечивает идемпотентность courier_salary
-- (ON CONFLICT DO UPDATE), FOOD-107.

CREATE TABLE courier_pay (
    year             integer        NOT NULL,
    month            integer        NOT NULL,
    courier_id       uuid           NOT NULL,
    amount           numeric(12,2)  NOT NULL,                                -- BR-10.2
    coefficient_used numeric(2,1)   NOT NULL,                                -- BR-10.2

    CONSTRAINT courier_pay_pkey PRIMARY KEY (year, month, courier_id),       -- BR-10.3 В `courier_pay` за один месяц у одного курьера — ровно одна запись
    CONSTRAINT courier_pay_courier_fk
        FOREIGN KEY (courier_id) REFERENCES courier (courier_id)
        ON DELETE RESTRICT,
    CONSTRAINT courier_pay_amount_chk CHECK (amount >= 0),                   -- BR-10.4 Сумма зарплаты неотрицательна
    CONSTRAINT courier_pay_coef_chk
        CHECK (coefficient_used BETWEEN 0.1 AND 0.5),                        -- BR-6.4, BR-10.2
    CONSTRAINT courier_pay_month_chk CHECK (month BETWEEN 1 AND 12),         -- номер месяца
    CONSTRAINT courier_pay_year_chk  CHECK (year BETWEEN 1000 AND 9999)      -- четырёхзначный год
);

-- 7. product_category — справочник категорий блюд
-- BR-5.7: идентификатор и название; категорий может быть сколько угодно.

CREATE TABLE product_category (
    product_category_id   uuid        NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    product_category_name varchar(50) NOT NULL,                                 -- BR-5.7

    CONSTRAINT product_category_pkey  PRIMARY KEY (product_category_id),
    CONSTRAINT product_category_name_nn CHECK (product_category_name <> ''),    -- BR-11.3 Название категории блюда - не пустое
    CONSTRAINT product_category_name_uk UNIQUE (product_category_name)          -- Решение - не плодить сущности с одинаковым смыслом
);

-- 8. product — блюдо (меню)
-- BR-5.1: ровно один ресторан и ровно одна категория.
-- BR-5.3: цена неотрицательна. BR-5.4: рейтинг 0..5. BR-5.5: статус.
-- BR-5.6: фотография необязательна.
-- UNIQUE (product_id, restaurant_id) — техническая опора для составного FK
-- из order_structure (BR-7.3: блюда только из ресторана заказа).

CREATE TABLE product (
    product_id          uuid          NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    product_name        varchar(100)  NOT NULL,                                 -- BR-5.2
    product_category_id uuid          NOT NULL,                                 -- BR-5.1
    price               numeric(12,2) NOT NULL,                                 -- BR-5.2
    restaurant_id       uuid          NOT NULL,                                 -- BR-5.1
    photo_url           text          NULL,                                     -- BR-5.6
    rating              numeric(3,2)  NULL,                                     -- BR-5.4, BR-9.7
    status              product_status NOT NULL DEFAULT 'доступно',             -- BR-5.5
    description         text          NOT NULL,                                 -- BR-5.2

    CONSTRAINT product_pkey            PRIMARY KEY (product_id),
    CONSTRAINT product_category_fk
        FOREIGN KEY (product_category_id) REFERENCES product_category (product_category_id)
        ON DELETE RESTRICT,                                                     -- BR-5.1
    CONSTRAINT product_restaurant_fk
        FOREIGN KEY (restaurant_id) REFERENCES restaurant (restaurant_id)
        ON DELETE RESTRICT,                                                     -- BR-5.1
    CONSTRAINT product_price_chk       CHECK (price >= 0),                      -- BR-5.3
    CONSTRAINT product_rating_chk      CHECK (rating BETWEEN 0 AND 5),          -- BR-5.4
    CONSTRAINT product_name_nn         CHECK (product_name <> ''),              -- BR-11.3
    CONSTRAINT product_restaurant_uk   UNIQUE (product_id, restaurant_id)       -- опора для BR-7.3
);

-- 9. "order" — заказ
-- Имя в кавычках: order — зарезервированное слово (BR-13.1); контракт tests.md.
--
-- BR-1.3: только доставка → courier_id обязателен.
-- BR-7.1, BR-7.2: клиент обязательно. BR-7.5: курьер.
-- BR-7.4: адрес доставки — один из адресов клиента (составной FK).
-- BR-7.10: commission = 10% (BR-1.4), total = amount + commission — GENERATED.
-- BR-1.8/BR-7.11: total_amount >= 1000.
-- BR-7.12/BR-7.13: delivery_timestamp заполняется при доставке, не раньше создания.
-- BR-7.7/BR-7.9: статус заказа и агрегированный статус оплаты.
-- UNIQUE (order_id, restaurant_id) — опора для составного FK из order_structure (BR-7.3).

CREATE TABLE "order" (
    order_id           uuid             NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    courier_id         uuid             NOT NULL,                                 -- BR-7.5, BR-1.3
    client_id          uuid             NOT NULL,                                 -- BR-7.2
    address_id         uuid             NOT NULL,                                 -- BR-7.4
    restaurant_id      uuid             NOT NULL,                                 -- BR-7.2
    order_timestamp    timestamp        NOT NULL DEFAULT localtimestamp,          -- BR-7.1, BR-7.12
    delivery_timestamp timestamp        NULL,                                     -- BR-7.12
    order_amount       numeric(12,2)    NOT NULL,                                 -- BR-7.10 (без комиссии)
    commission         numeric(12,2)    GENERATED ALWAYS AS
                           (round(order_amount * 0.10, 2)) STORED NOT NULL,     -- BR-1.4, BR-7.10
    total_amount       numeric(12,2)    GENERATED ALWAYS AS
                           (order_amount + round(order_amount * 0.10, 2)) STORED NOT NULL, -- BR-7.10
    status             order_status     NOT NULL DEFAULT 'создан',                -- BR-7.7
    pay_status         order_pay_status NOT NULL DEFAULT 'ожидает',               -- BR-7.8, BR-7.9
    description        text             NULL,

    CONSTRAINT order_pkey             PRIMARY KEY (order_id),
    CONSTRAINT order_courier_fk
        FOREIGN KEY (courier_id) REFERENCES courier (courier_id)
        ON DELETE RESTRICT,                                                       -- BR-7.5
    CONSTRAINT order_client_fk
        FOREIGN KEY (client_id) REFERENCES client (client_id)
        ON DELETE RESTRICT,                                                       -- BR-7.2, BR-3.5 (история заказов)
    CONSTRAINT order_restaurant_fk
        FOREIGN KEY (restaurant_id) REFERENCES restaurant (restaurant_id)
        ON DELETE RESTRICT,                                                       -- BR-7.2, BR-3.5 (история заказов)
    -- адрес доставки обязан быть адресом этого клиента (BR-7.4)
    CONSTRAINT order_client_address_fk
        FOREIGN KEY (client_id, address_id)
        REFERENCES client_address (client_id, address_id)
        ON DELETE RESTRICT,
    CONSTRAINT order_amount_chk      CHECK (order_amount > 0),
    CONSTRAINT order_total_min_chk   CHECK (total_amount >= 1000),                 -- BR-1.8, BR-7.11
    CONSTRAINT order_delivery_chk
        CHECK (delivery_timestamp IS NULL OR delivery_timestamp >= order_timestamp), -- BR-7.13
    CONSTRAINT order_delivered_time_chk
        CHECK (status <> 'доставлен' OR delivery_timestamp IS NOT NULL),             -- BR-7.12
    CONSTRAINT order_restaurant_uk   UNIQUE (order_id, restaurant_id)              -- опора для BR-7.3
);

-- 10. order_structure — позиция заказа (блюдо + количество)
-- BR-7.14: заказ содержит одну или несколько позиций.
-- BR-7.15: количество положительное, может быть дробным.
-- BR-7.16: одно блюдо в заказе не повторяется (PK).
--
-- Блюда только из ресторана заказа (BR-7.3) обеспечено составными FK:
--   (order_id, restaurant_id)  → "order"   — ресторан заказа
--   (product_id, restaurant_id) → product  — ресторан блюда
-- restaurant_id продублирован осознанно: это денормализация ради целостности.

CREATE TABLE order_structure (
    order_id      uuid          NOT NULL,
    product_id    uuid          NOT NULL,
    restaurant_id uuid          NOT NULL,                                     -- BR-7.3 (денормализация) Все блюда в заказе — из того ресторана, который указан в заказе
    quantity      numeric(10,3) NOT NULL,                                     -- BR-7.15

    CONSTRAINT order_structure_pkey PRIMARY KEY (order_id, product_id),       -- BR-7.16
    CONSTRAINT order_structure_order_fk
        FOREIGN KEY (order_id, restaurant_id)
        REFERENCES "order" (order_id, restaurant_id)
        ON DELETE CASCADE,                                                     -- позиции — часть заказа
    CONSTRAINT order_structure_product_fk
        FOREIGN KEY (product_id, restaurant_id)
        REFERENCES product (product_id, restaurant_id)
        ON DELETE RESTRICT,                                                    -- BR-7.3
    CONSTRAINT order_structure_qty_chk CHECK (quantity > 0)                    -- BR-7.15
);

-- 11. payment — попытка оплаты заказа
-- BR-8.2: тип, сумма, идентификатор транзакции, дата/время, статус.
-- BR-8.6: тип оплаты относится к попытке, а не к заказу.
-- BR-8.3: идентификатор транзакции внешний и уникален.
-- BR-8.4: сумма = total_amount заказа — правило данных (генератор/приложение).
-- BR-8.1: не более одной успешной попытки — частичный UNIQUE-индекс;
--         «ровно одна при наличии» — правило данных.

CREATE TABLE payment (
    payment_id            uuid           NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    order_id              uuid           NOT NULL,                                  -- BR-8.1
    payment_type          payment_type   NOT NULL,                                  -- BR-8.2, BR-8.6
    amount                numeric(12,2)  NOT NULL,                                  -- BR-8.2
    transaction_id        uuid           NOT NULL,                                  -- BR-8.3, BR-11.1
    transaction_timestamp timestamp      NOT NULL DEFAULT localtimestamp,           -- BR-8.2
    status                payment_status NOT NULL DEFAULT 'в_обработке',            -- BR-8.2

    CONSTRAINT payment_pkey          PRIMARY KEY (payment_id),
    CONSTRAINT payment_order_fk
        FOREIGN KEY (order_id) REFERENCES "order" (order_id)
        ON DELETE RESTRICT,                                                         -- история платежей
    CONSTRAINT payment_transaction_uk UNIQUE (transaction_id),                      -- BR-8.3
    CONSTRAINT payment_amount_chk     CHECK (amount > 0)                            -- BR-8.2
);

-- BR-8.1: успешная попытка у заказа может быть только одна.
CREATE UNIQUE INDEX payment_one_success_uk
    ON payment (order_id)
    WHERE status = 'успех';

-- 12. review — отзыв клиента
-- BR-9.1: отзыв на блюдо, ресторан или заказ (enum entity_type).
-- BR-9.2: отзыв связан с заказом клиента.
-- BR-9.3: текст, фото (необязательно), рейтинг, дата.
-- BR-9.4: рейтинг отзыва 1..5.
-- BR-9.5: не более одного отзыва на объект в рамках заказа (UNIQUE).
-- BR-9.6/BR-9.7: агрегаты product.rating / restaurant.rating поддерживает
--                триггер rating_change (04_triggers.sql), у заказа агрегата нет.
--
-- entity_id не имеет FK: полиморфная ссылка на product / restaurant / "order".
-- Валидность entity_id проверяется триггером/логикой, см. constraints.md.

CREATE TABLE review (
    review_id        uuid               NOT NULL DEFAULT exts.uuid_generate_v4(), -- BR-11.1
    client_id        uuid               NOT NULL,                                 -- BR-9.2
    order_id         uuid               NOT NULL,                                 -- BR-9.2
    review_timestamp timestamp          NOT NULL DEFAULT localtimestamp,          -- BR-9.3
    entity_id        uuid               NOT NULL,                                 -- BR-9.1
    entity_type      review_entity_type NOT NULL,                                 -- BR-9.1
    description      text               NOT NULL,                                 -- BR-9.3
    photo_url        text               NULL,                                     -- BR-9.3
    rating           numeric(2,1)       NOT NULL,                                 -- BR-9.3, BR-9.4

    CONSTRAINT review_pkey     PRIMARY KEY (review_id),
    CONSTRAINT review_client_fk
        FOREIGN KEY (client_id) REFERENCES client (client_id)
        ON DELETE RESTRICT,                                                       -- BR-9.2
    CONSTRAINT review_order_fk
        FOREIGN KEY (order_id) REFERENCES "order" (order_id)
        ON DELETE RESTRICT,                                                       -- BR-9.2
    CONSTRAINT review_rating_chk CHECK (rating BETWEEN 1 AND 5),                  -- BR-9.4
    CONSTRAINT review_object_uk  UNIQUE (order_id, entity_type, entity_id),       -- BR-9.5
    -- Для отзыва на заказ объект — сам заказ: entity_id = order_id.
    -- Закрывает обход BR-9.5 (иначе «отзывы на заказ» можно плодить,
    -- подставляя произвольный entity_id) и фиксирует смысл BR-9.1
    -- (entity_id — идентификатор объекта указанного типа).
    CONSTRAINT review_order_entity_chk
        CHECK (entity_type <> 'заказ' OR entity_id = order_id)                    -- BR-9.1, BR-9.5
);
