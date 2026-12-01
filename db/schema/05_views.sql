-- 05_views.sql
-- FOOD-108. how_much_money — отчёт «сколько денег» по месяцам.
-- BR-11.9: месяцы от первого до последнего доставленного заказа, включая
--          месяцы без заказов (с нулевыми суммами); серия строится
--          рекурсивным CTE, «комиссия за предыдущий месяц» — через LAG.

SET search_path TO grizhelyuk_food, exts;

CREATE OR REPLACE VIEW how_much_money AS
WITH RECURSIVE bounds AS (
    SELECT date_trunc('month', min(o.order_timestamp)) AS m_start,
           date_trunc('month', max(o.order_timestamp)) AS m_end
    FROM "order" o
    WHERE o.status = 'доставлен'
),
months AS (
    SELECT b.m_start AS m
    FROM bounds b
    WHERE b.m_start IS NOT NULL
    UNION ALL
    SELECT (m.m + interval '1 month')
    FROM months m
    JOIN bounds b ON true
    WHERE m.m + interval '1 month' <= b.m_end
),
order_agg AS (
    SELECT date_trunc('month', o.order_timestamp) AS m,
           sum(o.order_amount)  AS sum_no_commission,
           sum(o.total_amount)  AS sum_with_commission,
           sum(o.commission)    AS commission
    FROM "order" o
    WHERE o.status = 'доставлен'
    GROUP BY 1
),
pay_agg AS (
    SELECT make_date(cp.year, cp.month, 1)::timestamp AS m,
           sum(cp.amount) AS courier_pay
    FROM courier_pay cp
    GROUP BY 1
),
joined AS (
    SELECT m.m,
           coalesce(oa.sum_no_commission, 0)::numeric  AS sum_no_commission,
           coalesce(oa.sum_with_commission, 0)::numeric AS sum_with_commission,
           coalesce(oa.commission, 0)::numeric          AS commission,
           coalesce(pa.courier_pay, 0)::numeric         AS courier_pay
    FROM months m
    LEFT JOIN order_agg oa ON oa.m = m.m
    LEFT JOIN pay_agg   pa ON pa.m = m.m
)
SELECT to_char(j.m, 'YYYY-MM')                       AS year_month,
       j.sum_no_commission,
       j.sum_with_commission,
       j.commission,
       lag(j.commission) OVER (ORDER BY j.m)         AS prev_commission,
       j.commission - lag(j.commission) OVER (ORDER BY j.m) AS commission_diff,
       j.courier_pay,
       j.commission - j.courier_pay                  AS net_profit
FROM joined j
ORDER BY j.m;
