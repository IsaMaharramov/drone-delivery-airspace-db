SET search_path = drone_ops, public;

CREATE OR REPLACE PROCEDURE dispatch_order(
    p_order_id          integer,
    p_operator_id       integer,
    p_departure         timestamptz DEFAULT now() + interval '10 minutes',
    INOUT p_flight_id   integer DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_order     delivery_order%ROWTYPE;
    v_weight    numeric;
    v_distance  numeric;
    v_drone_id  integer;
BEGIN
    SELECT * INTO v_order
    FROM delivery_order
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;
    IF v_order.status <> 'pending' THEN
        RAISE EXCEPTION 'Order % is %, only pending orders can be dispatched', p_order_id, v_order.status;
    END IF;

    v_weight   := order_weight_kg(p_order_id);
    v_distance := order_distance_km(p_order_id);

    SELECT d.drone_id INTO v_drone_id
    FROM drone d
    JOIN drone_model m ON m.model_id = d.model_id
    WHERE d.home_hub_id = v_order.origin_hub_id
      AND drone_dispatch_problem(d.drone_id) IS NULL
      AND m.max_payload_kg >= v_weight
      AND m.max_range_km >= 2 * v_distance * 1.2
    ORDER BY (v_order.priority = 'medical' AND m.model_name = 'CR Medic') DESC,
             d.battery_health DESC,
             d.drone_id
    LIMIT 1
    FOR UPDATE OF d SKIP LOCKED;

    IF v_drone_id IS NULL THEN
        RAISE EXCEPTION 'No drone at hub % can take order % (% kg, % km one way)',
            v_order.origin_hub_id, p_order_id, v_weight, v_distance;
    END IF;

    INSERT INTO flight (order_id, drone_id, operator_id, planned_departure)
    VALUES (p_order_id, v_drone_id, p_operator_id, p_departure)
    RETURNING flight_id INTO p_flight_id;

    PERFORM plan_route(p_flight_id);

    RAISE NOTICE 'Order % dispatched as flight % with drone %', p_order_id, p_flight_id, v_drone_id;
END;
$$;

CREATE OR REPLACE PROCEDURE start_flight(
    p_flight_id    integer,
    p_departed_at  timestamptz DEFAULT clock_timestamp()
)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    UPDATE flight
    SET status = 'in_progress',
        departed_at = p_departed_at
    WHERE flight_id = p_flight_id
      AND status = 'planned';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % is not a planned flight', p_flight_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE complete_flight(
    p_flight_id     integer,
    p_landed_at     timestamptz DEFAULT clock_timestamp(),
    p_delivered_at  timestamptz DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    UPDATE flight
    SET status = 'completed',
        landed_at = p_landed_at,
        delivered_at = COALESCE(p_delivered_at, departed_at + (p_landed_at - departed_at) / 2)
    WHERE flight_id = p_flight_id
      AND status = 'in_progress';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % is not in progress', p_flight_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE abort_flight(
    p_flight_id  integer,
    p_reason     varchar,
    p_landed_at  timestamptz DEFAULT clock_timestamp()
)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    UPDATE flight
    SET status = 'aborted',
        abort_reason = p_reason,
        landed_at = CASE WHEN departed_at IS NOT NULL THEN p_landed_at END
    WHERE flight_id = p_flight_id
      AND status IN ('planned', 'in_progress');

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % is already finished', p_flight_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE release_drone(p_serial_no varchar)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    UPDATE drone
    SET status = 'available'
    WHERE serial_no = p_serial_no
      AND status = 'charging';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Drone % is not charging', p_serial_no;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE close_maintenance(
    p_maintenance_id        integer,
    p_battery_health_after  numeric DEFAULT NULL,
    p_closed_at             timestamptz DEFAULT clock_timestamp()
)
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    UPDATE maintenance_record
    SET closed_at = p_closed_at,
        battery_health_after = p_battery_health_after
    WHERE maintenance_id = p_maintenance_id
      AND closed_at IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Maintenance record % is not open', p_maintenance_id;
    END IF;
END;
$$;
