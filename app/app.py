import datetime as dt
import html

import altair as alt
import pandas as pd
import psycopg
import pydeck as pdk
import streamlit as st

st.set_page_config(page_title="Drone Delivery Control", layout="wide", initial_sidebar_state="expanded")

STYLE = """
<style>
@import url('https://fonts.googleapis.com/css2?family=Archivo:wght@600;700;800;900&family=Inter:wght@400;500;600&family=JetBrains+Mono:wght@400;600&display=swap');
:root {
  --bg: #F6F6F3; --panel: #FFFFFF; --ink: #15161A; --muted: #62656D; --line: #E4E3DD; --soft: #EFEEE9;
  --accent: #2440FF; --ok: #13A26B; --warn: #B7791F; --bad: #D33A3A; --idle: #9A9DA5;
}
html, body, [class*="css"], .stApp { font-family: 'Inter', Arial, sans-serif; }
.stApp { background: var(--bg); }
header[data-testid="stHeader"] { background: transparent; }
.block-container { padding-top: 1.6rem; padding-bottom: 3rem; max-width: 1480px; }
h1, h2, h3, h4 { font-family: 'Archivo', Arial, sans-serif !important; letter-spacing: -0.02em; color: var(--ink); }
section[data-testid="stSidebar"] { background: var(--panel); border-right: 1px solid var(--line); }
div[data-testid="stTabs"] button[role="tab"] { font-family: 'Archivo', Arial, sans-serif; font-weight: 700; font-size: 15px; padding: 10px 4px; }
div[data-testid="stTabs"] button[aria-selected="true"] { color: var(--ink); }
div[data-testid="stTabs"] [data-baseweb="tab-highlight"] { background: var(--accent); height: 3px; }
div[data-testid="stTabs"] [data-baseweb="tab-border"] { background: var(--line); }
.stButton > button[kind="primary"] { background: var(--ink); border: 1px solid var(--ink); font-weight: 600; border-radius: 6px; }
.stButton > button[kind="primary"]:hover { background: var(--accent); border-color: var(--accent); }
.stButton > button[kind="secondary"] { border-radius: 6px; border: 1px solid var(--line); font-weight: 600; }
div[data-testid="stDataFrame"] { border: 1px solid var(--line); border-radius: 8px; overflow: hidden; background: var(--panel); }
div[data-testid="stDeckGlJsonChart"] { border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }

.topbar { display: flex; justify-content: space-between; align-items: center; gap: 16px; padding: 6px 0 18px; border-bottom: 1px solid var(--line); margin-bottom: 18px; flex-wrap: wrap; }
.brand { display: flex; align-items: center; gap: 14px; }
.mark { width: 44px; height: 44px; border-radius: 10px; background: var(--ink); display: grid; place-items: center; }
.brand .title { font-family: 'Archivo', Arial, sans-serif; font-weight: 900; font-size: 26px; letter-spacing: -0.03em; color: var(--ink); line-height: 1.1; }
.brand .sub { font-size: 13px; color: var(--muted); }
.live { display: flex; align-items: center; gap: 10px; padding: 8px 14px; border: 1px solid var(--line); border-radius: 999px; background: var(--panel); font-size: 14px; color: var(--ink); font-weight: 500; }
.mono { font-family: 'JetBrains Mono', monospace; font-size: 0.92em; }

.dot { width: 9px; height: 9px; border-radius: 50%; display: inline-block; flex: none; position: relative; background: var(--idle); }
.dot.ok { background: var(--ok); } .dot.blue { background: var(--accent); } .dot.warn { background: var(--warn); } .dot.bad { background: var(--bad); } .dot.idle { background: var(--idle); }
.dot.pulse::after { content: ""; position: absolute; inset: -5px; border-radius: 50%; border: 2px solid currentColor; color: inherit; animation: ring 1.8s ease-out infinite; }
.dot.ok.pulse::after { border-color: var(--ok); } .dot.blue.pulse::after { border-color: var(--accent); }
@keyframes ring { from { transform: scale(0.5); opacity: 0.9; } to { transform: scale(1.6); opacity: 0; } }

.kpis { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); border: 1px solid var(--line); border-radius: 10px; background: var(--panel); margin-bottom: 18px; overflow: hidden; }
.kpi { padding: 16px 20px; border-left: 1px solid var(--line); }
.kpi:first-child { border-left: none; }
.kpi .k { font-size: 13px; color: var(--muted); font-weight: 500; }
.kpi .v { font-family: 'Archivo', Arial, sans-serif; font-weight: 800; font-size: 34px; letter-spacing: -0.03em; color: var(--ink); line-height: 1.15; font-variant-numeric: tabular-nums; }
.kpi .h { font-size: 12px; color: var(--muted); }
@property --n { syntax: '<integer>'; inherits: false; initial-value: 0; }
.count { counter-reset: n var(--n); animation: count 900ms cubic-bezier(.2,.7,.2,1); }
.count::after { content: counter(n); }
@keyframes count { from { --n: 0; } }

.panel { background: var(--panel); border: 1px solid var(--line); border-radius: 10px; padding: 16px 18px; }
.panel h4 { margin: 0 0 10px; font-size: 16px; }
.label { font-size: 12px; color: var(--muted); font-weight: 600; letter-spacing: 0.02em; }
.status { display: inline-flex; align-items: center; gap: 8px; font-size: 13px; font-weight: 600; color: var(--ink); white-space: nowrap; }

.rows { width: 100%; border-collapse: collapse; font-size: 14px; border: none !important; margin: 0 !important; display: table !important; }
.rows tr, .rows td { border: none !important; background: transparent !important; }
.rows td { padding: 11px 8px !important; border-top: 1px solid var(--line) !important; vertical-align: middle; }
.rows td:first-child { white-space: nowrap; }
.rows tr:first-child td { border-top: none; }
.rows .main { font-weight: 600; color: var(--ink); }
.rows .meta { font-size: 12px; color: var(--muted); }
.batt { width: 92px; height: 6px; border-radius: 3px; background: var(--soft); overflow: hidden; }
.batt span { display: block; height: 100%; border-radius: 3px; background: var(--ok); transform-origin: left; animation: grow 700ms ease-out; }
.batt span.low { background: var(--bad); } .batt span.mid { background: var(--warn); }
@keyframes grow { from { transform: scaleX(0); } }

.dist { display: flex; height: 12px; border-radius: 6px; overflow: hidden; background: var(--soft); margin: 8px 0 10px; }
.dist span { display: block; height: 100%; transform-origin: left; animation: grow 800ms ease-out both; }
.legend { display: flex; flex-wrap: wrap; gap: 6px 18px; font-size: 13px; color: var(--ink); }
.legend b { font-variant-numeric: tabular-nums; }

.timeline { display: flex; align-items: stretch; gap: 0; margin: 8px 0 4px; overflow-x: auto; }
.wp { flex: 1 1 0; min-width: 120px; position: relative; padding: 16px 10px 0 0; }
.wp::before { content: ""; position: absolute; top: 5px; left: 0; right: 0; height: 2px; background: var(--accent); transform-origin: left; animation: grow 500ms ease-out both; animation-delay: calc(var(--i) * 140ms); }
.wp:last-child::before { right: 100%; }
.wp i { position: absolute; top: 0; left: 0; width: 12px; height: 12px; border-radius: 50%; background: var(--panel); border: 3px solid var(--accent); animation: pop 300ms ease-out both; animation-delay: calc(var(--i) * 140ms); }
.wp .a { font-weight: 700; font-size: 14px; color: var(--ink); text-transform: capitalize; }
.wp .m { font-size: 12px; color: var(--muted); }
@keyframes pop { from { transform: scale(0); } }

.route { display: flex; align-items: center; justify-content: space-between; gap: 16px; padding: 14px 16px; border: 1px solid var(--line); border-radius: 10px; background: var(--panel); margin-bottom: 10px; flex-wrap: wrap; }
.route.best { border-color: var(--accent); box-shadow: inset 3px 0 0 var(--accent); }
.hops { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
.hub { font-family: 'JetBrains Mono', monospace; font-weight: 600; font-size: 13px; padding: 3px 8px; border-radius: 5px; background: var(--soft); color: var(--ink); }
.arrow { color: var(--muted); font-size: 13px; }
.km { font-family: 'Archivo', Arial, sans-serif; font-weight: 800; font-size: 20px; color: var(--ink); white-space: nowrap; }
.tag { font-size: 11px; font-weight: 700; color: var(--accent); letter-spacing: 0.04em; text-transform: uppercase; }

@media (max-width: 900px) { .kpis { grid-template-columns: repeat(2, minmax(0, 1fr)); } .kpi { border-left: none; border-top: 1px solid var(--line); } }
@media (prefers-reduced-motion: reduce) { *, *::before, *::after { animation: none !important; } }
</style>
"""


def ui(markup):
    st.markdown(" ".join(line.strip() for line in markup.splitlines()), unsafe_allow_html=True)


ui(STYLE)

MARK = ('<svg width="26" height="26" viewBox="0 0 26 26" aria-hidden="true"><circle cx="13" cy="13" r="10" fill="none" '
        'stroke="#3A3D45" stroke-width="1.5"/><circle cx="13" cy="13" r="5" fill="none" stroke="#3A3D45" stroke-width="1.5"/>'
        '<path d="M13 13 L21 6" stroke="#6FD8B2" stroke-width="2.5" stroke-linecap="round"/><circle cx="21" cy="6" r="2.5" fill="#6FD8B2"/></svg>')

OPTIONS = "-c search_path=drone_ops,public -c timezone=Asia/Baku"
ABORT_REASONS = [
    "Wind gusts above operating limit",
    "Low battery warning",
    "GPS signal degraded",
    "Recipient unavailable at drop point",
    "Obstacle detected in drop zone",
]
STATUS_DOT = {"available": "ok", "reserved": "blue", "in_flight": "blue", "charging": "warn", "maintenance": "bad",
              "retired": "idle", "planned": "idle", "in_progress": "blue", "completed": "ok", "aborted": "bad"}
STATUS_COLOR = {"available": "#13A26B", "reserved": "#7D8CFF", "in_flight": "#2440FF", "charging": "#B7791F",
                "maintenance": "#D33A3A", "retired": "#9A9DA5"}

with st.sidebar:
    st.markdown("#### Database")
    settings = {
        "host": st.text_input("Host", "localhost"),
        "port": st.text_input("Port", "5432"),
        "user": st.text_input("User", "postgres"),
        "password": st.text_input("Password", type="password"),
        "dbname": st.text_input("Database", "drone_delivery"),
    }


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
        message = success(result) if callable(success) else success
        st.toast(message)
        st.success(message)
        return result
    except psycopg.Error as error:
        message = error.diag.message_primary if error.diag else None
        st.error(f"Rolled back: {message or error}")
        return None


def esc(value):
    return html.escape(str(value))


def status_label(status):
    return f'<span class="status"><span class="dot {STATUS_DOT.get(status, "idle")}"></span>{esc(status.replace("_", " "))}</span>'


def battery_bar(pct):
    if pct is None or pd.isna(pct):
        return '<span class="meta">no reading</span>'
    pct = float(pct)
    level = "low" if pct < 25 else "mid" if pct < 50 else ""
    return (f'<div style="display:flex;align-items:center;gap:8px"><div class="batt"><span class="{level}" '
            f'style="width:{pct:.0f}%"></span></div><span class="meta mono">{pct:.0f}%</span></div>')


def minutes_from_now(ts):
    if ts is None or pd.isna(ts):
        return None
    return (pd.Timestamp(ts) - pd.Timestamp.now(tz="Asia/Baku")).total_seconds() / 60


def airspace_map(route_flights=None, points=None, height=460):
    zones = query("""
        SELECT name, zone_type, min_lat::float8, max_lat::float8, min_lon::float8, max_lon::float8
        FROM airspace_zone
        WHERE now() >= active_from AND (active_until IS NULL OR now() < active_until)""")
    zones["polygon"] = zones.apply(lambda z: [[z.min_lon, z.min_lat], [z.max_lon, z.min_lat],
                                              [z.max_lon, z.max_lat], [z.min_lon, z.max_lat]], axis=1)
    zones["fill"] = zones["zone_type"].map({"no_fly": [211, 58, 58, 60], "altitude_cap": [183, 121, 31, 50]})
    zones["edge"] = zones["zone_type"].map({"no_fly": [211, 58, 58, 220], "altitude_cap": [183, 121, 31, 220]})
    zones["label"] = zones["name"] + " · " + zones["zone_type"].str.replace("_", " ")
    hubs = query("SELECT hub_code, name, latitude::float8 AS lat, longitude::float8 AS lon FROM hub")
    hubs["label"] = hubs["hub_code"] + " · " + hubs["name"]
    layers = [
        pdk.Layer("PolygonLayer", zones, get_polygon="polygon", get_fill_color="fill", get_line_color="edge",
                  line_width_min_pixels=2, pickable=True),
        pdk.Layer("ScatterplotLayer", hubs, get_position=["lon", "lat"], get_radius=170, get_fill_color=[21, 22, 26],
                  get_line_color=[255, 255, 255], line_width_min_pixels=2, stroked=True, pickable=True),
    ]
    if route_flights:
        paths = query("""
            SELECT flight_id, 'Flight ' || flight_id AS label,
                   array_agg(ARRAY[longitude::float8, latitude::float8] ORDER BY seq_no) AS path
            FROM flight_waypoint WHERE flight_id = ANY(%s) GROUP BY flight_id""", (list(route_flights),))
        layers.append(pdk.Layer("PathLayer", paths, get_path="path", get_color=[36, 64, 255], width_min_pixels=4,
                                joint_rounded=True, cap_rounded=True, pickable=True))
    if points is not None and len(points):
        layers.append(pdk.Layer("ScatterplotLayer", points, get_position=["lon", "lat"], get_radius=110,
                                get_fill_color=[19, 162, 107], get_line_color=[255, 255, 255], line_width_min_pixels=2,
                                stroked=True, pickable=True))
    view = pdk.ViewState(latitude=40.405, longitude=49.885, zoom=10.8, pitch=0)
    st.pydeck_chart(pdk.Deck(layers=layers, initial_view_state=view, map_provider="carto", map_style="light",
                             tooltip={"html": "<b>{label}</b>", "style": {"fontFamily": "Inter, Arial", "fontSize": "13px"}}),
                    height=height)


if not settings["password"]:
    ui(f'<div class="topbar"><div class="brand"><div class="mark">{MARK}</div><div><div class="title">'
            'Drone Delivery Control</div><div class="sub">Dispatcher console · drone_ops</div></div></div></div>')
    st.info("Enter the database password in the sidebar to connect.")
    st.stop()

try:
    version = scalar("SELECT split_part(version(), ' ', 2)")
except psycopg.Error as error:
    st.error(f"Cannot connect: {error}")
    st.stop()

with st.sidebar:
    ui(f'<div class="status" style="margin-top:8px"><span class="dot ok"></span>Connected · PostgreSQL {esc(version)}</div>')

kpi = query("""
    SELECT (SELECT count(*) FROM flight WHERE status = 'in_progress') AS in_air,
           (SELECT count(*) FROM flight WHERE status = 'planned') AS planned,
           (SELECT count(*) FROM delivery_order WHERE status = 'pending') AS pending,
           (SELECT count(*) FROM drone WHERE status = 'available') AS available,
           (SELECT count(*) FROM drone WHERE status <> 'retired') AS fleet,
           (SELECT count(*) FROM delivery_order
            WHERE status = 'delivered' AND created_at >= date_trunc('day', now())) AS delivered_today,
           (SELECT COALESCE(sum(price_azn), 0) FROM delivery_order
            WHERE status = 'delivered' AND created_at >= date_trunc('day', now())) AS revenue_today""").iloc[0]
in_air = int(kpi.in_air)
live_text = (f"{in_air} flight{'s' if in_air != 1 else ''} in the air" if in_air else "No flights in the air")
ui(f"""
<div class="topbar">
  <div class="brand"><div class="mark">{MARK}</div>
    <div><div class="title">Drone Delivery Control</div><div class="sub">Dispatcher console · Baku · {dt.datetime.now().strftime('%d %b %Y, %H:%M')}</div></div>
  </div>
  <div class="live"><span class="dot {'blue pulse' if in_air else 'idle'}"></span>{live_text}</div>
</div>""")

overview, dispatch, flights, fleet, new_order, routes = st.tabs(
    ["Overview", "Dispatch", "Flights", "Fleet", "New order", "Routes and airspace"])

with overview:
    revenue = float(kpi.revenue_today)
    tiles = [("In the air", int(kpi.in_air), f"{int(kpi.planned)} more planned"),
             ("Pending orders", int(kpi.pending), "waiting for a drone"),
             ("Drones available", int(kpi.available), f"of {int(kpi.fleet)} in service"),
             ("Delivered today", int(kpi.delivered_today), "since midnight"),
             ("Revenue today", int(revenue), f"AZN · {revenue:,.2f} exact")]
    ui('<div class="kpis">' + "".join(
        f'<div class="kpi"><div class="k">{esc(k)}</div><div class="v count" style="--n:{v}" aria-label="{v}"></div>'
        f'<div class="h">{esc(h)}</div></div>' for k, v, h in tiles) + "</div>")

    active = query("""
        SELECT v.flight_id, v.status, v.drone, v.operator_name, v.customer_name, v.destination_district,
               h.hub_code, v.planned_departure, v.last_seen_at, v.last_battery_pct,
               v.last_latitude::float8 AS lat, v.last_longitude::float8 AS lon
        FROM v_active_flights v
        JOIN delivery_order o ON o.order_id = v.order_id
        JOIN hub h ON h.hub_id = o.origin_hub_id
        ORDER BY v.status DESC, v.flight_id""")
    left, right = st.columns([1.65, 1])
    with left:
        positions = active.dropna(subset=["lat"]).assign(label=lambda d: d["drone"] + " · flight " + d["flight_id"].astype(str))
        airspace_map(active["flight_id"].tolist(), positions[["lat", "lon", "label"]] if len(positions) else None)
        ui('<div class="legend" style="margin-top:8px"><span class="status"><span class="dot bad"></span>no-fly zone</span>'
                '<span class="status"><span class="dot warn"></span>altitude limit</span><span class="status">'
                '<span class="dot blue"></span>planned route</span><span class="status"><span class="dot ok"></span>drone position</span></div>')
    with right:
        rows = []
        for r in active.itertuples():
            if r.status == "in_progress":
                seen = minutes_from_now(r.last_seen_at)
                when = f"seen {abs(seen):.0f} min ago" if seen is not None else "airborne"
            else:
                due = minutes_from_now(r.planned_departure)
                when = f"departs in {max(due, 0):.0f} min" if due is not None else "planned"
            rows.append(f'<tr><td><div class="main mono">{r.flight_id}</div><div class="meta">{esc(r.drone)}</div></td>'
                        f'<td><div class="main">{esc(r.hub_code)} → {esc(r.destination_district)}</div><div class="meta">{esc(r.operator_name)} · {esc(when)}</div></td>'
                        f'<td>{status_label(r.status)}<div style="margin-top:6px">{battery_bar(r.last_battery_pct)}</div></td></tr>')
        body = "".join(rows) if rows else '<tr><td class="meta">No active flights.</td></tr>'
        ui(f'<div class="panel"><h4>Active flights</h4><table class="rows">{body}</table></div>')

    st.markdown("#### Last 14 days")
    daily = query("""
        SELECT day, sum(delivered)::int AS delivered, sum(revenue_azn)::float8 AS revenue
        FROM v_hub_daily_stats WHERE day >= current_date - 14 GROUP BY day ORDER BY day""")
    hubs_14 = query("""
        SELECT hub_code AS hub, sum(delivered)::int AS delivered, sum(failed)::int AS failed,
               round(avg(avg_minutes_to_door), 1)::float8 AS avg_minutes, round(sum(revenue_azn), 2)::float8 AS revenue_azn
        FROM v_hub_daily_stats WHERE day >= current_date - 14 GROUP BY hub_code ORDER BY delivered DESC""")
    c1, c2 = st.columns([1.65, 1])
    with c1:
        chart = (alt.Chart(daily).mark_bar(color="#2440FF", cornerRadiusTopLeft=3, cornerRadiusTopRight=3)
                 .encode(x=alt.X("day:T", title=None, axis=alt.Axis(format="%d %b", labelColor="#62656D", grid=False)),
                         y=alt.Y("delivered:Q", title="Deliveries", axis=alt.Axis(labelColor="#62656D", gridColor="#ECEBE6")),
                         tooltip=[alt.Tooltip("day:T", format="%d %b"), "delivered:Q", alt.Tooltip("revenue:Q", format=",.2f")])
                 .properties(height=260).configure_view(strokeWidth=0))
        st.altair_chart(chart, use_container_width=True)
    with c2:
        st.dataframe(hubs_14, hide_index=True, use_container_width=True, height=300,
                     column_config={"hub": "Hub", "delivered": st.column_config.ProgressColumn(
                         "Delivered", min_value=0, max_value=int(hubs_14["delivered"].max() or 1), format="%d"),
                         "failed": "Failed", "avg_minutes": st.column_config.NumberColumn("Min to door", format="%.1f"),
                         "revenue_azn": st.column_config.NumberColumn("AZN", format="%.2f")})

with dispatch:
    pending = query("""
        SELECT order_id, created_at, priority, customer_name, district, origin_hub,
               distance_km::float8 AS distance_km, total_weight_kg::float8 AS weight_kg, price_azn::float8 AS price_azn
        FROM v_order_details WHERE status = 'pending' ORDER BY created_at""")
    if pending.empty:
        st.info("No pending orders. Place one in the New order tab.")
    else:
        left, right = st.columns([1.35, 1])
        with left:
            st.markdown("#### Pending orders")
            st.caption("Select a row to dispatch it.")
            picked = st.dataframe(
                pending, hide_index=True, use_container_width=True, on_select="rerun", selection_mode="single-row",
                key="pending_table",
                column_config={"order_id": st.column_config.NumberColumn("Order", format="%d"),
                               "created_at": st.column_config.DatetimeColumn("Created", format="HH:mm"),
                               "priority": "Priority", "customer_name": "Customer", "district": "District",
                               "origin_hub": "Hub", "distance_km": st.column_config.NumberColumn("km", format="%.2f"),
                               "weight_kg": st.column_config.NumberColumn("kg", format="%.2f"),
                               "price_azn": st.column_config.NumberColumn("AZN", format="%.2f")})
            selected = picked.selection.rows[0] if picked.selection.rows else 0
            order = pending.iloc[selected]
        with right:
            st.markdown(f"#### Order {int(order.order_id)}")
            ui(f'<div class="panel"><div class="label">Customer</div><div class="main" style="font-weight:600">'
                    f'{esc(order.customer_name)} · {esc(order.district)}</div>'
                    f'<div class="meta" style="color:#62656D;font-size:13px;margin-top:4px">{esc(order.priority)} · '
                    f'{order.weight_kg:.2f} kg · {order.distance_km:.2f} km from {esc(order.origin_hub)} · {order.price_azn:.2f} AZN</div></div>')
            operators = query("""
                SELECT o.employee_id, e.full_name, o.license_expires_on, operator_active_flights(o.employee_id) AS live_flights,
                       o.max_concurrent_flights
                FROM operator o JOIN employee e ON e.employee_id = o.employee_id JOIN hub h ON h.hub_id = e.hub_id
                WHERE h.hub_code = %s ORDER BY o.employee_id""", (order.origin_hub,))
            today = dt.date.today()

            def operator_label(i):
                r = operators.loc[operators["employee_id"] == i].iloc[0]
                state = (f"license expired {r.license_expires_on:%d %b}" if r.license_expires_on < today
                         else f"{int(r.live_flights)}/{int(r.max_concurrent_flights)} live flights")
                return f"{r.full_name} · {state}"

            operator_id = st.radio("Remote pilot", operators["employee_id"].tolist(), format_func=operator_label,
                                   key=f"op_{int(order.order_id)}")
            when = st.segmented_control("Departure", ["In 10 minutes", "Choose a time"], default="In 10 minutes")
            departure = dt.datetime.now().astimezone() + dt.timedelta(minutes=10)
            if when == "Choose a time":
                d1, d2 = st.columns(2)
                day = d1.date_input("Date", departure.date())
                clock = d2.time_input("Time", departure.time().replace(second=0, microsecond=0))
                departure = dt.datetime.combine(day, clock).astimezone()
            go = st.button("Dispatch order", type="primary", use_container_width=True)
        if go:
            flight_id = run(
                lambda conn: conn.execute("CALL dispatch_order(%s, %s, %s, NULL)",
                                          (int(order.order_id), int(operator_id), departure)).fetchone()[0],
                lambda f: f"Order {int(order.order_id)} dispatched as flight {f}")
            if flight_id:
                waypoints = query("""
                    SELECT w.seq_no, w.action, w.altitude_m, d.serial_no
                    FROM flight_waypoint w JOIN flight f ON f.flight_id = w.flight_id JOIN drone d ON d.drone_id = f.drone_id
                    WHERE w.flight_id = %s ORDER BY w.seq_no""", (flight_id,))
                st.markdown(f"#### Flight {flight_id} · {esc(waypoints['serial_no'].iloc[0])}")
                ui('<div class="panel"><div class="timeline">' + "".join(
                    f'<div class="wp" style="--i:{i}"><i></i><div class="a">{esc(w.action)}</div><div class="m">waypoint {w.seq_no} · {w.altitude_m} m</div></div>'
                    for i, w in enumerate(waypoints.itertuples())) + "</div></div>")
                airspace_map([flight_id], height=380)

with flights:
    live = query("""
        SELECT flight_id, status, drone, operator_name, order_id, customer_name, destination_district,
               last_battery_pct::float8 AS battery
        FROM v_active_flights ORDER BY flight_id""")
    if live.empty:
        st.info("No planned or active flights.")
    else:
        left, right = st.columns([1.35, 1])
        with left:
            st.markdown("#### Planned and active flights")
            st.caption("Select a row to act on it.")
            picked = st.dataframe(
                live, hide_index=True, use_container_width=True, on_select="rerun", selection_mode="single-row",
                key="flight_table",
                column_config={"flight_id": st.column_config.NumberColumn("Flight", format="%d"), "status": "Status",
                               "drone": "Drone", "operator_name": "Pilot",
                               "order_id": st.column_config.NumberColumn("Order", format="%d"),
                               "customer_name": "Customer", "destination_district": "To",
                               "battery": st.column_config.ProgressColumn("Battery", min_value=0, max_value=100, format="%.0f%%")})
            flight = live.iloc[picked.selection.rows[0] if picked.selection.rows else 0]
            flight_id = int(flight.flight_id)
        with right:
            st.markdown(f"#### Flight {flight_id}")
            ui(f'<div class="panel">{status_label(flight.status)}<div class="meta" style="color:#62656D;font-size:13px;margin-top:6px">'
                    f'{esc(flight.drone)} · {esc(flight.operator_name)} · to {esc(flight.customer_name)}, {esc(flight.destination_district)}</div></div>')
            a, b = st.columns(2)
            if a.button("Start flight", disabled=flight.status != "planned", use_container_width=True):
                run(lambda conn: conn.execute("CALL start_flight(%s)", (flight_id,)), f"Flight {flight_id} departed")
            if b.button("Complete delivery", type="primary", disabled=flight.status != "in_progress", use_container_width=True):
                run(lambda conn: conn.execute("CALL complete_flight(%s)", (flight_id,)), f"Flight {flight_id} completed")
            reason = st.selectbox("Abort reason", ABORT_REASONS)
            if st.button("Abort flight", use_container_width=True):
                run(lambda conn: conn.execute("CALL abort_flight(%s, %s)", (flight_id, reason)), f"Flight {flight_id} aborted")
        readings = query("""
            SELECT recorded_at, altitude_m::float8 AS altitude_m, speed_kmh::float8 AS speed_kmh, battery_pct::float8 AS battery_pct
            FROM telemetry WHERE flight_id = %s ORDER BY recorded_at""", (flight_id,))
        st.markdown("#### Telemetry")
        if readings.empty:
            st.caption("No telemetry yet: the flight has not departed.")
        else:
            long = readings.melt("recorded_at", ["altitude_m", "battery_pct"], var_name="series", value_name="value")
            chart = (alt.Chart(long).mark_line(strokeWidth=2.5, point=True)
                     .encode(x=alt.X("recorded_at:T", title=None, axis=alt.Axis(format="%H:%M:%S", labelColor="#62656D", grid=False)),
                             y=alt.Y("value:Q", title=None, axis=alt.Axis(labelColor="#62656D", gridColor="#ECEBE6")),
                             color=alt.Color("series:N", scale=alt.Scale(range=["#2440FF", "#13A26B"]),
                                             legend=alt.Legend(orient="top", title=None)))
                     .properties(height=240).configure_view(strokeWidth=0))
            st.altair_chart(chart, use_container_width=True)

with fleet:
    status = query("""
        SELECT serial_no, model, hub_code, status, battery_health::float8 AS battery_health,
               hours_since_inspection::float8 AS hours, completed_flights, dispatch_blocker
        FROM v_fleet_status ORDER BY hub_code, serial_no""")
    status["dispatch_blocker"] = status["dispatch_blocker"].fillna("")
    counts = status["status"].value_counts()
    total = int(counts.sum())
    order_keys = [k for k in STATUS_COLOR if k in counts]
    ui('<div class="panel"><h4>Fleet</h4><div class="dist">' + "".join(
        f'<span style="width:{counts[k] / total * 100:.2f}%;background:{STATUS_COLOR[k]};animation-delay:{i * 90}ms" title="{k}"></span>'
        for i, k in enumerate(order_keys)) + '</div><div class="legend">' + "".join(
        f'<span class="status"><span class="dot {STATUS_DOT[k]}"></span>{esc(k.replace("_", " "))} <b>{int(counts[k])}</b></span>'
        for k in order_keys) + "</div></div>")
    hubs = ["All"] + sorted(status["hub_code"].unique().tolist())
    hub_filter = st.segmented_control("Hub", hubs, default="All", key="fleet_hub")
    shown = status if hub_filter in (None, "All") else status[status["hub_code"] == hub_filter]
    st.dataframe(shown, hide_index=True, use_container_width=True, height=420,
                 column_config={"serial_no": "Drone", "model": "Model", "hub_code": "Hub", "status": "Status",
                                "battery_health": st.column_config.ProgressColumn("Battery health", min_value=0, max_value=100, format="%.0f%%"),
                                "hours": st.column_config.ProgressColumn("Hours since inspection", min_value=0, max_value=8, format="%.1f h"),
                                "completed_flights": st.column_config.NumberColumn("Flights", format="%d"),
                                "dispatch_blocker": st.column_config.TextColumn("Why it cannot fly", width="large")})
    left, right = st.columns(2)
    with left:
        st.markdown("#### Charging")
        charging = status.loc[status["status"] == "charging", "serial_no"].tolist()
        if charging:
            serial = st.selectbox("Drone", charging, key="charging_drone")
            if st.button("Mark ready", type="primary"):
                run(lambda conn: conn.execute("CALL release_drone(%s)", (serial,)), f"{serial} is available")
        else:
            st.caption("No drone is charging.")
        st.markdown("#### Status changes")
        log = query("""
            SELECT l.changed_at, d.serial_no, l.old_status, l.new_status
            FROM drone_status_log l JOIN drone d ON d.drone_id = l.drone_id ORDER BY l.log_id DESC LIMIT 20""")
        if log.empty:
            st.caption("No changes yet. Dispatch or complete a flight to see the audit trigger write here.")
        else:
            st.dataframe(log, hide_index=True, use_container_width=True,
                         column_config={"changed_at": st.column_config.DatetimeColumn("When", format="HH:mm:ss"),
                                        "serial_no": "Drone", "old_status": "From", "new_status": "To"})
    with right:
        st.markdown("#### Maintenance")
        serial = st.selectbox("Drone to inspect", status["serial_no"].tolist(), key="inspect_drone")
        technicians = query("""
            SELECT t.employee_id, e.full_name, t.specialty
            FROM technician t JOIN employee e ON e.employee_id = t.employee_id JOIN drone d ON d.home_hub_id = e.hub_id
            WHERE d.serial_no = %s""", (serial,))
        technician = st.selectbox(
            "Technician", technicians["employee_id"].tolist(),
            format_func=lambda i: "{} · {}".format(*technicians.loc[technicians["employee_id"] == i, ["full_name", "specialty"]].iloc[0]))
        kind = st.selectbox("Kind", ["inspection", "scheduled", "repair", "battery_swap"])
        if st.button("Open maintenance"):
            run(lambda conn: conn.execute("""
                INSERT INTO maintenance_record (drone_id, technician_id, kind, opened_at)
                SELECT drone_id, %s, %s, now() FROM drone WHERE serial_no = %s""", (int(technician), kind, serial)),
                f"{serial} is in maintenance")
        open_records = query("""
            SELECT m.maintenance_id, d.serial_no, m.kind, m.opened_at
            FROM maintenance_record m JOIN drone d ON d.drone_id = m.drone_id
            WHERE m.closed_at IS NULL ORDER BY m.opened_at""")
        if not open_records.empty:
            record = st.selectbox("Open record", open_records["maintenance_id"].tolist(),
                                  format_func=lambda i: "#{} · {} · {}".format(i, *open_records.loc[open_records["maintenance_id"] == i, ["serial_no", "kind"]].iloc[0]))
            health = st.slider("Battery health after, %", 0.0, 100.0, 95.0, 0.5)
            if st.button("Close maintenance", type="primary"):
                run(lambda conn: conn.execute("CALL close_maintenance(%s, %s::numeric)", (int(record), health)),
                    f"Record {record} closed")

with new_order:
    email = st.text_input("Customer email", "kamala.rahimova@example.com")
    addresses = query("""
        SELECT a.customer_id, a.address_no, a.label, a.street, a.district,
               (SELECT h.hub_code FROM hub h
                ORDER BY distance_km(h.latitude, h.longitude, a.latitude, a.longitude) LIMIT 1) AS nearest_hub
        FROM delivery_address a JOIN customer c ON c.customer_id = a.customer_id
        WHERE c.email = %s ORDER BY a.address_no""", (email,))
    if addresses.empty:
        st.warning("No customer with this email.")
    else:
        left, right = st.columns([1, 1.3])
        with left:
            address_no = st.radio("Deliver to", addresses["address_no"].tolist(),
                                  format_func=lambda n: "{} · {}, {} · from {}".format(
                                      *addresses.loc[addresses["address_no"] == n, ["label", "street", "district", "nearest_hub"]].iloc[0]))
            priority = st.segmented_control("Priority", ["standard", "express", "medical"], default="standard")
        with right:
            packages = st.data_editor(
                pd.DataFrame([{"description": "Parcel", "weight_kg": 1.0, "length_cm": 30, "width_cm": 20, "height_cm": 10, "is_fragile": False}]),
                num_rows="dynamic", hide_index=True, use_container_width=True,
                column_config={"weight_kg": st.column_config.NumberColumn("kg", min_value=0.01, step=0.1, format="%.2f"),
                               "length_cm": st.column_config.NumberColumn("L cm", step=1),
                               "width_cm": st.column_config.NumberColumn("W cm", step=1),
                               "height_cm": st.column_config.NumberColumn("H cm", step=1),
                               "is_fragile": st.column_config.CheckboxColumn("Fragile")})
        if st.button("Place order", type="primary"):
            items = packages.dropna(subset=["description", "weight_kg", "length_cm", "width_cm", "height_cm"])
            if items.empty:
                st.error("Add at least one complete package row.")
            else:
                chosen = addresses.loc[addresses["address_no"] == address_no].iloc[0]

                def place(conn):
                    order_id = conn.execute("""
                        INSERT INTO delivery_order (customer_id, address_no, origin_hub_id, priority, price_azn)
                        SELECT %s, %s, hub_id, %s, 0 FROM hub WHERE hub_code = %s RETURNING order_id""",
                                            (int(chosen.customer_id), int(address_no), priority or "standard", chosen.nearest_hub)).fetchone()[0]
                    for p in items.itertuples():
                        conn.execute("""
                            INSERT INTO package (order_id, description, weight_kg, length_cm, width_cm, height_cm, is_fragile)
                            VALUES (%s, %s, %s, %s, %s, %s, %s)""",
                                     (order_id, p.description, float(p.weight_kg), int(p.length_cm), int(p.width_cm),
                                      int(p.height_cm), bool(p.is_fragile)))
                    conn.execute("""
                        UPDATE delivery_order
                        SET price_azn = delivery_price(order_distance_km(order_id), order_weight_kg(order_id), priority)
                        WHERE order_id = %s""", (order_id,))
                    return order_id

                created = run(place, lambda o: f"Order {o} placed")
                if created:
                    st.dataframe(query("SELECT * FROM v_order_details WHERE order_id = %s", (created,)),
                                 hide_index=True, use_container_width=True)

with routes:
    hub_codes = query("SELECT hub_code FROM hub ORDER BY hub_code")["hub_code"].tolist()
    left, right = st.columns([1, 1.2])
    with left:
        st.markdown("#### Corridor routes")
        a, b = st.columns(2)
        origin = a.selectbox("From hub", hub_codes, index=hub_codes.index("BIN"))
        target = b.selectbox("To hub", hub_codes, index=hub_codes.index("SBN"))
        found = query("SELECT route, hops, total_km::float8 AS total_km FROM best_routes(%s, %s)", (origin, target))
        if found.empty:
            st.caption("No active corridor connects these hubs.")
        for i, r in enumerate(found.itertuples()):
            hops = '<span class="arrow">→</span>'.join(f'<span class="hub">{esc(h)}</span>' for h in r.route.split(" -> "))
            ui(f'<div class="route{" best" if i == 0 else ""}"><div><div class="tag">{"Shortest" if i == 0 else f"Option {i + 1}"} · {r.hops} hops</div>'
                    f'<div class="hops" style="margin-top:6px">{hops}</div></div><div class="km">{r.total_km:.1f} km</div></div>')
        st.markdown("#### Check a point")
        c1, c2, c3 = st.columns(3)
        lat = c1.number_input("Latitude", 40.25, 40.60, 40.369, format="%.6f")
        lon = c2.number_input("Longitude", 49.60, 50.20, 49.843, format="%.6f")
        alt_m = c3.number_input("Altitude, m", 0, 120, 90)
        day = st.date_input("Date", dt.date.today(), key="check_day")
        zone = scalar("SELECT zone_conflict(%s::numeric, %s::numeric, %s::numeric, %s)",
                      (lat, lon, alt_m, dt.datetime.combine(day, dt.datetime.now().time()).astimezone()))
        if zone:
            st.error(f"Blocked by {zone}")
        else:
            st.success("Clear to fly")
    with right:
        st.markdown("#### Airspace zones")
        zones = query("""
            SELECT name, zone_type, authority, max_altitude_m, active_from, active_until,
                   now() >= active_from AND (active_until IS NULL OR now() < active_until) AS active_now
            FROM airspace_zone ORDER BY active_now DESC, zone_id""")
        rows = "".join(
            f'<tr><td><div class="main">{esc(z.name)}</div><div class="meta">{esc(z.authority)}</div></td>'
            f'<td class="meta">{esc(z.zone_type.replace("_", " "))}{f" · {int(z.max_altitude_m)} m" if pd.notna(z.max_altitude_m) else ""}</td>'
            f'<td><span class="status"><span class="dot {"bad" if z.active_now and z.zone_type == "no_fly" else "warn" if z.active_now else "idle"}"></span>'
            f'{"active" if z.active_now else ("ended" if pd.notna(z.active_until) and z.active_until < pd.Timestamp.now(tz="Asia/Baku") else "scheduled")}</span></td></tr>'
            for z in zones.itertuples())
        ui(f'<div class="panel"><table class="rows">{rows}</table></div>')
        airspace_map(height=360)
