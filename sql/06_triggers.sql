SET search_path = drone_ops, public;

CREATE OR REPLACE FUNCTION trg_flight_validate()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_problem      text;
    v_order_status varchar;
    v_operator     operator%ROWTYPE;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'planned' THEN
            RAISE EXCEPTION 'A new flight must start as planned, not %', NEW.status;
        END IF;

        SELECT status INTO v_order_status FROM delivery_order WHERE order_id = NEW.order_id;
        IF v_order_status <> 'pending' THEN
            RAISE EXCEPTION 'Order % is %, a flight can only be planned for a pending order',
                NEW.order_id, v_order_status;
        END IF;

        v_problem := drone_dispatch_problem(NEW.drone_id);
        IF v_problem IS NOT NULL THEN
            RAISE EXCEPTION 'Drone cannot fly: %', v_problem;
        END IF;

        v_problem := order_fit_problem(NEW.drone_id, NEW.order_id);
        IF v_problem IS NOT NULL THEN
            RAISE EXCEPTION 'Drone cannot carry the order: %', v_problem;
        END IF;

        SELECT * INTO v_operator FROM operator WHERE employee_id = NEW.operator_id;
        IF NEW.planned_departure::date > v_operator.license_expires_on THEN
            RAISE EXCEPTION 'Operator % has a remote pilot license that expired on %',
                NEW.operator_id, v_operator.license_expires_on;
        END IF;
        IF operator_active_flights(NEW.operator_id) >= v_operator.max_concurrent_flights THEN
            RAISE EXCEPTION 'Operator % already supervises % flights, the limit is %',
                NEW.operator_id, operator_active_flights(NEW.operator_id), v_operator.max_concurrent_flights;
        END IF;

    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NOT ((OLD.status = 'planned'     AND NEW.status IN ('in_progress', 'aborted'))
             OR (OLD.status = 'in_progress' AND NEW.status IN ('completed', 'aborted'))) THEN
            RAISE EXCEPTION 'Flight % cannot change from % to %', OLD.flight_id, OLD.status, NEW.status;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER flight_validate
BEFORE INSERT OR UPDATE OF status ON flight
FOR EACH ROW EXECUTE FUNCTION trg_flight_validate();

CREATE OR REPLACE FUNCTION trg_flight_sync_status()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_aborted_attempts integer;
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE drone SET status = 'reserved' WHERE drone_id = NEW.drone_id;
        UPDATE delivery_order SET status = 'assigned' WHERE order_id = NEW.order_id;
        RETURN NEW;
    END IF;

    IF NEW.status = 'in_progress' THEN
        UPDATE drone SET status = 'in_flight' WHERE drone_id = NEW.drone_id;
        UPDATE delivery_order SET status = 'in_flight' WHERE order_id = NEW.order_id;

    ELSIF NEW.status = 'completed' THEN
        UPDATE drone SET status = 'charging' WHERE drone_id = NEW.drone_id;
        UPDATE delivery_order SET status = 'delivered' WHERE order_id = NEW.order_id;

    ELSIF NEW.status = 'aborted' THEN
        UPDATE drone
        SET status = CASE WHEN NEW.departed_at IS NULL THEN 'available' ELSE 'charging' END
        WHERE drone_id = NEW.drone_id;

        SELECT count(*) INTO v_aborted_attempts
        FROM flight
        WHERE order_id = NEW.order_id
          AND status = 'aborted';

        UPDATE delivery_order
        SET status = CASE WHEN v_aborted_attempts >= 2 THEN 'failed' ELSE 'pending' END
        WHERE order_id = NEW.order_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER flight_sync_status
AFTER INSERT OR UPDATE OF status ON flight
FOR EACH ROW EXECUTE FUNCTION trg_flight_sync_status();

CREATE OR REPLACE FUNCTION trg_waypoint_airspace()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_departure  timestamptz;
    v_zone       varchar;
    v_neighbour  flight_waypoint%ROWTYPE;
BEGIN
    SELECT planned_departure INTO v_departure FROM flight WHERE flight_id = NEW.flight_id;

    v_zone := leg_conflict(NEW.latitude, NEW.longitude, NEW.altitude_m,
                           NEW.latitude, NEW.longitude, NEW.altitude_m, v_departure);

    FOR v_neighbour IN
        SELECT *
        FROM flight_waypoint
        WHERE flight_id = NEW.flight_id
          AND seq_no IN (NEW.seq_no - 1, NEW.seq_no + 1)
    LOOP
        EXIT WHEN v_zone IS NOT NULL;
        v_zone := leg_conflict(v_neighbour.latitude, v_neighbour.longitude, v_neighbour.altitude_m,
                               NEW.latitude, NEW.longitude, NEW.altitude_m, v_departure);
    END LOOP;

    IF v_zone IS NOT NULL THEN
        RAISE EXCEPTION 'Waypoint % of flight % at (%, %), % m puts the route through airspace zone "%"',
            NEW.seq_no, NEW.flight_id, NEW.latitude, NEW.longitude, NEW.altitude_m, v_zone;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER waypoint_airspace
BEFORE INSERT OR UPDATE ON flight_waypoint
FOR EACH ROW EXECUTE FUNCTION trg_waypoint_airspace();

CREATE OR REPLACE FUNCTION trg_drone_status_log()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
BEGIN
    INSERT INTO drone_status_log (drone_id, old_status, new_status)
    VALUES (NEW.drone_id, OLD.status, NEW.status);
    RETURN NEW;
END;
$$;

CREATE TRIGGER drone_status_log
AFTER UPDATE OF status ON drone
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION trg_drone_status_log();

CREATE OR REPLACE FUNCTION trg_maintenance_drone_state()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = drone_ops, public AS $$
DECLARE
    v_status varchar;
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT status INTO v_status FROM drone WHERE drone_id = NEW.drone_id;
        IF v_status IN ('reserved', 'in_flight') THEN
            RAISE EXCEPTION 'Drone % is %, finish or cancel its flight before maintenance', NEW.drone_id, v_status;
        END IF;
        IF v_status = 'retired' THEN
            RAISE EXCEPTION 'Drone % is retired', NEW.drone_id;
        END IF;
        IF NEW.closed_at IS NULL THEN
            UPDATE drone SET status = 'maintenance' WHERE drone_id = NEW.drone_id;
        END IF;

    ELSIF OLD.closed_at IS NULL AND NEW.closed_at IS NOT NULL THEN
        UPDATE drone
        SET status = 'available',
            battery_health = COALESCE(NEW.battery_health_after, battery_health)
        WHERE drone_id = NEW.drone_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER maintenance_drone_state
AFTER INSERT OR UPDATE OF closed_at ON maintenance_record
FOR EACH ROW EXECUTE FUNCTION trg_maintenance_drone_state();
