SET search_path = drone_ops, public;

CREATE OR REPLACE VIEW v_fleet_status AS
SELECT d.drone_id,
       d.serial_no,
       m.manufacturer || ' ' || m.model_name AS model,
       h.hub_code,
       d.status,
       d.battery_health,
       hours_since_maintenance(d.drone_id) AS hours_since_inspection,
       drone_dispatch_problem(d.drone_id)  AS dispatch_blocker,
       (SELECT count(*)
        FROM flight f
        WHERE f.drone_id = d.drone_id
          AND f.status = 'completed') AS completed_flights
FROM drone d
JOIN drone_model m ON m.model_id = d.model_id
JOIN hub h         ON h.hub_id = d.home_hub_id;

CREATE OR REPLACE VIEW v_active_flights AS
SELECT f.flight_id,
       f.status,
       f.planned_departure,
       f.departed_at,
       d.serial_no AS drone,
       e.full_name AS operator_name,
       o.order_id,
       o.priority,
       c.full_name AS customer_name,
       a.district  AS destination_district,
       distance_km(h.latitude, h.longitude, a.latitude, a.longitude) AS distance_km,
       t.recorded_at AS last_seen_at,
       t.latitude    AS last_latitude,
       t.longitude   AS last_longitude,
       t.altitude_m  AS last_altitude_m,
       t.battery_pct AS last_battery_pct
FROM flight f
JOIN drone d            ON d.drone_id = f.drone_id
JOIN employee e         ON e.employee_id = f.operator_id
JOIN delivery_order o   ON o.order_id = f.order_id
JOIN hub h              ON h.hub_id = o.origin_hub_id
JOIN customer c         ON c.customer_id = o.customer_id
JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
LEFT JOIN LATERAL (
    SELECT tl.recorded_at, tl.latitude, tl.longitude, tl.altitude_m, tl.battery_pct
    FROM telemetry tl
    WHERE tl.flight_id = f.flight_id
    ORDER BY tl.recorded_at DESC
    LIMIT 1
) AS t ON true
WHERE f.status IN ('planned', 'in_progress');

CREATE OR REPLACE VIEW v_order_details AS
SELECT o.order_id,
       o.created_at,
       o.status,
       o.priority,
       c.customer_id,
       c.full_name AS customer_name,
       c.phone,
       a.label     AS address_label,
       a.street,
       a.district,
       h.hub_code  AS origin_hub,
       distance_km(h.latitude, h.longitude, a.latitude, a.longitude) AS distance_km,
       p.package_count,
       p.total_weight_kg,
       o.price_azn
FROM delivery_order o
JOIN customer c         ON c.customer_id = o.customer_id
JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
JOIN hub h              ON h.hub_id = o.origin_hub_id
JOIN (SELECT order_id, count(*) AS package_count, sum(weight_kg) AS total_weight_kg
      FROM package
      GROUP BY order_id) AS p ON p.order_id = o.order_id;

CREATE OR REPLACE VIEW v_hub_daily_stats AS
SELECT h.hub_code,
       (o.created_at AT TIME ZONE 'Asia/Baku')::date AS day,
       count(*) AS orders,
       count(*) FILTER (WHERE o.status = 'delivered') AS delivered,
       count(*) FILTER (WHERE o.status = 'failed')    AS failed,
       count(*) FILTER (WHERE o.status = 'cancelled') AS cancelled,
       round(avg(extract(epoch FROM f.delivered_at - o.created_at) / 60)::numeric, 1) AS avg_minutes_to_door,
       COALESCE(sum(o.price_azn) FILTER (WHERE o.status = 'delivered'), 0) AS revenue_azn
FROM delivery_order o
JOIN hub h         ON h.hub_id = o.origin_hub_id
LEFT JOIN flight f ON f.order_id = o.order_id AND f.status = 'completed'
GROUP BY h.hub_code, (o.created_at AT TIME ZONE 'Asia/Baku')::date;

CREATE OR REPLACE VIEW v_airspace_now AS
SELECT z.zone_id,
       z.name,
       z.zone_type,
       z.authority,
       z.max_altitude_m,
       z.active_from,
       z.active_until,
       round(distance_km(z.min_lat, z.min_lon, z.min_lat, z.max_lon)
           * distance_km(z.min_lat, z.min_lon, z.max_lat, z.min_lon), 2) AS area_km2
FROM airspace_zone z
WHERE now() >= z.active_from
  AND (z.active_until IS NULL OR now() < z.active_until);
