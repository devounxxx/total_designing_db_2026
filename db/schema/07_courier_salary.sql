-- FOOD-107. Ежемесячная ведомость курьеров
BEGIN;
SET LOCAL search_path = ozerova_food, pg_catalog;

CREATE PROCEDURE settle_month(month_start date, selected_couriers uuid[])
LANGUAGE plpgsql SET search_path = pg_catalog, ozerova_food AS $$
DECLARE
    next_month date := month_start + interval '1 month';
BEGIN
    PERFORM FROM courier WHERE selected_couriers IS NULL OR courier_id = ANY(selected_couriers)
    ORDER BY courier_id FOR NO KEY UPDATE;

    WITH deliveries AS (
        SELECT courier_id, count(*) AS trips, sum(commission) AS fees FROM "order"
        WHERE status = 'доставлен' AND order_timestamp >= month_start AND order_timestamp < next_month
        AND (selected_couriers IS NULL OR courier_id = ANY(selected_couriers))
        GROUP BY courier_id
    ), payroll AS MATERIALIZED (
        SELECT c.courier_id, coalesce(p.coefficient_used, c.coefficient) AS applied,
               coalesce(d.fees, 0) AS fees,
               CASE WHEN d.trips > 500 THEN 0.5 WHEN d.trips > 250 THEN 0.3
                    WHEN d.trips > 150 THEN 0.2 ELSE 0.1 END AS upcoming
        FROM courier c LEFT JOIN deliveries d USING (courier_id)
        LEFT JOIN courier_pay p ON p.courier_id = c.courier_id
            AND p.year = extract(year FROM month_start) AND p.month = extract(month FROM month_start)
        WHERE (selected_couriers IS NULL OR c.courier_id = ANY(selected_couriers))
          AND c.hire_date < next_month AND (c.dismissal_date IS NULL OR c.dismissal_date >= month_start)
    ), paid AS (
        INSERT INTO courier_pay(year, month, courier_id, amount, coefficient_used)
        SELECT extract(year FROM month_start), extract(month FROM month_start), courier_id, round(fees * applied, 2), applied
        FROM payroll ON CONFLICT (year, month, courier_id) DO UPDATE SET amount = excluded.amount
    )
    UPDATE courier c SET coefficient = p.upcoming FROM payroll p WHERE p.courier_id = c.courier_id
      AND (c.dismissal_date IS NULL OR c.dismissal_date >= next_month);
END $$;

CREATE PROCEDURE courier_salary() LANGUAGE plpgsql SET search_path = pg_catalog, ozerova_food AS $$
BEGIN
    CALL settle_month(date_trunc('month', current_date)::date, NULL);
END $$;
COMMIT;
