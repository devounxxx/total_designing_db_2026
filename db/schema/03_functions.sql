SET search_path TO ozerova_food, exts;

CREATE OR REPLACE PROCEDURE erase_test_data()
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
BEGIN
    TRUNCATE review, payment, order_structure, "order", courier_pay, courier,
             product, product_category, restaurant, client_address, client, address;
END;
$$;

CREATE OR REPLACE PROCEDURE add_product(
    p_restaurant_id uuid, p_product_category_id uuid, p_name varchar,
    p_price numeric, p_description text, p_rating numeric DEFAULT NULL,
    p_status product_status DEFAULT 'доступно', p_photo_url text DEFAULT NULL
)
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM restaurant WHERE restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'Не найден ресторан с идентификатором %', p_restaurant_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM product_category WHERE product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'Не найдена категория с идентификатором %', p_product_category_id;
    END IF;
    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'Цена блюда должна быть неотрицательной';
    END IF;
    IF p_rating IS NOT NULL AND p_rating NOT BETWEEN 0 AND 5 THEN
        RAISE EXCEPTION 'Рейтинг блюда должен быть от 0 до 5';
    END IF;
    IF p_rating IS NOT NULL THEN
        RAISE EXCEPTION 'У нового блюда ещё нет отзывов. Укажите NULL в поле рейтинга (BR-9.7)';
    END IF;
    IF coalesce(trim(p_name), '') = '' OR coalesce(trim(p_description), '') = '' THEN
        RAISE EXCEPTION 'Заполните название и описание блюда';
    END IF;
    IF p_photo_url NOT LIKE 'https://_%' AND p_photo_url NOT LIKE 'http://_%' THEN
        RAISE EXCEPTION 'Укажите ссылку на фотографию с http:// или https://';
    END IF;

    INSERT INTO product(restaurant_id, product_category_id, product_name, price,
                        description, rating, status, photo_url)
    VALUES (p_restaurant_id, p_product_category_id, p_name, p_price,
            p_description, p_rating, p_status, p_photo_url);
END;
$$;

CREATE OR REPLACE FUNCTION get_statistic()
RETURNS TABLE (restaurant_name text, best_product_name text, total_amount numeric,
               avg_amount numeric, best_user text)
LANGUAGE sql SET search_path TO ozerova_food, exts AS $$
    WITH delivered AS (
        SELECT order_id, restaurant_id, client_id, total_amount
        FROM "order"
        WHERE status = 'доставлен'
    ), buyers AS (
        SELECT restaurant_id, client_id, count(*) AS orders_count, sum(total_amount) AS spent
        FROM delivered
        GROUP BY restaurant_id, client_id
    ), totals AS (
        SELECT restaurant_id, sum(spent) AS revenue, sum(spent) / sum(orders_count) AS avg_check,
               (array_agg(client_id ORDER BY orders_count DESC, random()))[1] AS buyer_id
        FROM buyers
        GROUP BY restaurant_id
    ), leaders AS (
        SELECT DISTINCT ON (d.restaurant_id) d.restaurant_id, s.product_id
        FROM delivered d JOIN order_structure s ON s.order_id = d.order_id
        GROUP BY d.restaurant_id, s.product_id
        ORDER BY d.restaurant_id, sum(s.quantity) DESC, random()
    )
    SELECT r.restaurant_name::text, p.product_name::text, coalesce(t.revenue, 0),
           coalesce(t.avg_check, 0), c.login::text
    FROM restaurant r
    LEFT JOIN totals t ON t.restaurant_id = r.restaurant_id
    LEFT JOIN client c ON c.client_id = t.buyer_id
    LEFT JOIN leaders l ON l.restaurant_id = r.restaurant_id
    LEFT JOIN product p ON p.product_id = l.product_id;
$$;

CREATE OR REPLACE PROCEDURE courier_salary()
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
DECLARE
    first_day date := date_trunc('month', current_date)::date;
    y int := extract(year FROM current_date);
    m int := extract(month FROM current_date);
    rec record;
BEGIN
    FOR rec IN
        SELECT c.courier_id, c.status, coalesce(p.coefficient_used, c.coefficient) AS rate,
               count(o.order_id) AS deliveries, coalesce(sum(o.commission), 0) AS fees
        FROM courier c
        LEFT JOIN courier_pay p ON p.courier_id = c.courier_id AND p.year = y AND p.month = m
        LEFT JOIN "order" o ON o.courier_id = c.courier_id AND o.status = 'доставлен'
            AND o.delivery_timestamp >= first_day
            AND o.delivery_timestamp < first_day + interval '1 month'
        WHERE c.hire_date <= current_date
          AND (c.dismissal_date IS NULL OR c.dismissal_date >= first_day)
        GROUP BY c.courier_id, p.coefficient_used
    LOOP
        INSERT INTO courier_pay(year, month, courier_id, amount, coefficient_used)
        VALUES (y, m, rec.courier_id, round(rec.fees * rec.rate, 2), rec.rate)
        ON CONFLICT (year, month, courier_id) DO UPDATE SET amount = excluded.amount;

        IF rec.status <> 'уволен' THEN
            UPDATE courier SET coefficient = CASE
                WHEN rec.deliveries <= 150 THEN 0.1
                WHEN rec.deliveries <= 250 THEN 0.2
                WHEN rec.deliveries <= 500 THEN 0.3
                ELSE 0.5 END
            WHERE courier_id = rec.courier_id;
        END IF;
    END LOOP;
END;
$$;

CREATE OR REPLACE PROCEDURE insert_test_data(value int)
LANGUAGE plpgsql SET search_path TO ozerova_food, exts AS $$
DECLARE
    r_status restaurant_status[] := enum_range(NULL::restaurant_status);
    p_status product_status[] := enum_range(NULL::product_status);
    c_status courier_status[] := enum_range(NULL::courier_status);
    o_status order_status[] := enum_range(NULL::order_status);
    pay_statuses order_pay_status[] := enum_range(NULL::order_pay_status);
    attempts payment_status[] := enum_range(NULL::payment_status);
    methods payment_type[] := enum_range(NULL::payment_type);
    objects review_entity_type[] := enum_range(NULL::review_entity_type);
    clients uuid[] := '{}';
    couriers uuid[] := '{}';
    categories uuid[] := '{}';
    addresses uuid[] := '{}';
    dishes uuid[];
    prices numeric[];
    marks int[];
    names text[] := ARRAY['Сосновый бор','Базилик','Тёплый хлеб','Маяк','Веранда'];
    menu text[] := ARRAY['Жаркое с грибами','Суп с лапшой','Салат с сыром','Пирог с яблоками','Морс'];
    mains text[] := ARRAY['Жаркое с грибами','Курица с рисом','Плов с говядиной','Рыба с овощами','Паста с сыром'];
    groups_list text[] := ARRAY['Горячие блюда','Супы','Салаты','Выпечка','Напитки'];
    streets text[] := ARRAY['Садовая','Полевая','Лесная','Озёрная','Луговая'];
    current_month timestamp := date_trunc('month', localtimestamp);
    first_day timestamp := greatest(current_month - interval '5 months', localtimestamp - interval '179 days');
    month_start timestamp;
    t1 timestamp;
    t2 timestamp;
    created timestamp;
    delivered timestamp;
    id uuid;
    rest uuid;
    ord uuid;
    num int;
    base int;
    buyer int;
    driver int;
    category_no int;
    second_item int;
    state order_status;
    employment courier_status;
    qty numeric;
    cost numeric;
    total numeric;
    rec record;
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'Количество должно быть положительным целым числом';
    END IF;

    SELECT coalesce(max(right(phone_number, 7)::int), 0) INTO base
    FROM client WHERE phone_number LIKE '+7900_______' AND trim('0123456789' FROM right(phone_number, 7)) = '';

    FOR i IN 1..value LOOP
        num := base + i;
        INSERT INTO client(login, password, phone_number)
        VALUES ('client_' || num, md5(random()::text), '+7900' || right((10000000 + num)::text, 7))
        RETURNING client_id INTO id;
        clients[i] := id;

        FOR k IN 1..4 LOOP
            INSERT INTO address(street, house_number, apartment_office)
            VALUES (streets[k], 1 + (num - 1) / 100, 1 + (num - 1) % 100)
            RETURNING address_id INTO id;
            addresses[4 * (i - 1) + k] := id;
            INSERT INTO client_address(client_id, address_id) VALUES (clients[i], id);
        END LOOP;

        INSERT INTO product_category(product_category_name)
        VALUES ((CASE WHEN value < 5 AND i = value THEN 'Меню дня'
                      ELSE groups_list[1 + (i - 1) % 5] END) || ' №' || num)
        RETURNING product_category_id INTO id;
        categories[i] := id;

        employment := CASE WHEN i % 5 = 0 THEN c_status[4] ELSE c_status[1 + (i - 1) % 3] END;
        INSERT INTO courier(last_name, first_name, middle_name, phone_number,
                            status, hire_date, dismissal_date)
        VALUES ((ARRAY['Орлов','Волков','Соколов','Смирнов','Новиков'])[1 + (num - 1) % 5],
                (ARRAY['Алексей','Денис','Антон','Павел'])[1 + (num - 1) % 4],
                (ARRAY['Иванович','Сергеевич','Петрович'])[1 + (num - 1) % 3],
                '+7901' || right((10000000 + num)::text, 7), employment, first_day::date,
                CASE WHEN employment = 'уволен' THEN current_date END)
        RETURNING courier_id INTO id;
        couriers[i] := id;
    END LOOP;

    FOR i IN 1..value LOOP
        num := base + i;
        SELECT array_agg(1 + floor(random() * 5)::int) INTO marks FROM generate_series(1, 5);
        INSERT INTO address(street, house_number) VALUES (streets[5], num)
        RETURNING address_id INTO id;
        INSERT INTO restaurant(restaurant_name, address_id, description, work_start, work_end,
                               inn, ogrn, checking_account, rating, status)
        VALUES (names[1 + (num - 1) % 5] || ' №' || num, id, 'Домашняя кухня', '08:00', '23:00',
                7700000000 + num, 1027700000000 + num, '4070281000000' || right((10000000 + num)::text, 7),
                marks[4], r_status[CASE WHEN i % 6 = 0 THEN 2 ELSE 1 END])
        RETURNING restaurant_id INTO rest;

        menu[1] := mains[1 + (num - 1) % 5];
        FOR k IN 1..5 LOOP
            category_no := 5 * ((i - 1) / 5) + k;
            IF category_no > value THEN
                category_no := least(k, value);
            END IF;
            prices[k] := (CASE WHEN k = 1 THEN 650 ELSE 250 END) + floor(random() * 150)::int;
            INSERT INTO product(product_name, product_category_id, price, restaurant_id,
                                photo_url, rating, status, description)
            VALUES (menu[k], categories[category_no], prices[k], rest,
                    CASE WHEN k % 2 = 1 THEN 'https://cdn.foodexpress.ru/img/' || md5(random()::text) || '.jpg' END,
                    CASE WHEN k <= 3 THEN marks[k] END,
                    p_status[CASE WHEN k <= 3 THEN 1 ELSE 1 + floor(random() * 3)::int END],
                    menu[k] || ' по рецепту шефа')
            RETURNING product_id INTO id;
            dishes[k] := id;
        END LOOP;

        FOR j IN 1..5 LOOP
            buyer := 1 + (i - 1 + greatest(j - 2, 0)) % value;
            driver := 1 + (i + 2 * (j - 1) - 1) % value;
            state := CASE WHEN j <= 4 THEN o_status[4]
                          ELSE o_status[(ARRAY[1,2,3,5])[1 + (i - 1) % 4]] END;
            month_start := current_month - ((i + j - 2) % 6) * interval '1 month';
            IF j = 5 AND state <> 'отменён' THEN
                month_start := current_month;
                IF driver % 5 = 0 THEN
                    driver := 1;
                END IF;
            END IF;
            t1 := greatest(month_start, first_day);
            t2 := least(month_start + interval '1 month' - interval '1 second', localtimestamp);
            created := t1 + random() * greatest(t2 - t1 - interval '1 hour', interval '0');
            delivered := CASE WHEN state = 'доставлен'
                              THEN least(created + interval '35 minutes', t2) END;

            second_item := (ARRAY[5, 2, 3, 4, 5])[j];
            qty := CASE WHEN j % 2 = 0 THEN 2 ELSE 1.5 END;
            cost := prices[1] * qty + prices[second_item];
            INSERT INTO "order"(courier_id, client_id, address_id, restaurant_id,
                                order_timestamp, delivery_timestamp, order_amount,
                                status, pay_status, description)
            VALUES (couriers[driver], clients[buyer], addresses[4 * (buyer - 1) + 1 + (j - 1) % 4],
                    rest, created, delivered, cost, state, pay_statuses[1], 'Позвонить у подъезда')
            RETURNING order_id, total_amount INTO ord, total;

            INSERT INTO order_structure(order_id, product_id, quantity)
            VALUES (ord, dishes[1], qty), (ord, dishes[second_item], 1);

            INSERT INTO payment(order_id, payment_type, amount, transaction_id, transaction_time, status)
            VALUES (ord, methods[1 + floor(random() * 3)::int], total, exts.uuid_generate_v4(),
                    least(created + interval '1 minute', t2), attempts[1]);

            IF j <= 3 THEN
                INSERT INTO review(client_id, review_timestamp, entity_id, entity_type,
                                   order_id, description, rating)
                VALUES (clients[buyer], least(delivered + interval '5 minutes', t2),
                        dishes[j], objects[1], ord, 'Оценка блюда «' || menu[j] || '»', marks[j]);
            ELSIF j = 4 THEN
                INSERT INTO review(client_id, review_timestamp, entity_id, entity_type,
                                   order_id, description, rating)
                VALUES (clients[buyer], least(delivered + interval '5 minutes', t2),
                        rest, objects[2], ord, 'Оценка работы ресторана', marks[4]),
                       (clients[buyer], least(delivered + interval '8 minutes', t2),
                        ord, objects[3], ord, 'Оценка доставки', marks[5]);
            END IF;
        END LOOP;
    END LOOP;

    FOR month_start IN
        SELECT m FROM generate_series(current_month - interval '5 months',
                                      current_month, interval '1 month') AS m ORDER BY m
    LOOP
        FOR rec IN
            SELECT c.courier_id, c.coefficient, c.dismissal_date,
                   count(o.order_id) AS deliveries, coalesce(sum(o.commission), 0) AS fees
            FROM courier c LEFT JOIN "order" o ON o.courier_id = c.courier_id
                AND o.status = 'доставлен' AND o.delivery_timestamp >= month_start
                AND o.delivery_timestamp < month_start + interval '1 month'
            WHERE c.courier_id = ANY(couriers)
            GROUP BY c.courier_id
        LOOP
            INSERT INTO courier_pay(year, month, courier_id, amount, coefficient_used)
            VALUES (extract(year FROM month_start), extract(month FROM month_start),
                    rec.courier_id, round(rec.fees * rec.coefficient, 2), rec.coefficient);

            IF rec.dismissal_date IS NULL OR rec.dismissal_date >= month_start + interval '1 month' THEN
                UPDATE courier SET coefficient = CASE
                    WHEN rec.deliveries <= 150 THEN 0.1
                    WHEN rec.deliveries <= 250 THEN 0.2
                    WHEN rec.deliveries <= 500 THEN 0.3
                    ELSE 0.5 END
                WHERE courier_id = rec.courier_id;
            END IF;
        END LOOP;
    END LOOP;
END;
$$;
