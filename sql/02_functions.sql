SET search_path = drone_ops, public;

CREATE OR REPLACE FUNCTION distance_km(lat1 numeric, lon1 numeric, lat2 numeric, lon2 numeric)
RETURNS numeric
LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT round((2 * 6371 * asin(sqrt(
               power(sin(radians(lat2 - lat1) / 2), 2)
             + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lon2 - lon1) / 2), 2)
           )))::numeric, 3);
$$;

CREATE OR REPLACE FUNCTION delivery_price(p_distance_km numeric, p_weight_kg numeric, p_priority varchar)
RETURNS numeric
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    v_price numeric;
BEGIN
    IF p_distance_km < 0 OR p_weight_kg <= 0 THEN
        RAISE EXCEPTION 'Distance and weight must be positive (got % km, % kg)', p_distance_km, p_weight_kg;
    END IF;
    IF p_priority NOT IN ('standard', 'express', 'medical') THEN
        RAISE EXCEPTION 'Unknown priority %', p_priority;
    END IF;

    v_price := 2.50 + 0.60 * p_distance_km + 0.40 * GREATEST(p_weight_kg - 1, 0);
    v_price := v_price * CASE p_priority
                             WHEN 'express' THEN 1.50
                             WHEN 'medical' THEN 1.20
                             ELSE 1.00
                         END;
    RETURN round(v_price, 2);
END;
$$;

CREATE OR REPLACE FUNCTION order_weight_kg(p_order_id integer)
RETURNS numeric
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT COALESCE(sum(weight_kg), 0)
    FROM package
    WHERE order_id = p_order_id;
$$;

CREATE OR REPLACE FUNCTION order_distance_km(p_order_id integer)
RETURNS numeric
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT distance_km(h.latitude, h.longitude, a.latitude, a.longitude)
    FROM delivery_order o
    JOIN hub h              ON h.hub_id = o.origin_hub_id
    JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
    WHERE o.order_id = p_order_id;
$$;

CREATE OR REPLACE FUNCTION zone_conflict(p_lat numeric, p_lon numeric, p_altitude_m numeric, p_at timestamptz)
RETURNS varchar
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT z.name
    FROM airspace_zone z
    WHERE p_lat BETWEEN z.min_lat AND z.max_lat
      AND p_lon BETWEEN z.min_lon AND z.max_lon
      AND p_at >= z.active_from
      AND (z.active_until IS NULL OR p_at < z.active_until)
      AND (z.zone_type = 'no_fly' OR p_altitude_m > z.max_altitude_m)
    ORDER BY (z.zone_type = 'no_fly') DESC, z.zone_id
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION hours_since_maintenance(p_drone_id integer)
RETURNS numeric
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT round(COALESCE(sum(extract(epoch FROM (f.landed_at - f.departed_at))) / 3600, 0)::numeric, 2)
    FROM flight f
    WHERE f.drone_id = p_drone_id
      AND f.landed_at IS NOT NULL
      AND f.departed_at > COALESCE(
              (SELECT max(m.closed_at)
               FROM maintenance_record m
               WHERE m.drone_id = p_drone_id
                 AND m.kind IN ('scheduled', 'inspection')),
              '-infinity'::timestamptz);
$$;

CREATE OR REPLACE FUNCTION drone_dispatch_problem(p_drone_id integer)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = drone_ops, public AS $$
DECLARE
    v_drone  drone%ROWTYPE;
    v_hours  numeric;
BEGIN
    SELECT * INTO v_drone FROM drone WHERE drone_id = p_drone_id;
    IF NOT FOUND THEN
        RETURN format('drone %s does not exist', p_drone_id);
    END IF;
    IF v_drone.status <> 'available' THEN
        RETURN format('drone %s is %s', v_drone.serial_no, v_drone.status);
    END IF;
    IF v_drone.battery_health < 70 THEN
        RETURN format('drone %s battery health is %s%%, the minimum is 70%%', v_drone.serial_no, v_drone.battery_health);
    END IF;
    v_hours := hours_since_maintenance(p_drone_id);
    IF v_hours >= 8 THEN
        RETURN format('drone %s has flown %s h since its last inspection, the limit is 8 h', v_drone.serial_no, v_hours);
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION order_fit_problem(p_drone_id integer, p_order_id integer)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = drone_ops, public AS $$
DECLARE
    v_model     drone_model%ROWTYPE;
    v_weight    numeric := order_weight_kg(p_order_id);
    v_distance  numeric := order_distance_km(p_order_id);
BEGIN
    SELECT m.* INTO v_model
    FROM drone d
    JOIN drone_model m ON m.model_id = d.model_id
    WHERE d.drone_id = p_drone_id;

    IF v_weight > v_model.max_payload_kg THEN
        RETURN format('order %s weighs %s kg but %s carries at most %s kg',
                      p_order_id, v_weight, v_model.model_name, v_model.max_payload_kg);
    END IF;
    IF 2 * v_distance * 1.2 > v_model.max_range_km THEN
        RETURN format('round trip of %s km plus 20%% reserve is beyond the %s km range of %s',
                      2 * v_distance, v_model.max_range_km, v_model.model_name);
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION operator_active_flights(p_operator_id integer)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT count(*)::integer
    FROM flight
    WHERE operator_id = p_operator_id
      AND status IN ('planned', 'in_progress');
$$;

CREATE OR REPLACE FUNCTION segment_hits_box(lat1 numeric, lon1 numeric, lat2 numeric, lon2 numeric,
                                            box_min_lat numeric, box_max_lat numeric,
                                            box_min_lon numeric, box_max_lon numeric)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
    d_lat    numeric := lat2 - lat1;
    d_lon    numeric := lon2 - lon1;
    p        numeric[] := ARRAY[-d_lon, d_lon, -d_lat, d_lat];
    q        numeric[] := ARRAY[lon1 - box_min_lon, box_max_lon - lon1, lat1 - box_min_lat, box_max_lat - lat1];
    t_enter  numeric := 0;
    t_exit   numeric := 1;
    r        numeric;
BEGIN
    FOR i IN 1..4 LOOP
        IF p[i] = 0 THEN
            IF q[i] < 0 THEN
                RETURN false;
            END IF;
        ELSE
            r := q[i] / p[i];
            IF p[i] < 0 THEN
                t_enter := GREATEST(t_enter, r);
            ELSE
                t_exit := LEAST(t_exit, r);
            END IF;
            IF t_enter > t_exit THEN
                RETURN false;
            END IF;
        END IF;
    END LOOP;
    RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION leg_conflict(p_lat1 numeric, p_lon1 numeric, p_alt1 numeric,
                                        p_lat2 numeric, p_lon2 numeric, p_alt2 numeric,
                                        p_at timestamptz)
RETURNS varchar
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    SELECT z.name
    FROM airspace_zone z
    WHERE p_at >= z.active_from
      AND (z.active_until IS NULL OR p_at < z.active_until)
      AND (z.zone_type = 'no_fly' OR GREATEST(p_alt1, p_alt2) > z.max_altitude_m)
      AND segment_hits_box(p_lat1, p_lon1, p_lat2, p_lon2, z.min_lat, z.max_lat, z.min_lon, z.max_lon)
    ORDER BY (z.zone_type = 'no_fly') DESC, z.zone_id
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION clear_midpoint(p_lat1 numeric, p_lon1 numeric, p_lat2 numeric, p_lon2 numeric,
                                          p_at timestamptz, p_shift numeric DEFAULT 0,
                                          OUT mid_lat numeric, OUT mid_lon numeric)
LANGUAGE plpgsql STABLE
SET search_path = drone_ops, public AS $$
DECLARE
    v_base_lat  numeric := (p_lat1 + p_lat2) / 2 + p_shift;
    v_base_lon  numeric := (p_lon1 + p_lon2) / 2;
    v_length    numeric := sqrt(power(p_lat2 - p_lat1, 2) + power(p_lon2 - p_lon1, 2));
    v_norm_lat  numeric := 1;
    v_norm_lon  numeric := 0;
    v_offset    numeric;
BEGIN
    IF v_length > 0 THEN
        v_norm_lat := -(p_lon2 - p_lon1) / v_length;
        v_norm_lon := (p_lat2 - p_lat1) / v_length;
    END IF;

    FOREACH v_offset IN ARRAY ARRAY[0, 0.004, -0.004, 0.008, -0.008, 0.012, -0.012,
                                     0.016, -0.016, 0.024, -0.024]::numeric[]
    LOOP
        mid_lat := v_base_lat + v_offset * v_norm_lat;
        mid_lon := v_base_lon + v_offset * v_norm_lon;
        IF leg_conflict(p_lat1, p_lon1, 0, mid_lat, mid_lon, 0, p_at) IS NULL
           AND leg_conflict(mid_lat, mid_lon, 0, p_lat2, p_lon2, 0, p_at) IS NULL THEN
            RETURN;
        END IF;
    END LOOP;

    mid_lat := v_base_lat;
    mid_lon := v_base_lon;
END;
$$;

CREATE OR REPLACE FUNCTION plan_route(p_flight_id integer)
RETURNS integer
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_route     record;
    v_out       record;
    v_back      record;
    v_cap       smallint;
    v_out_alt   smallint;
    v_back_alt  smallint;
BEGIN
    SELECT f.planned_departure,
           h.latitude AS hub_lat, h.longitude AS hub_lon,
           a.latitude AS drop_lat, a.longitude AS drop_lon
    INTO v_route
    FROM flight f
    JOIN delivery_order o   ON o.order_id = f.order_id
    JOIN hub h              ON h.hub_id = o.origin_hub_id
    JOIN delivery_address a ON a.customer_id = o.customer_id AND a.address_no = o.address_no
    WHERE f.flight_id = p_flight_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % does not exist', p_flight_id;
    END IF;

    SELECT * INTO v_out
    FROM clear_midpoint(v_route.hub_lat, v_route.hub_lon, v_route.drop_lat, v_route.drop_lon,
                        v_route.planned_departure);

    SELECT * INTO v_back
    FROM clear_midpoint(v_route.drop_lat, v_route.drop_lon, v_route.hub_lat, v_route.hub_lon,
                        v_route.planned_departure, 0.0008);

    SELECT min(z.max_altitude_m) INTO v_cap
    FROM airspace_zone z
    WHERE z.zone_type = 'altitude_cap'
      AND v_route.planned_departure >= z.active_from
      AND (z.active_until IS NULL OR v_route.planned_departure < z.active_until)
      AND z.min_lat <= GREATEST(v_route.hub_lat, v_route.drop_lat, v_out.mid_lat, v_back.mid_lat)
      AND z.max_lat >= LEAST(v_route.hub_lat, v_route.drop_lat, v_out.mid_lat, v_back.mid_lat)
      AND z.min_lon <= GREATEST(v_route.hub_lon, v_route.drop_lon, v_out.mid_lon, v_back.mid_lon)
      AND z.max_lon >= LEAST(v_route.hub_lon, v_route.drop_lon, v_out.mid_lon, v_back.mid_lon);

    v_out_alt  := COALESCE(v_cap - 10, 90);
    v_back_alt := COALESCE(v_cap - 2, 100);

    DELETE FROM flight_waypoint WHERE flight_id = p_flight_id;

    INSERT INTO flight_waypoint (flight_id, seq_no, latitude, longitude, altitude_m, action) VALUES
        (p_flight_id, 1, v_route.hub_lat, v_route.hub_lon, 0, 'takeoff'),
        (p_flight_id, 2, round(v_out.mid_lat, 6), round(v_out.mid_lon, 6), v_out_alt, 'pass'),
        (p_flight_id, 3, v_route.drop_lat, v_route.drop_lon, 20, 'drop'),
        (p_flight_id, 4, round(v_back.mid_lat, 6), round(v_back.mid_lon, 6), v_back_alt, 'pass'),
        (p_flight_id, 5, v_route.hub_lat, v_route.hub_lon, 0, 'land');

    RETURN 5;
END;
$$;

CREATE OR REPLACE FUNCTION best_routes(p_from_hub varchar, p_to_hub varchar)
RETURNS TABLE (route text, hops integer, total_km numeric)
LANGUAGE sql STABLE
SET search_path = drone_ops, public AS $$
    WITH RECURSIVE edge AS (
        SELECT c.from_hub_id, c.to_hub_id,
               distance_km(a.latitude, a.longitude, b.latitude, b.longitude) AS km
        FROM air_corridor c
        JOIN hub a ON a.hub_id = c.from_hub_id
        JOIN hub b ON b.hub_id = c.to_hub_id
        WHERE c.is_active
    ),
    walk AS (
        SELECT e.to_hub_id AS at_hub,
               ARRAY[e.from_hub_id, e.to_hub_id] AS path,
               e.km AS total_km
        FROM edge e
        WHERE e.from_hub_id = (SELECT hub_id FROM hub WHERE hub_code = p_from_hub)
        UNION ALL
        SELECT e.to_hub_id,
               w.path || e.to_hub_id,
               w.total_km + e.km
        FROM walk w
        JOIN edge e ON e.from_hub_id = w.at_hub
        WHERE e.to_hub_id <> ALL (w.path)
    )
    SELECT (SELECT string_agg(h.hub_code, ' -> ' ORDER BY p.pos)
            FROM unnest(w.path) WITH ORDINALITY AS p(hub_id, pos)
            JOIN hub h ON h.hub_id = p.hub_id),
           cardinality(w.path) - 1,
           w.total_km
    FROM walk w
    WHERE w.at_hub = (SELECT hub_id FROM hub WHERE hub_code = p_to_hub)
    ORDER BY w.total_km
    LIMIT 3;
$$;
