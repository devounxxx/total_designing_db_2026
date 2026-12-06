-- FOOD-102 и FOOD-103. Генерация и очистка данных
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE SEQUENCE fixture_number AS bigint;
CREATE PROCEDURE insert_test_data(value int) LANGUAGE plpgsql
SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    customers uuid[] := '{}';
    riders uuid[] := '{}';
    homes uuid[] := '{}';
    categories uuid[] := '{}';
    dishes uuid[];
    prices numeric[];
    serial_no bigint;
    id uuid;
    shop uuid;
    ticket uuid;
    buyer integer;
    rider_state courier_status;
    sale_state order_status;
    target_kind review_entity;
    target_id uuid;
    month_start date;
    created_at timestamp;
    end_time timestamp;
    first_month date := date_trunc('month', current_date)::date - interval '5 months';
    order_price numeric;
    payment_total numeric;
    dish_price numeric;
    restaurant_states restaurant_status[] := enum_range(NULL::restaurant_status);
    product_states product_status[] := enum_range(NULL::product_status);
    rider_states courier_status[] := enum_range(NULL::courier_status);
    sale_states order_status[] := enum_range(NULL::order_status);
    pay_types payment_type[] := enum_range(NULL::payment_type);
    pay_states payment_status[] := enum_range(NULL::payment_status);
    targets review_entity[] := enum_range(NULL::review_entity);
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'Количество должно быть положительным целым числом' USING ERRCODE = '22023';
    END IF;
    FOR i IN 1..value LOOP
        serial_no := nextval('fixture_number');
        INSERT INTO client(login, password, phone_number)
        VALUES ('client_' || serial_no, md5(random()::text), '+7' || lpad(serial_no::text, 10, '0'))
        RETURNING client_id INTO id;
        customers := array_append(customers, id);
        FOR j IN 1..4 LOOP
            INSERT INTO address(street, house_number, apartment_office)
            VALUES ('Садовая', serial_no::text, j::text) RETURNING address_id INTO id;
            INSERT INTO client_address VALUES (customers[i], id);
            homes := array_append(homes, id);
        END LOOP;
        rider_state := rider_states[1 + (i-1) % cardinality(rider_states)];
        INSERT INTO courier(fio, phone_number, status, hire_date, dismissal_date)
        VALUES ('Курьер ' || serial_no, '+7' || lpad(serial_no::text, 10, '0'), rider_state,
                first_month, CASE WHEN rider_state = 'уволен' THEN current_date END)
        RETURNING courier_id INTO id;
        riders := array_append(riders, id);
        INSERT INTO product_category(product_category_name) VALUES ('Категория ' || serial_no)
        RETURNING product_category_id INTO id;
        categories := array_append(categories, id);
    END LOOP;

    FOR i IN 1..value LOOP
        serial_no := nextval('fixture_number');
        INSERT INTO address(street, house_number) VALUES ('Большая', serial_no::text) RETURNING address_id INTO id;
        INSERT INTO restaurant(restaurant_name, address_id, description, work_start, work_end, company_details, status)
        VALUES ('Ресторан ' || serial_no, id, 'Городская кухня', '08:00', '22:30', 'Реквизиты ' || serial_no,
                restaurant_states[1 + (i-1) % cardinality(restaurant_states)]) RETURNING restaurant_id INTO shop;
        dishes := '{}';
        prices := '{}';
        FOR j IN 1..5 LOOP
            dish_price := 500 + round((random() * 500)::numeric, 2);
            INSERT INTO product(product_name, price, product_category_id, restaurant_id, status, description)
            VALUES ('Блюдо ' || serial_no || '-' || j, dish_price, categories[1 + (i+j-2) % value], shop,
                    product_states[1 + (j-1) % cardinality(product_states)], 'Порция из основного меню')
            RETURNING product_id INTO id;
            dishes := array_append(dishes, id);
            prices := array_append(prices, dish_price);
        END LOOP;
        FOR j IN 1..5 LOOP
            buyer := 1 + (i+j-2) % value;
            month_start := first_month + make_interval(months => (i+j-2) % 6);
            end_time := least(month_start + interval '1 month' - interval '1 microsecond', localtimestamp);
            created_at := month_start + random() * (end_time - month_start);
            sale_state := CASE WHEN j IN (1, 2) THEN 'доставлен'::order_status
                               ELSE sale_states[1 + (i+j-2) % cardinality(sale_states)] END;
            order_price := prices[1] + prices[j];
            INSERT INTO "order"(courier_id, client_id, restaurant_id, address_id, order_timestamp,
                                delivery_timestamp, order_amount, status)
            VALUES (riders[1 + (i+j-2) % value], customers[buyer], shop, homes[4*(buyer-1)+1+(j-1)%4],
                    created_at, CASE WHEN sale_state = 'доставлен' THEN least(created_at + interval '30 minutes', end_time) END,
                    order_price, sale_state)
            RETURNING order_id, total_amount INTO ticket, payment_total;
            INSERT INTO order_structure(order_id, product_id, quantity)
            VALUES (ticket, dishes[1], CASE WHEN j = 1 THEN 2 ELSE 1 END);
            IF j > 1 THEN
                INSERT INTO order_structure(order_id, product_id, quantity) VALUES (ticket, dishes[j], 1);
            END IF;
            INSERT INTO payment(order_id, payment_type, amount, transaction_ref, transaction_timestamp, status)
            VALUES (ticket, pay_types[1 + (i+j-2) % cardinality(pay_types)], payment_total,
                    'txn-' || ticket, created_at, pay_states[array_position(pay_states, 'успех')]);
            target_kind := targets[1 + (j-1) % cardinality(targets)];
            target_id := CASE target_kind WHEN 'блюдо' THEN dishes[j] WHEN 'ресторан' THEN shop ELSE ticket END;
            INSERT INTO review(client_id, order_id, review_timestamp, entity_id, entity_type, description, rating)
            VALUES (customers[buyer], ticket, least(created_at + interval '1 hour', end_time), target_id, target_kind,
                    'Отзыв о заказе', 1 + floor(random()*5));
        END LOOP;
    END LOOP;
    FOR m IN 0..5 LOOP
        CALL settle_month((first_month + make_interval(months => m))::date, riders);
    END LOOP;
END $$;

CREATE PROCEDURE erase_test_data() LANGUAGE plpgsql SET search_path = pg_catalog, ozerova_food AS $$
BEGIN
    TRUNCATE review, payment, order_structure, "order", courier_pay, product, product_category,
             courier, restaurant, client_address, client, address;
END $$;
COMMIT;
