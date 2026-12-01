SET search_path = drone_ops, public;

DROP INDEX IF EXISTS idx_order_customer_created;
DROP INDEX IF EXISTS idx_order_hub_created;
DROP INDEX IF EXISTS idx_order_pending_queue;
DROP INDEX IF EXISTS idx_package_order;
DROP INDEX IF EXISTS idx_flight_drone_departure;
DROP INDEX IF EXISTS idx_flight_operator_live;
DROP INDEX IF EXISTS idx_telemetry_low_battery;
DROP INDEX IF EXISTS idx_maintenance_drone_closed;
ANALYZE;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, status, price_azn
FROM delivery_order
WHERE customer_id = 1234
ORDER BY created_at DESC;

CREATE INDEX idx_order_customer_created ON delivery_order (customer_id, created_at DESC);
ANALYZE delivery_order;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, created_at, status, price_azn
FROM delivery_order
WHERE customer_id = 1234
ORDER BY created_at DESC;

EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_order_details WHERE order_id = 15000;

CREATE INDEX idx_package_order ON package (order_id);
ANALYZE package;

EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_order_details WHERE order_id = 15000;

EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_fleet_status;

CREATE INDEX idx_flight_drone_departure ON flight (drone_id, departed_at);
CREATE INDEX idx_maintenance_drone_closed ON maintenance_record (drone_id, closed_at);
ANALYZE flight;
ANALYZE maintenance_record;

EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM v_fleet_status;

EXPLAIN (ANALYZE, BUFFERS)
SELECT t.flight_id, min(t.battery_pct) AS lowest_battery_pct, min(t.recorded_at) AS first_alert_at
FROM telemetry t
WHERE t.recorded_at >= now() - interval '30 days'
  AND t.battery_pct < 20
GROUP BY t.flight_id;

CREATE INDEX idx_telemetry_low_battery ON telemetry (recorded_at) WHERE battery_pct < 20;
ANALYZE telemetry;

EXPLAIN (ANALYZE, BUFFERS)
SELECT t.flight_id, min(t.battery_pct) AS lowest_battery_pct, min(t.recorded_at) AS first_alert_at
FROM telemetry t
WHERE t.recorded_at >= now() - interval '30 days'
  AND t.battery_pct < 20
GROUP BY t.flight_id;

EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.origin_hub_id, o.price_azn
FROM delivery_order o
WHERE o.created_at >= now() - interval '7 days'
  AND o.price_azn > (SELECT avg(o2.price_azn)
                     FROM delivery_order o2
                     WHERE o2.origin_hub_id = o.origin_hub_id
                       AND o2.created_at >= now() - interval '7 days');

EXPLAIN (ANALYZE, BUFFERS)
WITH recent AS (
    SELECT o.order_id, o.origin_hub_id, o.price_azn,
           avg(o.price_azn) OVER (PARTITION BY o.origin_hub_id) AS hub_avg
    FROM delivery_order o
    WHERE o.created_at >= now() - interval '7 days'
)
SELECT order_id, origin_hub_id, price_azn
FROM recent
WHERE price_azn > hub_avg;

CREATE INDEX idx_order_hub_created ON delivery_order (origin_hub_id, created_at);
ANALYZE delivery_order;

EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.origin_hub_id, o.price_azn
FROM delivery_order o
WHERE o.created_at >= now() - interval '7 days'
  AND o.price_azn > (SELECT avg(o2.price_azn)
                     FROM delivery_order o2
                     WHERE o2.origin_hub_id = o.origin_hub_id
                       AND o2.created_at >= now() - interval '7 days');

CREATE INDEX idx_order_pending_queue ON delivery_order (origin_hub_id, created_at) WHERE status = 'pending';
CREATE INDEX idx_flight_operator_live ON flight (operator_id) WHERE status IN ('planned', 'in_progress');
ANALYZE delivery_order;
ANALYZE flight;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, priority, created_at
FROM delivery_order
WHERE origin_hub_id = 2
  AND status = 'pending'
ORDER BY created_at;

CREATE INDEX idx_order_status_demo ON delivery_order (status);
ANALYZE delivery_order;

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, price_azn
FROM delivery_order
WHERE status = 'delivered';

EXPLAIN (ANALYZE, BUFFERS)
SELECT order_id, price_azn
FROM delivery_order
WHERE status = 'failed';

DROP INDEX idx_order_status_demo;

SELECT s.indexrelname AS index_name,
       s.relname AS table_name,
       pg_size_pretty(pg_relation_size(s.indexrelid)) AS index_size,
       pg_size_pretty(pg_relation_size(s.relid)) AS table_size
FROM pg_stat_user_indexes s
WHERE s.schemaname = 'drone_ops'
ORDER BY pg_relation_size(s.indexrelid) DESC;

CREATE TEMP TABLE telemetry_copy (LIKE telemetry);

EXPLAIN (ANALYZE)
INSERT INTO telemetry_copy SELECT * FROM telemetry;

TRUNCATE telemetry_copy;
CREATE INDEX ON telemetry_copy (flight_id, recorded_at);
CREATE INDEX ON telemetry_copy (recorded_at);
CREATE INDEX ON telemetry_copy (battery_pct);

EXPLAIN (ANALYZE)
INSERT INTO telemetry_copy SELECT * FROM telemetry;

DROP TABLE telemetry_copy;
