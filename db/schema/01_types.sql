-- ============================================================================
-- 01_types.sql
-- Enum-типы схемы grizhelyuk_food (BR-11.5).
-- ============================================================================

SET search_path TO grizhelyuk_food, exts;

-- BR-4.3. Статус ресторана
CREATE TYPE restaurant_status AS ENUM (
    'активен',
    'неактивен'
);

-- BR-5.5. Статус блюда
CREATE TYPE product_status AS ENUM (
    'доступно',
    'нет_в_наличии',
    'архив'
);

-- BR-6.2. Статус курьера
CREATE TYPE courier_status AS ENUM (
    'свободен',
    'занят',
    'на_доставке',
    'уволен'
);

-- BR-7.7. Статус заказа
CREATE TYPE order_status AS ENUM (
    'создан',
    'готовится',
    'в_доставке',
    'доставлен',
    'отменён'
);

-- BR-7.9. Агрегированный статус оплаты заказа (вычисляется по payment, BR-8.7)
CREATE TYPE order_pay_status AS ENUM (
    'ожидает',
    'оплачен',
    'ошибка'
);

-- BR-8.2. Тип оплаты — относится к попытке оплаты, а не к заказу (BR-8.6)
CREATE TYPE payment_type AS ENUM (
    'карта',
    'наличные',
    'безнал'
);

-- BR-8.2. Статус попытки оплаты
CREATE TYPE payment_status AS ENUM (
    'успех',
    'ошибка',
    'в_обработке'
);

-- BR-9.1. Тип сущности, на которую оставлен отзыв
CREATE TYPE review_entity_type AS ENUM (
    'блюдо',
    'ресторан',
    'заказ'
);
