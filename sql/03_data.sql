SET search_path = drone_ops, public;
SELECT setseed(0.2026);

INSERT INTO hub (hub_code, name, district, latitude, longitude, pad_count, opened_on) VALUES
    ('SAB', 'Sabail Waterfront Hub', 'Sabail',    40.360200, 49.835100,  6, '2025-03-01'),
    ('NAS', 'Nasimi Central Hub',    'Nasimi',    40.385400, 49.825300, 10, '2025-03-01'),
    ('YAS', 'Yasamal Hillside Hub',  'Yasamal',   40.380100, 49.795200,  6, '2025-04-15'),
    ('NAR', 'Narimanov Hub',         'Narimanov', 40.405300, 49.870400,  8, '2025-05-10'),
    ('KHA', 'Khatai Hub',            'Khatai',    40.390200, 49.905100,  8, '2025-06-01'),
    ('NIZ', 'Nizami Hub',            'Nizami',    40.400100, 49.940300,  5, '2025-09-01'),
    ('BIN', 'Binagadi Hub',          'Binagadi',  40.460200, 49.825500,  4, '2025-11-20'),
    ('SBN', 'Sabunchu Hub',          'Sabunchu',  40.445100, 49.945200,  4, '2026-02-01');

INSERT INTO drone_model (manufacturer, model_name, max_payload_kg, max_range_km, cruise_speed_kmh, battery_wh) VALUES
    ('AeroLift',         'AL-4 Courier',      2.50, 25.0, 54.0,  480),
    ('AeroLift',         'AL-6 Heavy',        6.00, 22.0, 48.0,  900),
    ('SkyCourier',       'SC-X8',             4.00, 30.0, 60.0,  720),
    ('NordWing',         'NW-V2 Hybrid VTOL', 3.00, 60.0, 90.0, 1100),
    ('Caspian Robotics', 'CR Medic',          2.00, 40.0, 72.0,  650);

INSERT INTO airspace_zone (name, zone_type, authority, min_lat, max_lat, min_lon, max_lon, max_altitude_m, active_from, active_until) VALUES
    ('GYD airport control zone', 'no_fly', 'Civil Aviation Authority',
        40.440000, 40.495000, 49.990000, 50.110000, NULL, '2020-01-01', NULL),
    ('Zabrat airfield', 'no_fly', 'Civil Aviation Authority',
        40.475000, 40.500000, 49.930000, 49.965000, NULL, '2020-01-01', NULL),
    ('Government quarter', 'no_fly', 'State Protection Service',
        40.366000, 40.372000, 49.838000, 49.848000, NULL, '2024-01-01', NULL),
    ('Seaside boulevard height limit', 'altitude_cap', 'City Executive Authority',
        40.355000, 40.372000, 49.830000, 49.880000, 60, '2025-01-01', NULL),
    ('Bibiheybat oil field height limit', 'altitude_cap', 'Oil Field Safety Office',
        40.300000, 40.330000, 49.800000, 49.850000, 50, '2025-01-01', NULL),
    ('Olympic Stadium match (past)', 'no_fly', 'Event Security Office',
        40.426000, 40.434000, 49.912000, 49.926000, NULL,
        date_trunc('day', now()) - interval '20 days' + interval '17 hours',
        date_trunc('day', now()) - interval '20 days' + interval '23 hours'),
    ('Olympic Stadium match (upcoming)', 'no_fly', 'Event Security Office',
        40.426000, 40.434000, 49.912000, 49.926000, NULL,
        date_trunc('day', now()) + interval '1 day 17 hours',
        date_trunc('day', now()) + interval '1 day 23 hours'),
    ('National Flag Square ceremony', 'no_fly', 'Event Security Office',
        40.341000, 40.348000, 49.835000, 49.848000, NULL,
        now() - interval '2 hours',
        now() + interval '6 hours');

INSERT INTO air_corridor (from_hub_id, to_hub_id, altitude_m, is_active)
SELECT a.hub_id, b.hub_id, v.altitude_m, v.is_active
FROM (VALUES
        ('SAB', 'NAS',  80, true),  ('NAS', 'SAB', 100, true),
        ('NAS', 'YAS',  80, true),  ('YAS', 'NAS', 100, true),
        ('SAB', 'YAS',  90, true),  ('YAS', 'SAB', 110, true),
        ('NAS', 'NAR',  80, true),  ('NAR', 'NAS', 100, true),
        ('NAR', 'KHA',  80, true),  ('KHA', 'NAR', 100, true),
        ('SAB', 'KHA',  90, true),  ('KHA', 'SAB', 110, true),
        ('KHA', 'NIZ',  80, true),  ('NIZ', 'KHA', 100, true),
        ('NAR', 'BIN',  90, true),  ('BIN', 'NAR', 110, true),
        ('YAS', 'BIN',  80, true),  ('BIN', 'YAS', 100, true),
        ('NIZ', 'SBN',  80, true),  ('SBN', 'NIZ', 100, true),
        ('NAR', 'SBN',  90, false), ('SBN', 'NAR', 110, true)
     ) AS v (from_code, to_code, altitude_m, is_active)
JOIN hub a ON a.hub_code = v.from_code
JOIN hub b ON b.hub_code = v.to_code;

INSERT INTO drone (serial_no, model_id, home_hub_id, status, battery_health, commissioned_on)
SELECT 'DR-' || h.hub_code || '-' || lpad(i::text, 2, '0'),
       (SELECT model_id FROM drone_model WHERE model_name =
            CASE WHEN i <= 3 THEN 'AL-4 Courier'
                 WHEN i <= 5 THEN 'SC-X8'
                 WHEN i = 6  THEN 'AL-6 Heavy'
                 WHEN i = 7  THEN 'NW-V2 Hybrid VTOL'
                 ELSE 'CR Medic' END),
       h.hub_id,
       'available',
       100,
       current_date - 200 - (h.hub_id * 7 + i * 3)
FROM hub h
CROSS JOIN generate_series(1, 8) AS i
ORDER BY h.hub_id, i;

INSERT INTO drone (serial_no, model_id, home_hub_id, status, battery_health, commissioned_on)
SELECT 'DR-BIN-09', m.model_id, h.hub_id, 'retired', 41.50, '2025-11-25'
FROM drone_model m, hub h
WHERE m.model_name = 'AL-4 Courier' AND h.hub_code = 'BIN';

INSERT INTO employee (full_name, email, phone, hub_id, role, hired_on)
SELECT n.first_name || ' ' || n.last_name || CASE WHEN n.female THEN 'a' ELSE '' END,
       lower(n.first_name) || '.' || lower(n.last_name) || CASE WHEN n.female THEN 'a' ELSE '' END || '@dronenet.example.com',
       '+99455' || lpad((2000000 + s.rn * 113)::text, 7, '0'),
       s.hub_id,
       s.role,
       s.opened_on - 30 + s.k * 9
FROM (
    SELECT row_number() OVER (ORDER BY h.hub_id, k) AS rn,
           h.hub_id, h.opened_on, k,
           CASE WHEN k <= 3 THEN 'operator' ELSE 'technician' END AS role
    FROM hub h
    CROSS JOIN generate_series(1, 5) AS k
) AS s
CROSS JOIN LATERAL (
    SELECT (ARRAY['Aysel', 'Leyla', 'Nigar', 'Gunel', 'Sabina', 'Lala', 'Narmin', 'Aynur', 'Konul', 'Fidan',
                  'Murad', 'Elvin', 'Rashad', 'Orkhan', 'Farid', 'Kamran', 'Tural', 'Ilkin', 'Javid', 'Emil'])
               [1 + (s.rn - 1) % 20] AS first_name,
           (ARRAY['Aliyev', 'Mammadov', 'Hasanov', 'Huseynov', 'Guliyev', 'Ismayilov', 'Abbasov', 'Karimov',
                  'Rzayev', 'Jafarov', 'Babayev', 'Safarov', 'Najafov', 'Asgarov', 'Valiyev', 'Musayev',
                  'Ahmadov', 'Gasimov', 'Orujov', 'Bagirov'])
               [1 + ((s.rn - 1) * 3 + (s.rn - 1) / 20) % 20] AS last_name,
           (s.rn - 1) % 20 < 10 AS female
) AS n
ORDER BY s.rn;

INSERT INTO operator (employee_id, license_no, license_expires_on, max_concurrent_flights)
SELECT e.employee_id,
       'AZ-RPL-' || lpad(e.employee_id::text, 4, '0'),
       current_date + 120 + (e.employee_id * 37) % 600,
       CASE WHEN e.employee_id % 4 = 0 THEN 2 ELSE 3 END
FROM employee e
WHERE e.role = 'operator'
ORDER BY e.employee_id;

UPDATE operator
SET license_expires_on = current_date - 12
WHERE employee_id = (SELECT e.employee_id
                     FROM employee e
                     JOIN hub h ON h.hub_id = e.hub_id
                     WHERE h.hub_code = 'NAS' AND e.role = 'operator'
                     ORDER BY e.employee_id
                     OFFSET 2 LIMIT 1);

INSERT INTO technician (employee_id, certification_level, specialty)
SELECT e.employee_id,
       1 + e.employee_id % 3,
       (ARRAY['airframe', 'battery', 'avionics', 'motors'])[1 + e.employee_id % 4]
FROM employee e
WHERE e.role = 'technician'
ORDER BY e.employee_id;

WITH src AS MATERIALIZED (
    SELECT n,
           n % 2 = 0 AS female,
           floor(random() * 18)::int AS fi,
           floor(random() * 20)::int AS li,
           random() AS r
    FROM generate_series(1, 2400) AS n
)
INSERT INTO customer (full_name, email, phone, registered_at)
SELECT nm.first_name || ' ' || nm.last_name || CASE WHEN src.female THEN 'a' ELSE '' END,
       lower(nm.first_name) || '.' || lower(nm.last_name) || CASE WHEN src.female THEN 'a' ELSE '' END
           || src.n || '@example.com',
       '+99450' || lpad((1000000 + src.n * 37)::text, 7, '0'),
       date_trunc('day', now()) - interval '540 days' + src.r * interval '355 days' + (src.n % 600) * interval '1 minute'
FROM src
CROSS JOIN LATERAL (
    SELECT CASE WHEN src.female
                THEN (ARRAY['Aysel', 'Leyla', 'Nigar', 'Gunel', 'Sabina', 'Lala', 'Narmin', 'Aynur', 'Sevinj',
                            'Konul', 'Fidan', 'Ulviyya', 'Zahra', 'Samira', 'Shahla', 'Aytan', 'Nargiz', 'Ilaha'])[1 + src.fi]
                ELSE (ARRAY['Murad', 'Elvin', 'Rashad', 'Orkhan', 'Farid', 'Kamran', 'Tural', 'Ilkin', 'Javid',
                            'Emil', 'Ramil', 'Vugar', 'Anar', 'Nijat', 'Rauf', 'Kanan', 'Huseyn', 'Ali'])[1 + src.fi]
           END AS first_name,
           (ARRAY['Aliyev', 'Mammadov', 'Hasanov', 'Huseynov', 'Guliyev', 'Ismayilov', 'Abbasov', 'Karimov',
                  'Rzayev', 'Jafarov', 'Babayev', 'Safarov', 'Najafov', 'Asgarov', 'Valiyev', 'Musayev',
                  'Ahmadov', 'Gasimov', 'Orujov', 'Bagirov'])[1 + src.li] AS last_name
) AS nm
ORDER BY src.n;

WITH src AS MATERIALIZED (
    SELECT c.customer_id,
           a.address_no,
           (ARRAY['SAB', 'SAB', 'NAS', 'NAS', 'NAS', 'NAS', 'YAS', 'YAS', 'NAR',
                  'NAR', 'NAR', 'KHA', 'KHA', 'KHA', 'NIZ', 'NIZ', 'BIN', 'SBN'])[1 + floor(random() * 18)::int] AS hub_code,
           random() - 0.5 AS dlat,
           random() - 0.5 AS dlon,
           floor(random() * 16)::int AS street_no,
           1 + floor(random() * 160)::int AS house_no,
           floor(random() * 5)::int AS method_no
    FROM customer c
    JOIN generate_series(1, 2) AS a (address_no)
      ON a.address_no = 1 OR c.customer_id % 5 < 2
)
INSERT INTO delivery_address (customer_id, address_no, label, street, district, latitude, longitude, drop_method)
SELECT s.customer_id,
       s.address_no,
       CASE s.address_no WHEN 1 THEN 'Home' ELSE 'Office' END,
       (ARRAY['Nizami st.', 'Istiglaliyyat st.', 'Fuzuli st.', 'Azadlig ave.', 'Hasan Aliyev st.',
              'Tbilisi ave.', 'Babek ave.', 'Ataturk ave.', 'Samad Vurgun st.', 'Khatai ave.',
              'Neftchilar ave.', 'Inshaatchilar ave.', 'Matbuat ave.', 'Bakikhanov st.',
              'Rashid Behbudov st.', 'Gara Garayev ave.'])[1 + s.street_no] || ' ' || s.house_no,
       h.district,
       round((h.latitude + s.dlat * 0.040)::numeric, 6),
       round((h.longitude + s.dlon * 0.050)::numeric, 6),
       (ARRAY['rooftop_pad', 'yard', 'balcony_box', 'winch', 'winch'])[1 + s.method_no]
FROM src s
JOIN hub h ON h.hub_code = s.hub_code
ORDER BY s.customer_id, s.address_no;

UPDATE delivery_address a
SET latitude = z.min_lat - 0.0015
FROM airspace_zone z
WHERE z.zone_type = 'no_fly'
  AND a.latitude  BETWEEN z.min_lat AND z.max_lat
  AND a.longitude BETWEEN z.min_lon AND z.max_lon;

CREATE TEMP TABLE addr_pool AS
SELECT a.customer_id,
       a.address_no,
       h.hub_id,
       row_number() OVER (PARTITION BY h.hub_id ORDER BY a.customer_id, a.address_no) AS pool_no,
       count(*) OVER (PARTITION BY h.hub_id) AS pool_size,
       distance_km(h.latitude, h.longitude, a.latitude, a.longitude) AS dist_km
FROM delivery_address a
JOIN hub h ON h.district = a.district;

CREATE TEMP TABLE hub_fleet AS
SELECT d.home_hub_id AS hub_id,
       row_number() OVER (PARTITION BY d.home_hub_id ORDER BY d.serial_no) - 1 AS fleet_no,
       d.drone_id,
       m.max_payload_kg,
       m.max_range_km,
       m.cruise_speed_kmh
FROM drone d
JOIN drone_model m ON m.model_id = d.model_id
WHERE d.status <> 'retired';

CREATE TEMP TABLE hub_crew AS
SELECT e.hub_id,
       row_number() OVER (PARTITION BY e.hub_id ORDER BY e.employee_id) - 1 AS crew_no,
       o.employee_id,
       o.license_expires_on
FROM employee e
JOIN operator o ON o.employee_id = e.employee_id;

CREATE TEMP TABLE hub_tech AS
SELECT e.hub_id,
       row_number() OVER (PARTITION BY e.hub_id ORDER BY e.employee_id) - 1 AS tech_no,
       t.employee_id,
       t.specialty
FROM employee e
JOIN technician t ON t.employee_id = e.employee_id;

CREATE TEMP TABLE order_plan AS
WITH load AS (
    SELECT h.hub_id, h.hub_code, v.slots
    FROM hub h
    JOIN (VALUES ('NAS', 36), ('NAR', 30), ('KHA', 27), ('SAB', 22),
                 ('YAS', 20), ('NIZ', 17), ('BIN', 12), ('SBN', 12)) AS v (code, slots)
      ON v.code = h.hub_code
),
slot AS MATERIALIZED (
    SELECT l.hub_id,
           l.hub_code,
           d.day_no,
           s.slot_no,
           date_trunc('day', now()) - (180 - d.day_no) * interval '1 day'
               + interval '8 hours'
               + (s.slot_no + random() * 0.5) * (interval '14 hours' / l.slots) AS created_at,
           random() AS keep_r,
           random() AS addr_r,
           random() AS prio_r,
           random() AS outcome_r,
           random() AS reason_r,
           random() AS weight_r,
           random() AS count_r,
           random() AS delay_r
    FROM load l
    CROSS JOIN generate_series(0, 180) AS d (day_no)
    CROSS JOIN LATERAL generate_series(0, l.slots - 1) AS s (slot_no)
)
SELECT row_number() OVER (ORDER BY s.created_at, s.hub_id) AS plan_id,
       s.hub_id,
       s.hub_code,
       s.created_at,
       s.delay_r,
       p.customer_id,
       p.address_no,
       p.dist_km,
       f.drone_id,
       f.max_payload_kg,
       f.cruise_speed_kmh,
       c.employee_id AS operator_id,
       c.license_expires_on,
       CASE WHEN s.prio_r < 0.06 THEN 'medical'
            WHEN s.prio_r < 0.28 THEN 'express'
            ELSE 'standard' END AS priority,
       CASE WHEN s.outcome_r < 0.03 THEN 'cancelled'
            WHEN s.outcome_r < 0.03 + ab.p * 0.6 AND s.created_at < now() - interval '4 hours' THEN 'abort_retry'
            WHEN s.outcome_r < 0.03 + ab.p THEN 'abort_fail'
            ELSE 'delivered' END AS outcome,
       CASE WHEN s.hub_code = 'SAB' AND s.reason_r < 0.5 THEN 1
            ELSE 1 + floor(s.reason_r * 5)::int END AS reason_no,
       CASE WHEN s.prio_r < 0.06 THEN round((0.10 + s.weight_r * 1.10)::numeric, 2)
            ELSE round((0.15 + power(s.weight_r, 2) * (0.85 * f.max_payload_kg - 0.15))::numeric, 2) END AS total_weight,
       CASE WHEN s.count_r < 0.6 THEN 1 WHEN s.count_r < 0.9 THEN 2 ELSE 3 END AS n_packages
FROM slot s
JOIN addr_pool p ON p.hub_id = s.hub_id AND p.pool_no = 1 + floor(s.addr_r * p.pool_size)
JOIN hub_fleet f ON f.hub_id = s.hub_id AND f.fleet_no = s.slot_no % 8
JOIN hub_crew c  ON c.hub_id = s.hub_id AND c.crew_no = s.slot_no % 3
CROSS JOIN LATERAL (SELECT CASE WHEN s.hub_code = 'SAB' THEN 0.08 ELSE 0.035 END AS p) AS ab
WHERE s.keep_r < (0.70 + 0.25 * s.day_no / 180.0)
                 * CASE WHEN extract(hour FROM s.created_at) IN (11, 12, 13, 18, 19, 20) THEN 1.0 ELSE 0.72 END
                 * CASE WHEN extract(isodow FROM s.created_at) IN (5, 6) THEN 1.0 ELSE 0.88 END
  AND s.created_at < now() - interval '75 minutes';

UPDATE order_plan op
SET operator_id = c0.employee_id
FROM hub_crew c0
WHERE c0.hub_id = op.hub_id
  AND c0.crew_no = 0
  AND op.created_at::date >= op.license_expires_on;

UPDATE order_plan
SET n_packages = 1
WHERE total_weight < 0.30;

INSERT INTO delivery_order (order_id, customer_id, address_no, origin_hub_id, priority, status, created_at, price_azn)
OVERRIDING SYSTEM VALUE
SELECT plan_id,
       customer_id,
       address_no,
       hub_id,
       priority,
       CASE outcome WHEN 'cancelled' THEN 'cancelled' WHEN 'abort_fail' THEN 'failed' ELSE 'delivered' END,
       created_at,
       0
FROM order_plan
ORDER BY plan_id;

INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm, is_fragile)
SELECT x.order_id,
       x.description,
       x.weight_kg,
       x.length_cm,
       x.width_cm,
       x.height_cm,
       x.priority = 'medical'
           OR x.description IN ('Smartphone', 'Headphones', 'Cosmetics set', 'Sunglasses', 'Tea set')
FROM (
    SELECT op.plan_id AS order_id,
           op.priority,
           k,
           CASE WHEN op.priority = 'medical'
                THEN (ARRAY['Blood sample kit', 'Prescription medicine', 'Insulin cooler pack',
                            'Vaccine vials', 'Lab test kit'])[1 + (op.plan_id + k) % 5]
                ELSE (ARRAY['Documents', 'Smartphone', 'Headphones', 'Books', 'Cosmetics set',
                            'Groceries', 'Clothing', 'Spare parts', 'Coffee beans', 'Gift box',
                            'Toys', 'Phone charger', 'Sunglasses', 'Tea set', 'Board game'])[1 + (op.plan_id * 7 + k * 3) % 15]
           END AS description,
           GREATEST(0.05, round(op.total_weight * CASE op.n_packages
                                                     WHEN 1 THEN 1.0
                                                     WHEN 2 THEN (ARRAY[0.65, 0.35])[k]
                                                     ELSE (ARRAY[0.50, 0.30, 0.20])[k] END, 2)) AS weight_kg,
           10 + (op.plan_id * 13 + k * 7) % 41 AS length_cm,
           8 + (op.plan_id * 11 + k * 5) % 30 AS width_cm,
           3 + (op.plan_id * 17 + k) % 25 AS height_cm
    FROM order_plan op
    CROSS JOIN LATERAL generate_series(1, op.n_packages) AS k
) AS x
ORDER BY x.order_id, x.k;

UPDATE delivery_order o
SET price_azn = delivery_price(op.dist_km, w.total_kg, o.priority)
FROM order_plan op,
     (SELECT order_id, sum(weight_kg) AS total_kg FROM package GROUP BY order_id) AS w
WHERE op.plan_id = o.order_id
  AND w.order_id = o.order_id;

CREATE TEMP TABLE flight_plan AS
SELECT row_number() OVER (ORDER BY a.planned_departure, a.order_id) AS flight_no,
       a.*,
       round(a.dist_km / a.cruise_speed_kmh * 3600) AS leg_sec
FROM (
    SELECT op.plan_id AS order_id,
           1 AS attempt,
           op.drone_id,
           op.operator_id,
           op.dist_km,
           op.cruise_speed_kmh,
           op.created_at + (5 + op.delay_r * 10) * interval '1 minute' AS planned_departure,
           CASE op.outcome WHEN 'delivered' THEN 'completed' ELSE 'aborted' END AS status,
           CASE WHEN op.outcome IN ('abort_retry', 'abort_fail') THEN op.reason_no END AS reason_no
    FROM order_plan op
    WHERE op.outcome <> 'cancelled'
    UNION ALL
    SELECT op.plan_id,
           2,
           op.drone_id,
           op.operator_id,
           op.dist_km,
           op.cruise_speed_kmh,
           op.created_at + interval '75 minutes',
           'completed',
           NULL
    FROM order_plan op
    WHERE op.outcome = 'abort_retry'
) AS a;

INSERT INTO flight (flight_id, order_id, drone_id, operator_id, status, planned_departure,
                    departed_at, delivered_at, landed_at, abort_reason)
OVERRIDING SYSTEM VALUE
SELECT fp.flight_no,
       fp.order_id,
       fp.drone_id,
       fp.operator_id,
       fp.status,
       fp.planned_departure,
       t.departed_at,
       CASE WHEN fp.status = 'completed'
            THEN t.departed_at + (fp.leg_sec + 90) * interval '1 second' END,
       t.departed_at + CASE WHEN fp.reason_no IN (1, 2, 3)
                            THEN fp.leg_sec + 120
                            ELSE 2 * fp.leg_sec + 180 END * interval '1 second',
       (ARRAY['Wind gusts above operating limit', 'Low battery warning', 'GPS signal degraded',
              'Recipient unavailable at drop point', 'Obstacle detected in drop zone'])[fp.reason_no]
FROM flight_plan fp
CROSS JOIN LATERAL (
    SELECT fp.planned_departure + ((fp.order_id + fp.attempt) % 4) * interval '1 minute' AS departed_at
) AS t
ORDER BY fp.flight_no;

SELECT setval(pg_get_serial_sequence('delivery_order', 'order_id'), (SELECT max(order_id) FROM delivery_order));
SELECT setval(pg_get_serial_sequence('flight', 'flight_id'), (SELECT max(flight_id) FROM flight));

INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at, closed_at, battery_health_after, notes)
SELECT d.drone_id,
       t.employee_id,
       'scheduled',
       m.opened_at,
       m.opened_at + (100 + (d.drone_id * 13 + k * 7) % 80) * interval '1 minute',
       NULL,
       'Routine 14-day inspection: propellers, motors, frame, firmware'
FROM drone d
CROSS JOIN generate_series(0, 13) AS k
CROSS JOIN LATERAL (
    SELECT date_trunc('day', now()) - interval '180 days'
           + ((d.drone_id % 14) + 14 * k) * interval '1 day'
           + interval '2 hours' AS opened_at
) AS m
JOIN hub_tech t ON t.hub_id = d.home_hub_id AND t.tech_no = k % 2
WHERE d.status <> 'retired'
  AND m.opened_at + interval '3 hours' < now()
  AND NOT (d.serial_no = 'DR-NAS-04' AND m.opened_at > now() - interval '32 days')
ORDER BY m.opened_at, d.drone_id;

INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at, closed_at, battery_health_after, notes)
SELECT d.drone_id,
       t.employee_id,
       'battery_swap',
       m.opened_at,
       m.opened_at + interval '45 minutes',
       100,
       'Battery pack replaced after capacity test'
FROM drone d
CROSS JOIN generate_series(0, 2) AS k
CROSS JOIN LATERAL (
    SELECT date_trunc('day', now()) - interval '180 days'
           + (((d.drone_id * 7) % 60) + 60 * k) * interval '1 day'
           + interval '23 hours' AS opened_at
) AS m
JOIN hub_tech t ON t.hub_id = d.home_hub_id AND t.tech_no = (k + 1) % 2
WHERE d.status <> 'retired'
  AND m.opened_at + interval '1 hour' < now()
ORDER BY m.opened_at, d.drone_id;

INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at, closed_at, battery_health_after, notes)
SELECT DISTINCT ON (f.drone_id, f.landed_at::date)
       f.drone_id,
       t.employee_id,
       'repair',
       date_trunc('day', f.landed_at) + interval '1 day 30 minutes',
       date_trunc('day', f.landed_at) + interval '1 day 105 minutes',
       NULL,
       'GPS module recalibrated after signal loss'
FROM flight f
JOIN drone d    ON d.drone_id = f.drone_id
JOIN hub_tech t ON t.hub_id = d.home_hub_id AND t.tech_no = 0
WHERE f.abort_reason = 'GPS signal degraded'
  AND f.landed_at < date_trunc('day', now()) - interval '1 day'
ORDER BY f.drone_id, f.landed_at::date;

UPDATE drone d
SET battery_health = GREATEST(60, round((100
        - 0.3 * extract(day FROM now() - COALESCE(s.last_swap, d.commissioned_on::timestamptz))
        - 2 * random())::numeric, 2))
FROM drone d2
LEFT JOIN LATERAL (
    SELECT max(m.closed_at) AS last_swap
    FROM maintenance_record m
    WHERE m.drone_id = d2.drone_id AND m.kind = 'battery_swap'
) AS s ON true
WHERE d2.drone_id = d.drone_id
  AND d.status <> 'retired';

UPDATE drone SET battery_health = 64.50 WHERE serial_no = 'DR-SAB-03';

INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at, notes)
SELECT d.drone_id, t.employee_id, 'repair', now() - interval '30 minutes', 'Motor 3 vibration above limit'
FROM drone d
JOIN hub_tech t ON t.hub_id = d.home_hub_id AND t.tech_no = 1
WHERE d.serial_no = 'DR-KHA-06';

UPDATE drone SET status = 'maintenance' WHERE serial_no = 'DR-KHA-06';

INSERT INTO customer (full_name, email, phone, registered_at)
VALUES ('Kamala Rahimova', 'kamala.rahimova@example.com', '+994552223344', now() - interval '30 days');

INSERT INTO customer (full_name, email, phone, registered_at)
VALUES ('Tofig Ismayilov', 'tofig.ismayilov@example.com', '+994552223355', now() - interval '45 days');

INSERT INTO delivery_address (customer_id, address_no, label, street, district, latitude, longitude, drop_method)
SELECT customer_id, 1, 'Home', 'Bayil, Shikhov beach rd. 12', 'Sabail', 40.329000, 49.848000, 'yard'
FROM customer
WHERE email = 'kamala.rahimova@example.com'
UNION ALL
SELECT customer_id, 1, 'Stadium', 'Olympic Stadium, medical point', 'Sabunchu', 40.429500, 49.918500, 'rooftop_pad'
FROM customer
WHERE email = 'tofig.ismayilov@example.com';

CREATE TEMP TABLE live_spec (
    spec_id      integer PRIMARY KEY,
    hub_code     varchar(10),
    pool_no      integer,
    priority     varchar(10),
    weight_kg    numeric(5,2),
    minutes_ago  integer,
    kind         varchar(10)
);

INSERT INTO live_spec VALUES
    ( 1, 'NAS', 101, 'standard', 1.20, 35, 'pending'),
    ( 2, 'NAS', 202, 'express',  0.60, 22, 'pending'),
    ( 3, 'SAB',   0, 'standard', 0.90, 18, 'pending'),
    ( 4, 'SAB',  55, 'medical',  0.35,  9, 'pending'),
    ( 5, 'NAR',  77, 'standard', 2.10, 30, 'pending'),
    ( 6, 'KHA', 140, 'express',  1.40, 14, 'pending'),
    ( 7, 'YAS',  33, 'standard', 7.50, 26, 'pending'),
    ( 8, 'NIZ',  12, 'standard', 0.80,  6, 'pending'),
    ( 9, 'BIN',  40, 'standard', 1.10, 12, 'pending'),
    (10, 'SBN',  -1, 'medical',  0.25,  4, 'pending'),
    (11, 'NAS', 303, 'standard', 1.00, 16, 'in_flight'),
    (12, 'NAR', 150, 'express',  0.70, 13, 'in_flight'),
    (13, 'KHA',  60, 'standard', 1.80, 15, 'in_flight'),
    (14, 'NAS', 404, 'express',  0.50,  3, 'planned'),
    (15, 'YAS',  90, 'standard', 1.30,  5, 'planned');

CREATE TEMP TABLE live_order AS
SELECT l.*,
       50000 + l.spec_id AS order_id,
       h.hub_id,
       COALESCE(p.customer_id, demo.customer_id) AS customer_id,
       COALESCE(p.address_no, demo.address_no) AS address_no,
       COALESCE(p.dist_km, distance_km(h.latitude, h.longitude, demo.latitude, demo.longitude)) AS dist_km
FROM live_spec l
JOIN hub h ON h.hub_code = l.hub_code
LEFT JOIN addr_pool p ON p.hub_id = h.hub_id AND p.pool_no = l.pool_no
LEFT JOIN (
    SELECT CASE c.email WHEN 'kamala.rahimova@example.com' THEN 0 ELSE -1 END AS pool_no,
           a.customer_id, a.address_no, a.latitude, a.longitude
    FROM customer c
    JOIN delivery_address a ON a.customer_id = c.customer_id
    WHERE c.email IN ('kamala.rahimova@example.com', 'tofig.ismayilov@example.com')
) AS demo ON demo.pool_no = l.pool_no;

INSERT INTO delivery_order (order_id, customer_id, address_no, origin_hub_id, priority, status, created_at, price_azn)
OVERRIDING SYSTEM VALUE
SELECT lo.order_id,
       lo.customer_id,
       lo.address_no,
       lo.hub_id,
       lo.priority,
       CASE lo.kind WHEN 'pending' THEN 'pending' WHEN 'planned' THEN 'assigned' ELSE 'in_flight' END,
       now() - lo.minutes_ago * interval '1 minute',
       delivery_price(lo.dist_km, lo.weight_kg, lo.priority)
FROM live_order lo
ORDER BY lo.order_id;

SELECT setval(pg_get_serial_sequence('delivery_order', 'order_id'), (SELECT max(order_id) FROM delivery_order));

INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm, is_fragile)
SELECT lo.order_id,
       CASE WHEN lo.priority = 'medical' THEN 'Blood sample kit' ELSE 'Online store parcel' END,
       lo.weight_kg,
       30, 20, 12,
       lo.priority = 'medical'
FROM live_order lo
WHERE lo.weight_kg <= 6
UNION ALL
SELECT lo.order_id, x.description, x.weight_kg, 60, 40, 30, false
FROM live_order lo
CROSS JOIN (VALUES ('Cast iron pan set', 4.00), ('Kettlebell', 3.50)) AS x (description, weight_kg)
WHERE lo.weight_kg > 6;

CREATE TEMP TABLE live_drone AS
SELECT d.drone_id,
       d.home_hub_id,
       row_number() OVER (PARTITION BY d.home_hub_id ORDER BY d.serial_no DESC) AS pick
FROM drone d
WHERE d.status = 'available'
  AND d.battery_health >= 70
  AND d.serial_no <> 'DR-NAS-04'
  AND NOT EXISTS (SELECT 1
                  FROM flight f
                  WHERE f.drone_id = d.drone_id
                    AND f.planned_departure > now() - interval '2 hours');

INSERT INTO flight (flight_id, order_id, drone_id, operator_id, status, planned_departure, departed_at)
OVERRIDING SYSTEM VALUE
SELECT lo.order_id,
       lo.order_id,
       ld.drone_id,
       c.employee_id,
       CASE lo.kind WHEN 'planned' THEN 'planned' ELSE 'in_progress' END,
       CASE lo.kind WHEN 'planned' THEN now() + interval '12 minutes'
                    ELSE now() - lo.minutes_ago * interval '1 minute' + interval '10 minutes' END,
       CASE lo.kind WHEN 'planned' THEN NULL
                    ELSE now() - lo.minutes_ago * interval '1 minute' + interval '11 minutes' END
FROM (SELECT lo.*, row_number() OVER (PARTITION BY lo.hub_id ORDER BY lo.spec_id) AS pick
      FROM live_order lo
      WHERE lo.kind IN ('in_flight', 'planned')) AS lo
JOIN live_drone ld ON ld.home_hub_id = lo.hub_id AND ld.pick = lo.pick
JOIN hub_crew c    ON c.hub_id = lo.hub_id AND c.crew_no = 0
ORDER BY lo.spec_id;

SELECT setval(pg_get_serial_sequence('flight', 'flight_id'), (SELECT max(flight_id) FROM flight));

UPDATE drone d
SET status = CASE f.status WHEN 'planned' THEN 'reserved' ELSE 'in_flight' END
FROM flight f
WHERE f.drone_id = d.drone_id
  AND f.status IN ('planned', 'in_progress');

UPDATE drone
SET status = 'charging'
WHERE serial_no IN ('DR-NAR-02', 'DR-NIZ-05');

SELECT count(plan_route(f.flight_id)) AS planned_routes
FROM (SELECT flight_id FROM flight ORDER BY flight_id) AS f;

CREATE TEMP TABLE flight_path AS
SELECT f.flight_id,
       f.departed_at,
       CASE WHEN f.landed_at IS NOT NULL
            THEN extract(epoch FROM f.landed_at - f.departed_at)
            ELSE 2 * round(order_distance_km(f.order_id) / m.cruise_speed_kmh * 3600) + 180 END AS total_sec,
       CASE WHEN f.landed_at IS NOT NULL
            THEN extract(epoch FROM f.landed_at - f.departed_at)
            ELSE LEAST(extract(epoch FROM now() - f.departed_at),
                       2 * round(order_distance_km(f.order_id) / m.cruise_speed_kmh * 3600) + 180) END AS until_sec,
       m.cruise_speed_kmh,
       CASE WHEN f.abort_reason = 'Low battery warning' THEN 24 + 8 * random() ELSE 88 + 12 * random() END AS start_battery,
       CASE WHEN f.abort_reason = 'Low battery warning' THEN 9 ELSE 3 END
           + 240 * order_distance_km(f.order_id) / m.max_range_km
             * CASE WHEN f.abort_reason IN ('Wind gusts above operating limit', 'Low battery warning', 'GPS signal degraded')
                    THEN 0.5 ELSE 1 END AS drain,
       array_agg(w.latitude  ORDER BY w.seq_no) AS lats,
       array_agg(w.longitude ORDER BY w.seq_no) AS lons,
       array_agg(w.altitude_m::numeric ORDER BY w.seq_no) AS alts
FROM flight f
JOIN drone d           ON d.drone_id = f.drone_id
JOIN drone_model m     ON m.model_id = d.model_id
JOIN flight_waypoint w ON w.flight_id = f.flight_id
WHERE f.departed_at IS NOT NULL
  AND (f.abort_reason IS NULL
       OR f.abort_reason NOT IN ('Wind gusts above operating limit', 'Low battery warning', 'GPS signal degraded')
       OR w.seq_no IN (1, 2, 5))
GROUP BY f.flight_id, f.departed_at, f.landed_at, f.order_id, f.abort_reason, m.cruise_speed_kmh, m.max_range_km;

INSERT INTO telemetry (flight_id, recorded_at, latitude, longitude, altitude_m, speed_kmh, battery_pct)
SELECT p.flight_id,
       p.departed_at + s.k * interval '30 seconds',
       round(p.lats[g.seg] + (p.lats[g.seg + 1] - p.lats[g.seg]) * g.frac, 6),
       round(p.lons[g.seg] + (p.lons[g.seg + 1] - p.lons[g.seg]) * g.frac, 6),
       round(a.alt, 1),
       round((p.cruise_speed_kmh * LEAST(1, a.alt / 40.0) * (0.92 + 0.08 * random()))::numeric, 1),
       round(GREATEST(1, p.start_battery - p.drain * g.progress)::numeric, 2)
FROM flight_path p
CROSS JOIN LATERAL generate_series(0, floor(p.until_sec / 30.0)::int) AS s (k)
CROSS JOIN LATERAL (
    SELECT LEAST(1.0, s.k * 30.0 / p.total_sec) AS progress,
           cardinality(p.lats) - 1 AS n_seg
) AS pr
CROSS JOIN LATERAL (
    SELECT pr.progress AS progress,
           LEAST(floor(pr.progress * pr.n_seg)::int, pr.n_seg - 1) + 1 AS seg,
           pr.progress * pr.n_seg - LEAST(floor(pr.progress * pr.n_seg)::int, pr.n_seg - 1) AS frac
) AS g
CROSS JOIN LATERAL (
    SELECT p.alts[g.seg] + (p.alts[g.seg + 1] - p.alts[g.seg]) * g.frac AS alt
) AS a;

UPDATE telemetry t
SET altitude_m = 74.0
FROM (
    SELECT t2.flight_id, t2.recorded_at
    FROM telemetry t2
    JOIN airspace_zone z ON z.name = 'Seaside boulevard height limit'
    WHERE t2.latitude  BETWEEN z.min_lat AND z.max_lat
      AND t2.longitude BETWEEN z.min_lon AND z.max_lon
      AND t2.altitude_m BETWEEN 40 AND 58
      AND t2.recorded_at < now() - interval '3 days'
    ORDER BY t2.recorded_at DESC
    LIMIT 3
) AS breach
WHERE t.flight_id = breach.flight_id
  AND t.recorded_at = breach.recorded_at;

ANALYZE;
