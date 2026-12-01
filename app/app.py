import datetime as dt

import pandas as pd
import psycopg
import pydeck as pdk
import streamlit as st

st.set_page_config(page_title="Drone Delivery Control", layout="wide")

with st.sidebar:
    st.header("Database")
    settings = {
        "host": st.text_input("Host", "localhost"),
        "port": st.text_input("Port", "5432"),
        "user": st.text_input("User", "postgres"),
        "password": st.text_input("Password", type="password"),
        "dbname": st.text_input("Database", "drone_delivery"),
    }

OPTIONS = "-c search_path=drone_ops,public -c timezone=Asia/Baku"
ABORT_REASONS = [
    "Wind gusts above operating limit",
    "Low battery warning",
    "GPS signal degraded",
    "Recipient unavailable at drop point",
    "Obstacle detected in drop zone",
]


def connect():
    return psycopg.connect(**settings, options=OPTIONS)


def query(sql, params=None):
    with connect() as conn:
        cur = conn.execute(sql, params)
        return pd.DataFrame(cur.fetchall(), columns=[c.name for c in cur.description])


def scalar(sql, params=None):
    with connect() as conn:
        return conn.execute(sql, params).fetchone()[0]


def run(action, success):
    try:
        with connect() as conn:
            with conn.transaction():
                result = action(conn)
        st.success(success(result) if callable(success) else success)
        return result
    except psycopg.Error as error:
        message = error.diag.message_primary if error.diag else None
        st.error(f"Rolled back: {message or error}")
        return None


def airspace_map(route_flights=None, extra_points=None):
    zones = query("""
        SELECT name, zone_type, min_lat::float8, max_lat::float8, min_lon::float8, max_lon::float8
        FROM airspace_zone
        WHERE now() >= active_from AND (active_until IS NULL OR now() < active_until)""")
    zones["polygon"] = zones.apply(lambda z: [[z.min_lon, z.min_lat], [z.max_lon, z.min_lat],
                                              [z.max_lon, z.max_lat], [z.min_lon, z.max_lat]], axis=1)
    zones["color"] = zones["zone_type"].map({"no_fly": [214, 40, 40, 80], "altitude_cap": [230, 160, 20, 70]})
    hubs = query("SELECT hub_code, name, latitude::float8 AS lat, longitude::float8 AS lon FROM hub")
    layers = [
        pdk.Layer("PolygonLayer", zones, get_polygon="polygon", get_fill_color="color",
                  get_line_color=[90, 90, 90], line_width_min_pixels=1, pickable=True),
        pdk.Layer("ScatterplotLayer", hubs, get_position=["lon", "lat"], get_radius=180,
                  get_fill_color=[36, 64, 255], pickable=True),
    ]
    if route_flights:
        paths = query("""
            SELECT flight_id, array_agg(ARRAY[longitude::float8, latitude::float8] ORDER BY seq_no) AS path
            FROM flight_waypoint
            WHERE flight_id = ANY(%s)
            GROUP BY flight_id""", (list(route_flights),))
        layers.append(pdk.Layer("PathLayer", paths, get_path="path", get_color=[20, 140, 90],
                                width_min_pixels=3, pickable=True))
    if extra_points is not None and len(extra_points):
        layers.append(pdk.Layer("ScatterplotLayer", extra_points, get_position=["lon", "lat"],
                                get_radius=120, get_fill_color=[20, 20, 20], pickable=True))
    view = pdk.ViewState(latitude=40.405, longitude=49.88, zoom=11)
    st.pydeck_chart(pdk.Deck(layers=layers, initial_view_state=view,
                             tooltip={"text": "{name}{hub_code}{flight_id}"}))


st.title("Drone Delivery Control")

if not settings["password"]:
    st.info("Enter the database password in the sidebar to connect.")
    st.stop()

try:
    scalar("SELECT 1")
except psycopg.Error as error:
    st.error(f"Cannot connect: {error}")
    st.stop()

overview, dispatch, flights, fleet, new_order, routes = st.tabs(
    ["Overview", "Dispatch", "Flights", "Fleet", "New order", "Routes and airspace"])

with overview:
    kpi = query("""
        SELECT (SELECT count(*) FROM flight WHERE status IN ('planned', 'in_progress')) AS live_flights,
               (SELECT count(*) FROM delivery_order WHERE status = 'pending') AS pending_orders,
               (SELECT count(*) FROM drone WHERE status = 'available') AS drones_available,
               (SELECT count(*) FROM delivery_order
                WHERE status = 'delivered' AND created_at >= date_trunc('day', now())) AS delivered_today,
               (SELECT COALESCE(sum(price_azn), 0) FROM delivery_order
                WHERE status = 'delivered' AND created_at >= date_trunc('day', now())) AS revenue_today""").iloc[0]
    cols = st.columns(5)
    cols[0].metric("Live flights", int(kpi.live_flights))
    cols[1].metric("Pending orders", int(kpi.pending_orders))
    cols[2].metric("Drones available", int(kpi.drones_available))
    cols[3].metric("Delivered today", int(kpi.delivered_today))
    cols[4].metric("Revenue today, AZN", f"{kpi.revenue_today:.2f}")

    active = query("SELECT * FROM v_active_flights ORDER BY flight_id")
    positions = query("""
        SELECT last_latitude::float8 AS lat, last_longitude::float8 AS lon, drone AS name
        FROM v_active_flights WHERE last_latitude IS NOT NULL""")
    airspace_map(active["flight_id"].tolist(), positions)
    st.subheader("Active flights")
    st.dataframe(active, hide_index=True)

    st.subheader("Deliveries per hub, last 14 days")
    daily = query("""
        SELECT day, hub_code, delivered
        FROM v_hub_daily_stats
        WHERE day >= current_date - 14
        ORDER BY day""")
    st.line_chart(daily.pivot(index="day", columns="hub_code", values="delivered"))

with dispatch:
    pending = query("""
        SELECT order_id, created_at, priority, customer_name, district, origin_hub,
               distance_km, total_weight_kg, price_azn
        FROM v_order_details
        WHERE status = 'pending'
        ORDER BY created_at""")
    st.dataframe(pending, hide_index=True)
    if pending.empty:
        st.write("No pending orders.")
    else:
        order_id = st.selectbox("Order", pending["order_id"].tolist())
        hub = pending.loc[pending["order_id"] == order_id, "origin_hub"].iloc[0]
        operators = query("""
            SELECT o.employee_id, e.full_name, o.license_expires_on,
                   operator_active_flights(o.employee_id) AS live_flights, o.max_concurrent_flights
            FROM operator o
            JOIN employee e ON e.employee_id = o.employee_id
            JOIN hub h      ON h.hub_id = e.hub_id
            WHERE h.hub_code = %s
            ORDER BY o.employee_id""", (hub,))
        st.dataframe(operators, hide_index=True)
        operator_id = st.selectbox(
            "Operator", operators["employee_id"].tolist(),
            format_func=lambda i: operators.loc[operators["employee_id"] == i, "full_name"].iloc[0])
        when = st.radio("Departure", ["In 10 minutes", "Choose a time"], horizontal=True)
        departure = dt.datetime.now().astimezone() + dt.timedelta(minutes=10)
        if when == "Choose a time":
            day = st.date_input("Date", departure.date())
            clock = st.time_input("Time", departure.time().replace(second=0, microsecond=0))
            departure = dt.datetime.combine(day, clock).astimezone()
        if st.button("Dispatch", type="primary"):
            flight_id = run(
                lambda conn: conn.execute("CALL dispatch_order(%s, %s, %s, NULL)",
                                          (int(order_id), int(operator_id), departure)).fetchone()[0],
                lambda f: f"Order {order_id} dispatched as flight {f}")
            if flight_id:
                st.dataframe(query("""
                    SELECT seq_no, latitude, longitude, altitude_m, action
                    FROM flight_waypoint WHERE flight_id = %s ORDER BY seq_no""", (flight_id,)), hide_index=True)
                airspace_map([flight_id])

with flights:
    live = query("SELECT flight_id, status, drone, operator_name, order_id, customer_name FROM v_active_flights ORDER BY flight_id")
    st.dataframe(live, hide_index=True)
    if not live.empty:
        flight_id = st.selectbox("Flight", live["flight_id"].tolist())
        status = live.loc[live["flight_id"] == flight_id, "status"].iloc[0]
        left, middle, right = st.columns(3)
        if left.button("Start flight", disabled=status != "planned"):
            run(lambda conn: conn.execute("CALL start_flight(%s)", (int(flight_id),)), f"Flight {flight_id} departed")
        if middle.button("Complete delivery", disabled=status != "in_progress"):
            run(lambda conn: conn.execute("CALL complete_flight(%s)", (int(flight_id),)), f"Flight {flight_id} completed")
        reason = right.selectbox("Abort reason", ABORT_REASONS)
        if right.button("Abort flight"):
            run(lambda conn: conn.execute("CALL abort_flight(%s, %s)", (int(flight_id), reason)), f"Flight {flight_id} aborted")
        st.subheader("Latest telemetry")
        st.dataframe(query("""
            SELECT recorded_at, latitude, longitude, altitude_m, speed_kmh, battery_pct
            FROM telemetry WHERE flight_id = %s ORDER BY recorded_at DESC LIMIT 10""", (int(flight_id),)), hide_index=True)

with fleet:
    status = query("SELECT * FROM v_fleet_status ORDER BY hub_code, serial_no")
    st.dataframe(status, hide_index=True)
    left, right = st.columns(2)
    with left:
        st.subheader("Charging drones")
        charging = status.loc[status["status"] == "charging", "serial_no"].tolist()
        if charging:
            serial = st.selectbox("Drone", charging)
            if st.button("Mark ready"):
                run(lambda conn: conn.execute("CALL release_drone(%s)", (serial,)), f"{serial} is available")
        else:
            st.write("No drone is charging.")
        st.subheader("Recent status changes")
        st.dataframe(query("""
            SELECT l.changed_at, d.serial_no, l.old_status, l.new_status
            FROM drone_status_log l JOIN drone d ON d.drone_id = l.drone_id
            ORDER BY l.log_id DESC LIMIT 20"""), hide_index=True)
    with right:
        st.subheader("Maintenance")
        serial = st.selectbox("Drone to inspect", status["serial_no"].tolist())
        technicians = query("""
            SELECT t.employee_id, e.full_name, t.specialty
            FROM technician t
            JOIN employee e ON e.employee_id = t.employee_id
            JOIN drone d    ON d.home_hub_id = e.hub_id
            WHERE d.serial_no = %s""", (serial,))
        technician = st.selectbox(
            "Technician", technicians["employee_id"].tolist(),
            format_func=lambda i: technicians.loc[technicians["employee_id"] == i, "full_name"].iloc[0])
        kind = st.selectbox("Kind", ["inspection", "scheduled", "repair", "battery_swap"])
        if st.button("Open maintenance"):
            run(lambda conn: conn.execute("""
                INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at)
                SELECT drone_id, %s, %s, now() FROM drone WHERE serial_no = %s""",
                                          (int(technician), kind, serial)), f"{serial} is in maintenance")
        open_records = query("""
            SELECT m.maintenance_id, d.serial_no, m.kind, m.opened_at
            FROM maintenance_record m JOIN drone d ON d.drone_id = m.drone_id
            WHERE m.closed_at IS NULL ORDER BY m.opened_at""")
        st.dataframe(open_records, hide_index=True)
        if not open_records.empty:
            record = st.selectbox("Open record", open_records["maintenance_id"].tolist())
            health = st.number_input("Battery health after, %", 0.0, 100.0, 95.0)
            if st.button("Close maintenance"):
                run(lambda conn: conn.execute("CALL close_maintenance(%s, %s::numeric)", (int(record), health)),
                    f"Record {record} closed")

with new_order:
    email = st.text_input("Customer email", "kamala.rahimova@example.com")
    addresses = query("""
        SELECT a.customer_id, a.address_no, a.label, a.street, a.district,
               (SELECT h.hub_code FROM hub h
                ORDER BY distance_km(h.latitude, h.longitude, a.latitude, a.longitude) LIMIT 1) AS nearest_hub
        FROM delivery_address a
        JOIN customer c ON c.customer_id = a.customer_id
        WHERE c.email = %s
        ORDER BY a.address_no""", (email,))
    if addresses.empty:
        st.write("No customer with this email.")
    else:
        st.dataframe(addresses, hide_index=True)
        address_no = st.selectbox("Address", addresses["address_no"].tolist(),
                                  format_func=lambda n: addresses.loc[addresses["address_no"] == n, "label"].iloc[0])
        priority = st.selectbox("Priority", ["standard", "express", "medical"])
        packages = st.data_editor(
            pd.DataFrame([{"description": "Parcel", "weight_kg": 1.0, "length_cm": 30,
                           "width_cm": 20, "height_cm": 10, "is_fragile": False}]),
            num_rows="dynamic", hide_index=True)
        if st.button("Place order", type="primary"):
            chosen = addresses.loc[addresses["address_no"] == address_no].iloc[0]

            def place(conn):
                order_id = conn.execute("""
                    INSERT INTO delivery_order (customer_id, address_no, origin_hub_id, priority, price_azn)
                    SELECT %s, %s, hub_id, %s, 0 FROM hub WHERE hub_code = %s
                    RETURNING order_id""",
                                        (int(chosen.customer_id), int(address_no), priority, chosen.nearest_hub)).fetchone()[0]
                for p in packages.itertuples():
                    conn.execute("""
                        INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm, is_fragile)
                        VALUES (%s, %s, %s, %s, %s, %s, %s)""",
                                 (order_id, p.description, p.weight_kg, int(p.length_cm), int(p.width_cm),
                                  int(p.height_cm), bool(p.is_fragile)))
                conn.execute("""
                    UPDATE delivery_order
                    SET price_azn = delivery_price(order_distance_km(order_id), order_weight_kg(order_id), priority)
                    WHERE order_id = %s""", (order_id,))
                return order_id

            created = run(place, lambda o: f"Order {o} placed")
            if created:
                st.dataframe(query("SELECT * FROM v_order_details WHERE order_id = %s", (created,)), hide_index=True)

with routes:
    hubs = query("SELECT hub_code FROM hub ORDER BY hub_code")["hub_code"].tolist()
    left, right = st.columns(2)
    origin = left.selectbox("From hub", hubs, index=hubs.index("BIN"))
    target = right.selectbox("To hub", hubs, index=hubs.index("SBN"))
    st.subheader("Shortest corridor routes")
    st.dataframe(query("SELECT * FROM best_routes(%s, %s)", (origin, target)), hide_index=True)
    st.subheader("Airspace zones")
    st.dataframe(query("""
        SELECT name, zone_type, authority, max_altitude_m, active_from, active_until,
               now() >= active_from AND (active_until IS NULL OR now() < active_until) AS active_now
        FROM airspace_zone ORDER BY zone_id"""), hide_index=True)
    st.subheader("Check a point")
    a, b, c, d = st.columns(4)
    lat = a.number_input("Latitude", 40.25, 40.60, 40.369, format="%.6f")
    lon = b.number_input("Longitude", 49.60, 50.20, 49.843, format="%.6f")
    alt = c.number_input("Altitude, m", 0, 120, 90)
    day = d.date_input("Date", dt.date.today())
    zone = scalar("SELECT zone_conflict(%s::numeric, %s::numeric, %s::numeric, %s)",
                  (lat, lon, alt, dt.datetime.combine(day, dt.datetime.now().time()).astimezone()))
    if zone:
        st.error(f"Blocked by {zone}")
    else:
        st.success("Clear")
