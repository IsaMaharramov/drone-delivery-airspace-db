# Autonomous Drone Delivery and Airspace Routing Management System

IS 305 Database Fundamentals, final project. Isa Maharramov.

A PostgreSQL database for a drone delivery operator in Baku. It stores hubs, drones and drone models, customers and their addresses, orders and packages, remote pilots and technicians, airspace zones and air corridors, flights with planned waypoints, flight telemetry and maintenance history. The database itself enforces the safety rules: a drone that is busy, has a weak battery or is overdue for inspection cannot be dispatched, an operator with an expired license or too many live flights cannot supervise a new one, and no route leg may cross an active no-fly zone or fly above an altitude cap.

## Requirements

- PostgreSQL 14 or newer (tested on PostgreSQL 18.4)
- psql or DataGrip

## Build the database

From the `sql` folder in PowerShell:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -f 00_create_database.sql
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -d drone_delivery -f run_all.sql
```

The build takes about 45 seconds. The data generator is seeded, so the same rows are produced on every run. Timestamps are relative to the moment of loading, so the last 180 days of history always end today and the live orders, flights and zones are always current.

In DataGrip, create the `drone_delivery` database, then open and run the files `01` to `06` and `09` in order with the `drone_delivery` database selected. The schema script sets the default search path of the database to `drone_ops`.

## Scripts

| File | Content |
|------|---------|
| `00_create_database.sql` | creates the `drone_delivery` database |
| `01_schema.sql` | schema, domains, 17 tables, keys, unique and check constraints |
| `02_functions.sql` | distance, pricing, airspace and maintenance functions, route planning, corridor routing |
| `03_data.sql` | test data: 180 days of orders, flights, waypoints, telemetry and maintenance, plus live orders |
| `04_views.sql` | fleet status, active flights, order details, hub daily statistics, active airspace |
| `05_procedures.sql` | dispatch, start, complete and abort a flight, release a drone, close maintenance |
| `06_triggers.sql` | flight validation, status synchronisation, airspace check, drone status log, maintenance state |
| `07_queries.sql` | 37 queries from basic SELECT to window functions and recursive CTEs |
| `08_transactions.sql` | COMMIT, ROLLBACK and SAVEPOINT examples |
| `09_indexes_performance.sql` | indexes with EXPLAIN ANALYZE before and after |
| `run_all.sql` | runs 01 to 06 and 09 in psql |

`07_queries.sql` and `08_transactions.sql` are meant to be run by hand. `08_transactions.sql` contains statements that fail on purpose to show ROLLBACK, and it changes data, so rebuild the database before running it a second time.

## Application

The dispatcher application in `app/` is written in Python with Streamlit and psycopg 3. From the `app` folder:

```powershell
python -m pip install -r requirements.txt
```

```powershell
python -m streamlit run app.py
```

Running both through `python -m` makes sure the packages and Streamlit come from the same Python installation.

Enter the database password in the sidebar. The tabs are Overview (KPIs and a map of zones, hubs and live routes), Dispatch, Flights, Fleet, New order, and Routes and airspace. The application holds no business rules; it calls the procedures and views, runs every action in one transaction and shows the database error when a rule rolls an action back.

## Folders

| Folder | Content |
|--------|---------|
| `sql/` | scripts 00 to 09 and `run_all.sql` |
| `diagrams/` | ER diagram, EER diagram and relational schema diagram (SVG and PNG) |
| `app/` | dispatcher application |
| `report/` | project report (DOCX and PDF) |
| `presentation/` | presentation slides (PPTX with speaker notes, and PDF) |

## Data volume

| Table | Rows |
|-------|------|
| delivery_order | about 20,000 |
| package | about 28,000 |
| flight | about 20,000 |
| flight_waypoint | about 100,000 |
| telemetry | about 265,000 |
| maintenance_record | about 1,100 |
| customer | 2,402 |

## Live demo rows

Orders 50001 to 50015 are the current operating day: 50001 to 50010 are pending, 50011 to 50013 are in flight, 50014 and 50015 are planned. Flights of the live orders use the same numbers. Useful cases:

| Order | Case |
|-------|------|
| 50003 | route from the Sabail hub has to go around the National Flag Square ceremony zone |
| 50007 | 7.5 kg order that no drone model can carry |
| 50010 | delivery to the Olympic Stadium, blocked if planned during tomorrow's match |

Drone `DR-SAB-03` has a weak battery, `DR-NAS-04` is overdue for inspection, `DR-KHA-06` is in maintenance and operator 8 has an expired license.
