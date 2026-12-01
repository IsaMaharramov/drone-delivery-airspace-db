SET search_path = drone_ops, public;

BEGIN;
CALL dispatch_order(50003, 1);
SELECT f.flight_id, w.seq_no, w.latitude, w.longitude, w.altitude_m, w.action
FROM flight f
JOIN flight_waypoint w ON w.flight_id = f.flight_id
WHERE f.order_id = 50003
  AND f.status = 'planned'
ORDER BY w.seq_no;
SELECT order_id, status FROM delivery_order WHERE order_id = 50003;
COMMIT;

BEGIN;
UPDATE delivery_order SET priority = 'express' WHERE order_id = 50007;
CALL dispatch_order(50007, 11);
ROLLBACK;
SELECT order_id, priority, status FROM delivery_order WHERE order_id = 50007;

BEGIN;
CALL dispatch_order(50005, 16);
SAVEPOINT first_order_done;
CALL dispatch_order(50010, 36, date_trunc('day', now()) + interval '1 day 18 hours');
ROLLBACK TO SAVEPOINT first_order_done;
CALL dispatch_order(50010, 36);
COMMIT;
SELECT order_id, status FROM delivery_order WHERE order_id IN (50005, 50010) ORDER BY order_id;

BEGIN;
CALL complete_flight(50011);
SELECT f.flight_id, f.status, o.status AS order_status, d.serial_no, d.status AS drone_status
FROM flight f
JOIN delivery_order o ON o.order_id = f.order_id
JOIN drone d          ON d.drone_id = f.drone_id
WHERE f.flight_id = 50011;
COMMIT;

BEGIN;
INSERT INTO customer (full_name, email, phone)
VALUES ('Nurlan Aliyev', 'nurlan.aliyev@example.com', '+994552220001');
INSERT INTO delivery_address (customer_id, address_no, label, street, district, latitude, longitude, drop_method)
SELECT customer_id, 1, 'Home', 'Nizami st. 45', 'Nasimi', 40.380500, 49.832100, 'balcony_box'
FROM customer
WHERE email = 'nurlan.aliyev@example.com';
INSERT INTO delivery_order (customer_id, address_no, origin_hub_id, priority, price_azn)
SELECT c.customer_id, 1, h.hub_id, 'express', 0
FROM customer c, hub h
WHERE c.email = 'nurlan.aliyev@example.com'
  AND h.hub_code = 'NAS';
INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm, is_fragile)
VALUES (currval(pg_get_serial_sequence('delivery_order', 'order_id')), 'Laptop', 2.20, 45, 32, 8, true);
UPDATE delivery_order
SET price_azn = delivery_price(order_distance_km(order_id), order_weight_kg(order_id), priority)
WHERE order_id = currval(pg_get_serial_sequence('delivery_order', 'order_id'));
COMMIT;
SELECT * FROM v_order_details WHERE customer_name = 'Nurlan Aliyev';

BEGIN;
INSERT INTO customer (full_name, email, phone)
VALUES ('Sevda Karimova', 'sevda.karimova@example.com', '+994552220002');
INSERT INTO delivery_address (customer_id, address_no, label, street, district, latitude, longitude, drop_method)
SELECT customer_id, 1, 'Home', 'Babek ave. 12', 'Khatai', 40.392000, 49.900500, 'yard'
FROM customer
WHERE email = 'sevda.karimova@example.com';
INSERT INTO delivery_order (customer_id, address_no, origin_hub_id, priority, price_azn)
SELECT c.customer_id, 1, h.hub_id, 'standard', 0
FROM customer c, hub h
WHERE c.email = 'sevda.karimova@example.com'
  AND h.hub_code = 'KHA';
INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm)
VALUES (currval(pg_get_serial_sequence('delivery_order', 'order_id')), 'Washing machine motor', 12.00, 50, 40, 40);
ROLLBACK;
SELECT count(*) AS sevda_rows FROM customer WHERE email = 'sevda.karimova@example.com';
