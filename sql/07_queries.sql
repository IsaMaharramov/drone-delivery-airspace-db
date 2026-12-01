SET search_path = drone_ops, public;

SELECT hub_code, name, district, pad_count, opened_on
FROM hub
ORDER BY opened_on, hub_code;

SELECT manufacturer, model_name, max_payload_kg, max_range_km, cruise_speed_kmh
FROM drone_model
ORDER BY max_range_km DESC;

SELECT DISTINCT district
FROM delivery_address
ORDER BY district;

SELECT order_id, created_at, priority, status, price_azn
FROM delivery_order
WHERE priority IN ('express', 'medical')
  AND price_azn > 6
  AND created_at >= now() - interval '7 days'
ORDER BY created_at DESC;

SELECT serial_no, status, battery_health
FROM drone
WHERE battery_health < 85
  AND status <> 'retired'
ORDER BY battery_health, serial_no;

SELECT customer_id, label, street, district, drop_method
FROM delivery_address
WHERE drop_method = 'rooftop_pad'
  AND district IN ('Nasimi', 'Narimanov')
  AND street ILIKE '%ave.%'
ORDER BY district, street
LIMIT 20;

SELECT flight_id, drone_id, planned_departure, abort_reason
FROM flight
WHERE status = 'aborted'
  AND planned_departure BETWEEN now() - interval '30 days' AND now()
  AND (abort_reason ILIKE '%battery%' OR abort_reason ILIKE '%wind%')
ORDER BY planned_departure DESC;

SELECT f.flight_id, f.status, d.serial_no, m.model_name, e.full_name AS operator_name, c.full_name AS customer_name
FROM flight f
JOIN drone d          ON d.drone_id = f.drone_id
JOIN drone_model m    ON m.model_id = d.model_id
JOIN employee e       ON e.employee_id = f.operator_id
JOIN delivery_order o ON o.order_id = f.order_id
JOIN customer c       ON c.customer_id = o.customer_id
WHERE f.status IN ('planned', 'in_progress')
ORDER BY f.planned_departure;

SELECT d.serial_no, d.status, count(f.flight_id) AS flights_last_7_days
FROM drone d
LEFT JOIN flight f
       ON f.drone_id = d.drone_id
      AND f.planned_departure >= now() - interval '7 days'
GROUP BY d.drone_id, d.serial_no, d.status
ORDER BY flights_last_7_days, d.serial_no;

SELECT a.hub_code AS from_hub,
       b.hub_code AS to_hub,
       c.altitude_m,
       r.altitude_m AS reverse_altitude_m,
       c.is_active,
       r.is_active  AS reverse_is_active
FROM air_corridor c
JOIN hub a ON a.hub_id = c.from_hub_id
JOIN hub b ON b.hub_id = c.to_hub_id
LEFT JOIN air_corridor r
       ON r.from_hub_id = c.to_hub_id
      AND r.to_hub_id = c.from_hub_id
WHERE c.from_hub_id < c.to_hub_id
ORDER BY from_hub, to_hub;

WITH this_week AS (
    SELECT operator_id, count(*) AS flights
    FROM flight
    WHERE planned_departure >= date_trunc('week', now())
    GROUP BY operator_id
),
last_week AS (
    SELECT operator_id, count(*) AS flights
    FROM flight
    WHERE planned_departure >= date_trunc('week', now()) - interval '1 week'
      AND planned_departure <  date_trunc('week', now())
    GROUP BY operator_id
)
SELECT e.full_name,
       COALESCE(t.flights, 0) AS flights_this_week,
       COALESCE(l.flights, 0) AS flights_last_week
FROM this_week t
FULL OUTER JOIN last_week l ON l.operator_id = t.operator_id
JOIN employee e ON e.employee_id = COALESCE(t.operator_id, l.operator_id)
ORDER BY flights_this_week, e.full_name;

SELECT o.order_id, c.full_name, a.district, p.description, p.weight_kg, m.model_name, f.delivered_at
FROM delivery_order o
JOIN customer c         ON c.customer_id = o.customer_id
JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
JOIN package p          ON p.order_id = o.order_id
JOIN flight f           ON f.order_id = o.order_id AND f.status = 'completed'
JOIN drone d            ON d.drone_id = f.drone_id
JOIN drone_model m      ON m.model_id = d.model_id
WHERE o.priority = 'medical'
  AND f.delivered_at >= now() - interval '3 days'
ORDER BY f.delivered_at DESC;

SELECT count(*) AS orders,
       count(*) FILTER (WHERE status = 'delivered') AS delivered,
       round(100.0 * count(*) FILTER (WHERE status = 'delivered') / count(*), 2) AS delivered_pct,
       sum(price_azn) FILTER (WHERE status = 'delivered') AS revenue_azn,
       round(avg(price_azn), 2) AS avg_price_azn,
       min(created_at)::date AS first_day,
       max(created_at)::date AS last_day
FROM delivery_order;

SELECT m.model_name,
       count(*) AS completed_flights,
       round(avg(extract(epoch FROM f.landed_at - f.departed_at) / 60)::numeric, 1) AS avg_flight_minutes,
       round(avg(distance_km(h.latitude, h.longitude, a.latitude, a.longitude)), 2) AS avg_one_way_km,
       max(distance_km(h.latitude, h.longitude, a.latitude, a.longitude)) AS longest_one_way_km
FROM flight f
JOIN drone d            ON d.drone_id = f.drone_id
JOIN drone_model m      ON m.model_id = d.model_id
JOIN delivery_order o   ON o.order_id = f.order_id
JOIN hub h              ON h.hub_id = o.origin_hub_id
JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
WHERE f.status = 'completed'
GROUP BY m.model_name
ORDER BY avg_flight_minutes;

SELECT h.hub_code,
       count(*) AS flights,
       count(*) FILTER (WHERE f.status = 'aborted') AS aborted,
       round(100.0 * count(*) FILTER (WHERE f.status = 'aborted') / count(*), 2) AS abort_pct,
       count(*) FILTER (WHERE f.abort_reason = 'Wind gusts above operating limit') AS wind_aborts
FROM flight f
JOIN delivery_order o ON o.order_id = f.order_id
JOIN hub h            ON h.hub_id = o.origin_hub_id
WHERE f.status IN ('completed', 'aborted')
GROUP BY h.hub_code
HAVING 100.0 * count(*) FILTER (WHERE f.status = 'aborted') / count(*) > 5
ORDER BY abort_pct DESC;

SELECT c.customer_id, c.full_name, count(*) AS delivered_orders, sum(o.price_azn) AS total_spent_azn
FROM customer c
JOIN delivery_order o ON o.customer_id = c.customer_id
WHERE o.status = 'delivered'
GROUP BY c.customer_id, c.full_name
HAVING count(*) >= 18
ORDER BY total_spent_azn DESC;

SELECT extract(hour FROM created_at AT TIME ZONE 'Asia/Baku') AS hour_of_day,
       count(*) AS orders,
       round(avg(price_azn), 2) AS avg_price_azn
FROM delivery_order
GROUP BY hour_of_day
HAVING count(*) > 1400
ORDER BY orders DESC;

SELECT order_id, priority, created_at, price_azn
FROM delivery_order
WHERE price_azn > (SELECT 1.8 * avg(price_azn) FROM delivery_order)
ORDER BY price_azn DESC
LIMIT 15;

SELECT customer_id, full_name, phone
FROM customer
WHERE customer_id IN (SELECT customer_id
                      FROM delivery_order
                      WHERE priority = 'medical'
                        AND created_at >= now() - interval '14 days')
ORDER BY full_name;

SELECT c.customer_id, c.full_name, c.registered_at::date
FROM customer c
WHERE NOT EXISTS (SELECT 1
                  FROM delivery_order o
                  WHERE o.customer_id = c.customer_id)
ORDER BY c.registered_at;

SELECT h.hub_code,
       (SELECT max(o.price_azn)
        FROM delivery_order o
        WHERE o.origin_hub_id = h.hub_id
          AND o.status = 'delivered') AS most_expensive_delivery,
       (SELECT count(*)
        FROM drone d
        WHERE d.home_hub_id = h.hub_id
          AND d.status = 'available') AS drones_available_now
FROM hub h
ORDER BY h.hub_code;

SELECT daily.hub_code,
       round(avg(daily.orders), 1) AS avg_orders_per_day,
       max(daily.orders) AS busiest_day_orders
FROM (SELECT h.hub_code,
             (o.created_at AT TIME ZONE 'Asia/Baku')::date AS day,
             count(*) AS orders
      FROM delivery_order o
      JOIN hub h ON h.hub_id = o.origin_hub_id
      GROUP BY h.hub_code, day) AS daily
GROUP BY daily.hub_code
ORDER BY avg_orders_per_day DESC;

SELECT o.order_id, order_weight_kg(o.order_id) AS weight_kg
FROM delivery_order o
WHERE o.status = 'pending'
  AND order_weight_kg(o.order_id) > ALL (SELECT max_payload_kg FROM drone_model);

WITH monthly AS (
    SELECT h.hub_code,
           date_trunc('month', o.created_at AT TIME ZONE 'Asia/Baku')::date AS month,
           sum(o.price_azn) AS revenue_azn
    FROM delivery_order o
    JOIN hub h ON h.hub_id = o.origin_hub_id
    WHERE o.status = 'delivered'
    GROUP BY h.hub_code, month
)
SELECT hub_code,
       month,
       revenue_azn,
       revenue_azn - LAG(revenue_azn) OVER w AS change_azn,
       round(100.0 * (revenue_azn / LAG(revenue_azn) OVER w - 1), 1) AS change_pct
FROM monthly
WINDOW w AS (PARTITION BY hub_code ORDER BY month)
ORDER BY hub_code, month;

WITH spend AS (
    SELECT a.district, c.customer_id, c.full_name, sum(o.price_azn) AS spent_azn
    FROM delivery_order o
    JOIN customer c         ON c.customer_id = o.customer_id
    JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
    WHERE o.status = 'delivered'
    GROUP BY a.district, c.customer_id, c.full_name
),
ranked AS (
    SELECT s.*, RANK() OVER (PARTITION BY s.district ORDER BY s.spent_azn DESC) AS place
    FROM spend s
)
SELECT district, place, full_name, spent_azn
FROM ranked
WHERE place <= 3
ORDER BY district, place;

SELECT day,
       revenue_azn,
       sum(revenue_azn) OVER (ORDER BY day) AS running_total_azn,
       round(avg(revenue_azn) OVER (ORDER BY day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 2) AS moving_avg_7d
FROM (SELECT (created_at AT TIME ZONE 'Asia/Baku')::date AS day,
             sum(price_azn) AS revenue_azn
      FROM delivery_order
      WHERE status = 'delivered'
        AND created_at >= now() - interval '14 days'
      GROUP BY day) AS d
ORDER BY day;

WITH ordered AS (
    SELECT d.serial_no,
           f.flight_id,
           f.departed_at,
           LAG(f.landed_at) OVER (PARTITION BY f.drone_id ORDER BY f.departed_at) AS previous_landing
    FROM flight f
    JOIN drone d ON d.drone_id = f.drone_id
    WHERE f.departed_at IS NOT NULL
)
SELECT serial_no,
       flight_id,
       previous_landing,
       departed_at,
       round(extract(epoch FROM departed_at - previous_landing) / 60, 1) AS turnaround_minutes
FROM ordered
WHERE departed_at - previous_landing < interval '90 minutes'
ORDER BY turnaround_minutes
LIMIT 15;

WITH RECURSIVE route AS (
    SELECT c.to_hub_id AS at_hub,
           ARRAY[c.from_hub_id, c.to_hub_id] AS path,
           1 AS hops
    FROM air_corridor c
    WHERE c.is_active
      AND c.from_hub_id = (SELECT hub_id FROM hub WHERE hub_code = 'BIN')
    UNION ALL
    SELECT c.to_hub_id,
           r.path || c.to_hub_id,
           r.hops + 1
    FROM route r
    JOIN air_corridor c ON c.from_hub_id = r.at_hub AND c.is_active
    WHERE c.to_hub_id <> ALL (r.path)
      AND r.hops < 5
)
SELECT r.hops,
       (SELECT string_agg(h.hub_code, ' -> ' ORDER BY p.pos)
        FROM unnest(r.path) WITH ORDINALITY AS p (hub_id, pos)
        JOIN hub h ON h.hub_id = p.hub_id) AS route
FROM route r
WHERE r.at_hub = (SELECT hub_id FROM hub WHERE hub_code = 'SBN')
ORDER BY r.hops;

SELECT * FROM best_routes('BIN', 'SBN');

SELECT t.flight_id, d.serial_no, t.recorded_at, t.altitude_m, z.name AS zone, z.max_altitude_m
FROM telemetry t
JOIN flight f        ON f.flight_id = t.flight_id
JOIN drone d         ON d.drone_id = f.drone_id
JOIN airspace_zone z ON t.latitude  BETWEEN z.min_lat AND z.max_lat
                    AND t.longitude BETWEEN z.min_lon AND z.max_lon
                    AND t.recorded_at >= z.active_from
                    AND (z.active_until IS NULL OR t.recorded_at < z.active_until)
WHERE z.zone_type = 'no_fly'
   OR t.altitude_m > z.max_altitude_m
ORDER BY t.recorded_at;

SELECT COALESCE(h.hub_code, 'ALL') AS hub,
       count(*) FILTER (WHERE o.priority = 'standard') AS standard,
       count(*) FILTER (WHERE o.priority = 'express')  AS express,
       count(*) FILTER (WHERE o.priority = 'medical')  AS medical,
       count(*) AS total
FROM delivery_order o
JOIN hub h ON h.hub_id = o.origin_hub_id
GROUP BY ROLLUP (h.hub_code)
ORDER BY h.hub_code NULLS LAST;

SELECT h.hub_code,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM f.delivered_at - o.created_at) / 60))::numeric, 1) AS median_minutes,
       round((percentile_cont(0.9) WITHIN GROUP (ORDER BY extract(epoch FROM f.delivered_at - o.created_at) / 60))::numeric, 1) AS p90_minutes
FROM flight f
JOIN delivery_order o ON o.order_id = f.order_id
JOIN hub h            ON h.hub_id = o.origin_hub_id
WHERE f.status = 'completed'
GROUP BY h.hub_code
ORDER BY median_minutes;

SELECT f.flight_id, d.serial_no, t.recorded_at, t.altitude_m, t.speed_kmh, t.battery_pct
FROM flight f
JOIN drone d ON d.drone_id = f.drone_id
CROSS JOIN LATERAL (
    SELECT tl.recorded_at, tl.altitude_m, tl.speed_kmh, tl.battery_pct
    FROM telemetry tl
    WHERE tl.flight_id = f.flight_id
    ORDER BY tl.recorded_at DESC
    LIMIT 3
) AS t
WHERE f.status = 'in_progress'
ORDER BY f.flight_id, t.recorded_at DESC;

SELECT t.flight_id,
       f.abort_reason,
       min(t.battery_pct) AS lowest_battery_pct,
       min(t.recorded_at) AS first_alert_at
FROM telemetry t
JOIN flight f ON f.flight_id = t.flight_id
WHERE t.recorded_at >= now() - interval '30 days'
  AND t.battery_pct < 20
GROUP BY t.flight_id, f.abort_reason
ORDER BY lowest_battery_pct;

SELECT serial_no, hub_code, status, hours_since_inspection, dispatch_blocker
FROM v_fleet_status
WHERE status <> 'retired'
  AND hours_since_inspection >= 5
ORDER BY hours_since_inspection DESC;

SELECT a.label, a.street, h.hub_code,
       distance_km(a.latitude, a.longitude, h.latitude, h.longitude) AS km
FROM delivery_address a
CROSS JOIN hub h
WHERE a.customer_id = (SELECT customer_id FROM customer WHERE email = 'kamala.rahimova@example.com')
ORDER BY km
LIMIT 3;

SELECT e.employee_id, e.full_name, o.license_expires_on
FROM operator o
JOIN employee e ON e.employee_id = o.employee_id
WHERE o.employee_id IN (SELECT employee_id FROM operator
                        EXCEPT
                        SELECT operator_id FROM flight
                        WHERE planned_departure >= now() - interval '7 days')
ORDER BY e.employee_id;
