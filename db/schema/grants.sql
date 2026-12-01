-- grants.sql
-- FOOD-109. Роль inspector: создание и выдача прав.
-- Пароль по требованиям задания: NetoSQL2025.
-- Скрипт идемпотентен: повторный запуск не падает.

SET search_path TO grizhelyuk_food, exts;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'inspector') THEN
        CREATE ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    ELSE
        ALTER ROLE inspector WITH LOGIN PASSWORD 'NetoSQL2025';
    END IF;
END;
$$;

-- Права на схему: ALL PRIVILEGES включает USAGE и CREATE (FOOD-109)
GRANT USAGE ON SCHEMA grizhelyuk_food TO inspector;
GRANT ALL PRIVILEGES ON SCHEMA grizhelyuk_food TO inspector;

-- USAGE на exts — для вызова exts.uuid_generate_v4() (BR-11.1, FOOD-109)
GRANT USAGE ON SCHEMA exts TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;

-- Права на таблицы и представления
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA grizhelyuk_food TO inspector;

-- Права на последовательности (на случай появления SERIAL/IDENTITY)
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA grizhelyuk_food TO inspector;

-- Права на функции и процедуры
GRANT EXECUTE ON ALL FUNCTIONS   IN SCHEMA grizhelyuk_food TO inspector;
GRANT EXECUTE ON ALL PROCEDURES  IN SCHEMA grizhelyuk_food TO inspector;

-- information_schema и pg_catalog доступны роли PUBLIC по умолчанию;
-- проверка выполняется в db/tests.md (G.3, G.4).
