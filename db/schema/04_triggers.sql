SET search_path TO ozerova_food, exts;

CREATE OR REPLACE FUNCTION check_item() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
DECLARE
    menu_price numeric;
BEGIN
    IF TG_OP <> 'INSERT' AND (TG_OP = 'DELETE' OR OLD.order_id <> NEW.order_id
                             OR OLD.product_id <> NEW.product_id) THEN
        IF EXISTS (SELECT 1 FROM review WHERE order_id = OLD.order_id
                   AND entity_type = 'блюдо' AND entity_id = OLD.product_id) THEN
            RAISE EXCEPTION 'На эту позицию заказа уже оставлен отзыв';
        END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    SELECT p.price INTO menu_price
    FROM product p JOIN "order" o ON o.restaurant_id = p.restaurant_id
    WHERE p.product_id = NEW.product_id AND o.order_id = NEW.order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Блюдо должно принадлежать ресторану заказа';
    END IF;
    IF TG_OP = 'INSERT' OR OLD.product_id <> NEW.product_id OR OLD.order_id <> NEW.order_id THEN
        NEW.price_at_order := menu_price;
    ELSE
        NEW.price_at_order := OLD.price_at_order;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER item_check BEFORE INSERT OR UPDATE OR DELETE ON order_structure
FOR EACH ROW EXECUTE FUNCTION check_item();

CREATE OR REPLACE FUNCTION check_restaurant_change() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
BEGIN
    IF TG_TABLE_NAME = 'product' THEN
        IF NEW.restaurant_id <> OLD.restaurant_id AND
           EXISTS (SELECT 1 FROM order_structure WHERE product_id = OLD.product_id) THEN
            RAISE EXCEPTION 'Блюдо уже есть в заказах этого ресторана';
        END IF;
    ELSE
        IF NEW.restaurant_id <> OLD.restaurant_id AND
           (EXISTS (SELECT 1 FROM order_structure WHERE order_id = OLD.order_id)
            OR EXISTS (SELECT 1 FROM review WHERE order_id = OLD.order_id AND entity_type = 'ресторан')) THEN
            RAISE EXCEPTION 'У заказа уже есть позиции или отзыв о ресторане';
        END IF;
        IF OLD.client_id <> NEW.client_id AND EXISTS (SELECT 1 FROM review WHERE order_id = OLD.order_id) THEN
            RAISE EXCEPTION 'Клиент уже оставил отзыв по этому заказу';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER product_restaurant BEFORE UPDATE OF restaurant_id ON product
FOR EACH ROW EXECUTE FUNCTION check_restaurant_change();
CREATE TRIGGER order_parties BEFORE UPDATE OF restaurant_id, client_id ON "order"
FOR EACH ROW EXECUTE FUNCTION check_restaurant_change();

CREATE OR REPLACE FUNCTION payment_change() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
BEGIN
    IF TG_OP <> 'DELETE' AND NEW.amount <> (SELECT total_amount FROM "order" WHERE order_id = NEW.order_id) THEN
        RAISE EXCEPTION 'Сумма платежа должна совпадать с итогом заказа';
    END IF;

    UPDATE "order" o SET pay_status = CASE
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = o.order_id AND p.status = 'успех')
            THEN 'оплачен'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = o.order_id AND p.status = 'в_обработке')
            THEN 'ожидает'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = o.order_id)
            THEN 'ошибка'::order_pay_status
        ELSE 'ожидает'::order_pay_status END
    WHERE o.order_id IN (OLD.order_id, NEW.order_id);
    RETURN NULL;
END;
$$;

CREATE TRIGGER payment_status_change AFTER INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW EXECUTE FUNCTION payment_change();

CREATE OR REPLACE FUNCTION check_order() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
DECLARE
    rec record;
    cost numeric;
BEGIN
    FOR rec IN
        SELECT order_id, order_amount, total_amount, pay_status
        FROM "order" WHERE order_id IN (OLD.order_id, NEW.order_id)
    LOOP
        SELECT round(sum(quantity * price_at_order), 2) INTO cost
        FROM order_structure WHERE order_id = rec.order_id;
        IF cost IS NULL OR cost <> rec.order_amount THEN
            RAISE EXCEPTION 'Заказ % должен содержать позиции на сумму %', rec.order_id, rec.order_amount;
        END IF;
        IF EXISTS (SELECT 1 FROM payment WHERE order_id = rec.order_id AND amount <> rec.total_amount) THEN
            RAISE EXCEPTION 'Итог заказа % расходится с платежом', rec.order_id;
        END IF;
        IF rec.pay_status <> 'оплачен' OR NOT EXISTS
           (SELECT 1 FROM payment WHERE order_id = rec.order_id AND status = 'успех') THEN
            RAISE EXCEPTION 'Для заказа % нужна одна успешная оплата', rec.order_id;
        END IF;
    END LOOP;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER order_complete AFTER INSERT OR UPDATE ON "order"
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order();
CREATE CONSTRAINT TRIGGER items_complete AFTER INSERT OR UPDATE OR DELETE ON order_structure
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_order();

CREATE OR REPLACE FUNCTION check_review() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
DECLARE
    rest uuid;
BEGIN
    SELECT restaurant_id INTO rest FROM "order"
    WHERE order_id = NEW.order_id AND client_id = NEW.client_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не принадлежит автору отзыва';
    END IF;
    IF NEW.entity_type = 'заказ' AND NEW.entity_id <> NEW.order_id THEN
        RAISE EXCEPTION 'Идентификатор объекта не совпадает с заказом';
    ELSIF NEW.entity_type = 'ресторан' AND NEW.entity_id <> rest THEN
        RAISE EXCEPTION 'Заказ сделан в другом ресторане';
    ELSIF NEW.entity_type = 'блюдо' AND NOT EXISTS
          (SELECT 1 FROM order_structure WHERE order_id = NEW.order_id AND product_id = NEW.entity_id) THEN
        RAISE EXCEPTION 'Этого блюда нет в заказе';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER review_check BEFORE INSERT OR UPDATE ON review
FOR EACH ROW EXECUTE FUNCTION check_review();

CREATE OR REPLACE FUNCTION rating_change() RETURNS trigger
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
BEGIN
    IF TG_OP <> 'INSERT' AND (TG_OP = 'DELETE' OR NEW.entity_id <> OLD.entity_id
                             OR NEW.entity_type <> OLD.entity_type) THEN
        IF OLD.entity_type = 'блюдо' THEN
            UPDATE product SET rating = (SELECT avg(rating) FROM review
                WHERE entity_type = 'блюдо' AND entity_id = OLD.entity_id)
            WHERE product_id = OLD.entity_id;
        ELSIF OLD.entity_type = 'ресторан' THEN
            UPDATE restaurant SET rating = (SELECT avg(rating) FROM review
                WHERE entity_type = 'ресторан' AND entity_id = OLD.entity_id)
            WHERE restaurant_id = OLD.entity_id;
        END IF;
    END IF;
    IF TG_OP <> 'DELETE' THEN
        IF NEW.entity_type = 'блюдо' THEN
            UPDATE product SET rating = (SELECT avg(rating) FROM review
                WHERE entity_type = 'блюдо' AND entity_id = NEW.entity_id)
            WHERE product_id = NEW.entity_id
              AND (TG_OP <> 'INSERT' OR rating IS DISTINCT FROM NEW.rating);
        ELSIF NEW.entity_type = 'ресторан' THEN
            UPDATE restaurant SET rating = (SELECT avg(rating) FROM review
                WHERE entity_type = 'ресторан' AND entity_id = NEW.entity_id)
            WHERE restaurant_id = NEW.entity_id
              AND (TG_OP <> 'INSERT' OR rating IS DISTINCT FROM NEW.rating);
        END IF;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_rating_change AFTER INSERT OR UPDATE OR DELETE ON review
FOR EACH ROW EXECUTE FUNCTION rating_change();
