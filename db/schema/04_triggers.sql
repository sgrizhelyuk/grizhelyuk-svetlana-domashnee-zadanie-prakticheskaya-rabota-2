-- 04_triggers.sql
-- FOOD-105. Триггер пересчёта агрегированных рейтингов (BR-9.6, BR-9.7).

SET search_path TO grizhelyuk_food, exts;

-- rating_change(): поддерживает product.rating и restaurant.rating в актуальном
-- состоянии при INSERT / UPDATE / DELETE отзыва.
--
-- BR-9.6: product.rating = AVG(review.rating) по отзывам на блюдо,
--         restaurant.rating = AVG(review.rating) по отзывам на ресторан.
-- BR-9.7: если отзывов нет — рейтинг = NULL.
-- Отзыв на заказ агрегата не имеет — для entity_type = 'заказ' ничего не делаем.
-- На UPDATE пересчитываются и старая, и новая сущность (отзыв мог «переехать»).
-- Рекурсии нет: триггер изменяет product/restaurant, но не review.

CREATE OR REPLACE FUNCTION rating_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = grizhelyuk_food, exts
AS $$
BEGIN
    -- Изменённая или удалённая сущность
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        IF OLD.entity_type = 'блюдо' THEN
            UPDATE product p
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'блюдо'
                               AND r.entity_id = OLD.entity_id)
             WHERE p.product_id = OLD.entity_id;
        ELSIF OLD.entity_type = 'ресторан' THEN
            UPDATE restaurant rs
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'ресторан'
                               AND r.entity_id = OLD.entity_id)
             WHERE rs.restaurant_id = OLD.entity_id;
        END IF;
    END IF;

    -- Новая или обновлённая сущность
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        IF NEW.entity_type = 'блюдо' THEN
            UPDATE product p
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'блюдо'
                               AND r.entity_id = NEW.entity_id)
             WHERE p.product_id = NEW.entity_id;
        ELSIF NEW.entity_type = 'ресторан' THEN
            UPDATE restaurant rs
               SET rating = (SELECT round(avg(r.rating), 2)
                             FROM review r
                             WHERE r.entity_type = 'ресторан'
                               AND r.entity_id = NEW.entity_id)
             WHERE rs.restaurant_id = NEW.entity_id;
        END IF;
    END IF;

    RETURN NULL;  -- AFTER-триггер
END;
$$;

DROP TRIGGER IF EXISTS review_rating_trg ON review;

CREATE TRIGGER review_rating_trg
    AFTER INSERT OR UPDATE OR DELETE ON review
    FOR EACH ROW
    EXECUTE FUNCTION rating_change();
