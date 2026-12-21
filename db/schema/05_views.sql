SET search_path TO ozerova_food, exts;

CREATE OR REPLACE VIEW how_much_money AS
WITH RECURSIVE sales AS (
    SELECT date_trunc('month', delivery_timestamp) AS m,
           sum(order_amount) AS dishes, sum(total_amount) AS revenue
    FROM "order"
    WHERE status = 'доставлен'
    GROUP BY 1
), months AS (
    SELECT min(m) AS m, max(m) AS last_m FROM sales HAVING count(*) > 0
    UNION ALL
    SELECT m + interval '1 month', last_m FROM months WHERE m < last_m
), wages AS (
    SELECT make_date(year, month, 1) AS m, sum(amount) AS salary
    FROM courier_pay GROUP BY 1
), report AS (
    SELECT m.m, coalesce(s.dishes, 0) AS sum_no_commission,
           coalesce(s.revenue, 0) AS sum_with_commission,
           coalesce(s.revenue - s.dishes, 0) AS commission,
           coalesce(w.salary, 0) AS courier_pay
    FROM months m
    LEFT JOIN sales s ON s.m = m.m
    LEFT JOIN wages w ON w.m = m.m
), history AS (
    SELECT *, lag(commission) OVER (ORDER BY m) AS prev_commission FROM report
)
SELECT to_char(m, 'YYYY-MM') AS year_month, sum_no_commission, sum_with_commission,
       commission, prev_commission, commission - prev_commission AS commission_diff,
       courier_pay, commission - courier_pay AS net_profit
FROM history ORDER BY m;
