-- FOOD-104. Добавление блюда
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE PROCEDURE add_product(p_restaurant_id uuid, p_product_category_id uuid, p_name text,
    p_price numeric, p_rating numeric, p_status product_status, p_description text, p_photo_url text DEFAULT NULL)
LANGUAGE plpgsql SET search_path = pg_catalog, ozerova_food AS $$
BEGIN
    IF NOT EXISTS (SELECT FROM restaurant WHERE restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'Ресторан % не найден', p_restaurant_id USING ERRCODE = '23503';
    END IF;
    IF NOT EXISTS (SELECT FROM product_category WHERE product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'Категория % не найдена', p_product_category_id USING ERRCODE = '23503';
    END IF;
    IF p_price < 0 OR p_price = 'NaN'::numeric THEN
        RAISE EXCEPTION 'Цена блюда должна быть неотрицательной' USING ERRCODE = '23514';
    END IF;
    IF p_rating IS NOT NULL AND p_rating NOT BETWEEN 0 AND 5 THEN
        RAISE EXCEPTION 'Рейтинг должен быть от 0 до 5' USING ERRCODE = '23514';
    END IF;
    -- Для нового блюда отзывов ещё нет (BR-9.7).
    INSERT INTO product(restaurant_id, product_category_id, product_name, price, status, description, photo_url)
    VALUES (p_restaurant_id, p_product_category_id, p_name, p_price, p_status, p_description, p_photo_url);
END $$;
COMMIT;
