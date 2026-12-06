-- FOOD-108. Помесячный финансовый отчёт
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE VIEW how_much_money AS
WITH RECURSIVE sales AS (
    SELECT date_trunc('month', order_timestamp)::date AS month_start,
           sum(order_amount) AS subtotal, sum(total_amount) AS total
    FROM "order" WHERE status = 'доставлен' GROUP BY 1
), bounds AS (
    SELECT min(month_start) AS first_month, max(month_start) AS last_month FROM sales
), months(first_day, last_day) AS (
    SELECT first_month, last_month FROM bounds WHERE first_month IS NOT NULL
    UNION ALL SELECT (first_day + interval '1 month')::date, last_day FROM months WHERE first_day < last_day
), payroll AS (
    SELECT make_date(year, month, 1) AS first_day, sum(amount) AS paid FROM courier_pay GROUP BY 1
), monthly AS (
    SELECT m.first_day, coalesce(s.subtotal, 0) AS sum_no_commission, coalesce(s.total, 0) AS sum_with_commission,
           coalesce(s.total - s.subtotal, 0) AS commission, coalesce(p.paid, 0) AS courier_pay
    FROM months m LEFT JOIN sales s ON s.month_start = m.first_day LEFT JOIN payroll p USING (first_day)
), previous AS (
    SELECT *, lag(commission) OVER (ORDER BY first_day) AS prev_commission FROM monthly
)
SELECT to_char(first_day, 'YYYY-MM') AS year_month, sum_no_commission, sum_with_commission,
       commission, prev_commission, commission - prev_commission AS commission_diff,
       courier_pay, commission - courier_pay AS net_profit
FROM previous ORDER BY first_day;
COMMIT;
