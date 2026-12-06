-- FOOD-101. Проверки состава заказа и оплаты
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

-- Цена позиции фиксируется при покупке. Меню можно переоценить позже.
CREATE FUNCTION prepare_line() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    menu_restaurant uuid;
    menu_price numeric;
    order_restaurant uuid;
BEGIN
    SELECT restaurant_id, price INTO STRICT menu_restaurant, menu_price
    FROM product WHERE product_id = NEW.product_id FOR SHARE;
    SELECT restaurant_id INTO STRICT order_restaurant
    FROM "order" WHERE order_id = NEW.order_id FOR NO KEY UPDATE;
    IF menu_restaurant <> order_restaurant THEN
        RAISE EXCEPTION 'Блюдо и заказ относятся к разным ресторанам' USING ERRCODE = '23514';
    END IF;
    IF NEW.unit_price IS NULL OR (TG_OP = 'UPDATE' AND NEW.product_id <> OLD.product_id) THEN
        NEW.unit_price := menu_price;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER line_before_write BEFORE INSERT OR UPDATE ON order_structure
FOR EACH ROW EXECUTE FUNCTION prepare_line();

CREATE FUNCTION protect_restaurant_link() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
BEGIN
    IF TG_TABLE_NAME = 'product' THEN
        IF EXISTS (SELECT FROM order_structure WHERE product_id = OLD.product_id) THEN
            RAISE EXCEPTION 'Блюдо уже включено в заказ своего ресторана' USING ERRCODE = '23514';
        END IF;
    ELSIF EXISTS (SELECT FROM order_structure WHERE order_id = OLD.order_id) THEN
        RAISE EXCEPTION 'У заказа уже есть позиции прежнего ресторана' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER ordered_product_restaurant BEFORE UPDATE OF restaurant_id ON product
FOR EACH ROW WHEN (OLD.restaurant_id <> NEW.restaurant_id) EXECUTE FUNCTION protect_restaurant_link();
CREATE TRIGGER populated_order_restaurant BEFORE UPDATE OF restaurant_id ON "order"
FOR EACH ROW WHEN (OLD.restaurant_id <> NEW.restaurant_id) EXECUTE FUNCTION protect_restaurant_link();

-- Проверка в конце транзакции позволяет добавить сначала шапку, затем позиции.
CREATE FUNCTION check_order_sum() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    affected uuid;
    expected numeric;
    actual numeric;
BEGIN
    FOR affected IN SELECT DISTINCT id FROM unnest(ARRAY[
        CASE WHEN TG_OP <> 'DELETE' THEN NEW.order_id END,
        CASE WHEN TG_OP <> 'INSERT' THEN OLD.order_id END
    ]) AS ids(id) WHERE id IS NOT NULL ORDER BY id LOOP
        SELECT order_amount INTO expected FROM "order" WHERE order_id = affected FOR NO KEY UPDATE;
        IF FOUND THEN
            SELECT round(sum(quantity * unit_price), 2) INTO actual
            FROM order_structure WHERE order_id = affected;
            IF actual IS DISTINCT FROM expected THEN
                RAISE EXCEPTION 'Заказ %: сумма позиций % расходится с суммой заказа %', affected, actual, expected
                    USING ERRCODE = '23514';
            END IF;
        END IF;
    END LOOP;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER order_sum AFTER INSERT OR UPDATE OF order_amount ON "order"
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_sum();
CREATE CONSTRAINT TRIGGER line_sum AFTER INSERT OR UPDATE OR DELETE ON order_structure
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order_sum();

CREATE FUNCTION derive_payment_status() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
BEGIN
    SELECT CASE WHEN bool_or(status = 'успех') THEN 'оплачен'
                WHEN bool_and(status = 'ошибка') THEN 'ошибка'
                ELSE 'ожидает' END INTO NEW.pay_status
    FROM payment WHERE order_id = NEW.order_id;
    RETURN NEW;
END $$;
CREATE TRIGGER derive_status BEFORE INSERT OR UPDATE OF pay_status ON "order"
FOR EACH ROW EXECUTE FUNCTION derive_payment_status();

CREATE FUNCTION payment_changed() RETURNS trigger LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    affected uuid;
BEGIN
    FOR affected IN SELECT DISTINCT id FROM unnest(ARRAY[
        CASE WHEN TG_OP <> 'INSERT' THEN OLD.order_id END,
        CASE WHEN TG_OP <> 'DELETE' THEN NEW.order_id END
    ]) AS ids(id) WHERE id IS NOT NULL ORDER BY id LOOP
        PERFORM FROM "order" WHERE order_id = affected FOR NO KEY UPDATE;
        UPDATE "order" SET pay_status = DEFAULT WHERE order_id = affected;
    END LOOP;
    RETURN NULL;
END $$;
CREATE TRIGGER payment_status_changed AFTER INSERT OR DELETE OR UPDATE OF status, order_id ON payment
FOR EACH ROW EXECUTE FUNCTION payment_changed();
COMMIT;
