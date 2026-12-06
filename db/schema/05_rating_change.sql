-- FOOD-105. Пересчёт рейтинга
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE FUNCTION rating_change() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    target record;
    mean_rating numeric;
BEGIN
    FOR target IN
        SELECT DISTINCT kind, id FROM (VALUES
            (CASE WHEN TG_OP <> 'INSERT' THEN OLD.entity_type END, CASE WHEN TG_OP <> 'INSERT' THEN OLD.entity_id END),
            (CASE WHEN TG_OP <> 'DELETE' THEN NEW.entity_type END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.entity_id END)
        ) AS targets(kind, id) WHERE kind IN ('ресторан', 'блюдо') ORDER BY kind, id
    LOOP
        IF target.kind = 'блюдо' THEN
            PERFORM FROM product WHERE product_id = target.id FOR NO KEY UPDATE;
        ELSE
            PERFORM FROM restaurant WHERE restaurant_id = target.id FOR NO KEY UPDATE;
        END IF;
        SELECT avg(rating) INTO mean_rating FROM review
        WHERE entity_type = target.kind AND entity_id = target.id;
        IF target.kind = 'блюдо' THEN
            UPDATE product SET rating = mean_rating WHERE product_id = target.id;
        ELSE
            UPDATE restaurant SET rating = mean_rating WHERE restaurant_id = target.id;
        END IF;
    END LOOP;
    RETURN NULL;
END $$;
CREATE TRIGGER review_rating AFTER INSERT OR UPDATE OR DELETE ON review
FOR EACH ROW EXECUTE FUNCTION rating_change();
COMMIT;
