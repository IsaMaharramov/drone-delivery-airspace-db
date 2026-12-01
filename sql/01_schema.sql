DROP SCHEMA IF EXISTS drone_ops CASCADE;
CREATE SCHEMA drone_ops;
SET search_path = drone_ops, public;

DO $$
BEGIN
    EXECUTE format('ALTER DATABASE %I SET search_path = drone_ops, public', current_database());
END $$;

CREATE DOMAIN lat_baku AS numeric(9,6)
    CHECK (VALUE BETWEEN 40.250000 AND 40.600000);

CREATE DOMAIN lon_baku AS numeric(9,6)
    CHECK (VALUE BETWEEN 49.600000 AND 50.200000);

CREATE DOMAIN email_address AS varchar(120)
    CHECK (VALUE ~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$');

CREATE DOMAIN phone_az AS varchar(13)
    CHECK (VALUE ~ '^\+994[0-9]{9}$');

CREATE DOMAIN percent_value AS numeric(5,2)
    CHECK (VALUE BETWEEN 0 AND 100);

CREATE TABLE hub (
    hub_id      integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hub_code    varchar(10) NOT NULL UNIQUE,
    name        varchar(80) NOT NULL,
    district    varchar(40) NOT NULL,
    latitude    lat_baku    NOT NULL,
    longitude   lon_baku    NOT NULL,
    pad_count   smallint    NOT NULL CHECK (pad_count BETWEEN 1 AND 50),
    opened_on   date        NOT NULL,
    UNIQUE (latitude, longitude)
);

CREATE TABLE drone_model (
    model_id          integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    manufacturer      varchar(60)  NOT NULL,
    model_name        varchar(60)  NOT NULL,
    max_payload_kg    numeric(5,2) NOT NULL CHECK (max_payload_kg > 0),
    max_range_km      numeric(5,1) NOT NULL CHECK (max_range_km > 0),
    cruise_speed_kmh  numeric(5,1) NOT NULL CHECK (cruise_speed_kmh BETWEEN 20 AND 150),
    battery_wh        integer      NOT NULL CHECK (battery_wh > 0),
    UNIQUE (manufacturer, model_name)
);

CREATE TABLE drone (
    drone_id         integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    serial_no        varchar(20)   NOT NULL UNIQUE,
    model_id         integer       NOT NULL REFERENCES drone_model (model_id) ON DELETE RESTRICT,
    home_hub_id      integer       NOT NULL REFERENCES hub (hub_id) ON DELETE RESTRICT,
    status           varchar(12)   NOT NULL DEFAULT 'available'
                     CHECK (status IN ('available', 'reserved', 'in_flight', 'charging', 'maintenance', 'retired')),
    battery_health   percent_value NOT NULL DEFAULT 100,
    commissioned_on  date          NOT NULL
);

CREATE TABLE customer (
    customer_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name      varchar(80)   NOT NULL,
    email          email_address NOT NULL UNIQUE,
    phone          phone_az      NOT NULL UNIQUE,
    registered_at  timestamptz   NOT NULL DEFAULT now()
);

CREATE TABLE delivery_address (
    customer_id  integer      NOT NULL REFERENCES customer (customer_id) ON DELETE CASCADE,
    address_no   smallint     NOT NULL CHECK (address_no BETWEEN 1 AND 20),
    label        varchar(30)  NOT NULL,
    street       varchar(120) NOT NULL,
    district     varchar(40)  NOT NULL,
    latitude     lat_baku     NOT NULL,
    longitude    lon_baku     NOT NULL,
    drop_method  varchar(12)  NOT NULL DEFAULT 'winch'
                 CHECK (drop_method IN ('rooftop_pad', 'yard', 'balcony_box', 'winch')),
    PRIMARY KEY (customer_id, address_no),
    UNIQUE (customer_id, label)
);

CREATE TABLE delivery_order (
    order_id       integer      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id    integer      NOT NULL,
    address_no     smallint     NOT NULL,
    origin_hub_id  integer      NOT NULL REFERENCES hub (hub_id),
    priority       varchar(10)  NOT NULL DEFAULT 'standard'
                   CHECK (priority IN ('standard', 'express', 'medical')),
    status         varchar(10)  NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'assigned', 'in_flight', 'delivered', 'failed', 'cancelled')),
    created_at     timestamptz  NOT NULL DEFAULT now(),
    price_azn      numeric(8,2) NOT NULL CHECK (price_azn >= 0),
    FOREIGN KEY (customer_id, address_no)
        REFERENCES delivery_address (customer_id, address_no) ON DELETE RESTRICT
);

CREATE TABLE package (
    package_id   integer      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id     integer      NOT NULL REFERENCES delivery_order (order_id) ON DELETE CASCADE,
    description  varchar(80)  NOT NULL,
    weight_kg    numeric(5,2) NOT NULL CHECK (weight_kg > 0 AND weight_kg <= 10),
    length_cm    smallint     NOT NULL CHECK (length_cm BETWEEN 1 AND 80),
    width_cm     smallint     NOT NULL CHECK (width_cm BETWEEN 1 AND 60),
    height_cm    smallint     NOT NULL CHECK (height_cm BETWEEN 1 AND 50),
    is_fragile   boolean      NOT NULL DEFAULT false
);

CREATE TABLE employee (
    employee_id  integer       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name    varchar(80)   NOT NULL,
    email        email_address NOT NULL UNIQUE,
    phone        phone_az      NOT NULL UNIQUE,
    hub_id       integer       NOT NULL REFERENCES hub (hub_id),
    role         varchar(10)   NOT NULL CHECK (role IN ('operator', 'technician')),
    hired_on     date          NOT NULL,
    UNIQUE (employee_id, role)
);

CREATE TABLE operator (
    employee_id             integer     PRIMARY KEY,
    role                    varchar(10) NOT NULL DEFAULT 'operator' CHECK (role = 'operator'),
    license_no              varchar(20) NOT NULL UNIQUE,
    license_expires_on      date        NOT NULL,
    max_concurrent_flights  smallint    NOT NULL DEFAULT 3 CHECK (max_concurrent_flights BETWEEN 1 AND 5),
    FOREIGN KEY (employee_id, role) REFERENCES employee (employee_id, role) ON DELETE CASCADE
);

CREATE TABLE technician (
    employee_id          integer     PRIMARY KEY,
    role                 varchar(10) NOT NULL DEFAULT 'technician' CHECK (role = 'technician'),
    certification_level  smallint    NOT NULL CHECK (certification_level BETWEEN 1 AND 3),
    specialty            varchar(12) NOT NULL CHECK (specialty IN ('airframe', 'battery', 'avionics', 'motors')),
    FOREIGN KEY (employee_id, role) REFERENCES employee (employee_id, role) ON DELETE CASCADE
);

CREATE TABLE airspace_zone (
    zone_id         integer     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            varchar(80) NOT NULL UNIQUE,
    zone_type       varchar(12) NOT NULL CHECK (zone_type IN ('no_fly', 'altitude_cap')),
    authority       varchar(80) NOT NULL,
    min_lat         lat_baku    NOT NULL,
    max_lat         lat_baku    NOT NULL,
    min_lon         lon_baku    NOT NULL,
    max_lon         lon_baku    NOT NULL,
    max_altitude_m  smallint    CHECK (max_altitude_m BETWEEN 0 AND 120),
    active_from     timestamptz NOT NULL,
    active_until    timestamptz,
    CHECK (min_lat < max_lat AND min_lon < max_lon),
    CHECK (active_until IS NULL OR active_until > active_from),
    CHECK ((zone_type = 'altitude_cap') = (max_altitude_m IS NOT NULL))
);

CREATE TABLE air_corridor (
    corridor_id  integer  GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    from_hub_id  integer  NOT NULL REFERENCES hub (hub_id),
    to_hub_id    integer  NOT NULL REFERENCES hub (hub_id),
    altitude_m   smallint NOT NULL CHECK (altitude_m BETWEEN 30 AND 120),
    is_active    boolean  NOT NULL DEFAULT true,
    CHECK (from_hub_id <> to_hub_id),
    UNIQUE (from_hub_id, to_hub_id)
);

CREATE TABLE flight (
    flight_id          integer      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id           integer      NOT NULL REFERENCES delivery_order (order_id),
    drone_id           integer      NOT NULL REFERENCES drone (drone_id),
    operator_id        integer      NOT NULL REFERENCES operator (employee_id),
    status             varchar(12)  NOT NULL DEFAULT 'planned'
                       CHECK (status IN ('planned', 'in_progress', 'completed', 'aborted')),
    planned_departure  timestamptz  NOT NULL,
    departed_at        timestamptz,
    delivered_at       timestamptz,
    landed_at          timestamptz,
    abort_reason       varchar(120),
    CHECK (landed_at IS NULL OR (departed_at IS NOT NULL AND landed_at > departed_at)),
    CHECK (delivered_at IS NULL OR (departed_at IS NOT NULL AND delivered_at > departed_at)),
    CHECK (delivered_at IS NULL OR landed_at IS NULL OR delivered_at < landed_at),
    CHECK ((status = 'aborted') = (abort_reason IS NOT NULL)),
    CHECK (status <> 'completed' OR (delivered_at IS NOT NULL AND landed_at IS NOT NULL)),
    CHECK (status <> 'in_progress' OR departed_at IS NOT NULL)
);

CREATE UNIQUE INDEX uq_flight_one_live_per_order
    ON flight (order_id) WHERE status <> 'aborted';

CREATE UNIQUE INDEX uq_flight_one_live_per_drone
    ON flight (drone_id) WHERE status IN ('planned', 'in_progress');

CREATE TABLE flight_waypoint (
    flight_id   integer     NOT NULL REFERENCES flight (flight_id) ON DELETE CASCADE,
    seq_no      smallint    NOT NULL CHECK (seq_no >= 1),
    latitude    lat_baku    NOT NULL,
    longitude   lon_baku    NOT NULL,
    altitude_m  smallint    NOT NULL CHECK (altitude_m BETWEEN 0 AND 120),
    action      varchar(10) NOT NULL DEFAULT 'pass' CHECK (action IN ('takeoff', 'pass', 'drop', 'land')),
    PRIMARY KEY (flight_id, seq_no)
);

CREATE TABLE telemetry (
    flight_id    integer       NOT NULL REFERENCES flight (flight_id) ON DELETE CASCADE,
    recorded_at  timestamptz   NOT NULL,
    latitude     lat_baku      NOT NULL,
    longitude    lon_baku      NOT NULL,
    altitude_m   numeric(5,1)  NOT NULL CHECK (altitude_m BETWEEN 0 AND 150),
    speed_kmh    numeric(5,1)  NOT NULL CHECK (speed_kmh >= 0),
    battery_pct  percent_value NOT NULL,
    PRIMARY KEY (flight_id, recorded_at)
);

CREATE TABLE maintenance_record (
    maintenance_id        integer       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    drone_id              integer       NOT NULL REFERENCES drone (drone_id),
    technician_id         integer       NOT NULL REFERENCES technician (employee_id),
    kind                  varchar(12)   NOT NULL CHECK (kind IN ('scheduled', 'repair', 'battery_swap', 'inspection')),
    opened_at             timestamptz   NOT NULL,
    closed_at             timestamptz,
    battery_health_after  percent_value,
    notes                 varchar(200),
    CHECK (closed_at IS NULL OR closed_at > opened_at),
    CHECK (battery_health_after IS NULL OR closed_at IS NOT NULL)
);

CREATE UNIQUE INDEX uq_maintenance_one_open_per_drone
    ON maintenance_record (drone_id) WHERE closed_at IS NULL;

CREATE TABLE drone_status_log (
    log_id      bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    drone_id    integer     NOT NULL REFERENCES drone (drone_id),
    old_status  varchar(12),
    new_status  varchar(12) NOT NULL,
    changed_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    changed_by  text        NOT NULL DEFAULT current_user
);
