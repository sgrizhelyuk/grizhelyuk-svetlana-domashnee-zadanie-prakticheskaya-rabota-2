-- ============================================================================
-- 00_schema.sql
-- Схема приложения. Схема exts с расширением uuid-ossp НЕ создаётся здесь:
-- по BR-13.3 она уже существует в окружении проверки.
--
-- Локально (один раз на каждую базу) её нужно создать вручную:
--   CREATE SCHEMA IF NOT EXISTS exts;
--   CREATE EXTENSION IF NOT EXISTS "uuid-ossp" SCHEMA exts;
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS grizhelyuk_food;

SET search_path TO grizhelyuk_food, exts;