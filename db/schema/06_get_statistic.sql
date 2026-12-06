-- FOOD-106. Статистика ресторанов
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE FUNCTION get_statistic() RETURNS TABLE (
    restaurant_name text, best_product_name text, total_amount numeric, avg_amount numeric, best_user text
) LANGUAGE sql VOLATILE
BEGIN ATOMIC
    WITH delivered AS MATERIALIZED (
        SELECT order_id, restaurant_id, client_id, total_amount FROM "order" WHERE status = 'доставлен'
    ), customers AS (
        SELECT restaurant_id, client_id, count(*) AS purchases, sum(total_amount) AS spent
        FROM delivered GROUP BY restaurant_id, client_id
    ), totals AS (
        SELECT restaurant_id, sum(spent) AS revenue, sum(spent) / sum(purchases) AS mean_amount
        FROM customers GROUP BY restaurant_id
    ), top_customer AS (
        SELECT DISTINCT ON (restaurant_id) restaurant_id, client_id
        FROM customers ORDER BY restaurant_id, purchases DESC, random()
    ), top_product AS (
        SELECT DISTINCT ON (d.restaurant_id) d.restaurant_id, s.product_id
        FROM delivered d JOIN order_structure s USING (order_id)
        GROUP BY d.restaurant_id, s.product_id
        ORDER BY d.restaurant_id, sum(s.quantity) DESC, random()
    )
    SELECT r.restaurant_name::text, p.product_name::text, coalesce(t.revenue, 0), t.mean_amount, c.login::text
    FROM restaurant r LEFT JOIN totals t USING (restaurant_id)
    LEFT JOIN top_customer u USING (restaurant_id) LEFT JOIN client c USING (client_id)
    LEFT JOIN top_product b USING (restaurant_id) LEFT JOIN product p USING (product_id);
END;
COMMIT;
