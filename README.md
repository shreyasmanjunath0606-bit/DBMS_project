# ReferNet: MLM / Referral Commission System (DBMS Project)

A multi-level marketing / referral commission system built on **MySQL 8**, with a **Flask** web interface.
Most of the business logic lives **inside the database**: stored procedures distribute commissions up the
referral tree, triggers keep wallets and the ledger consistent, recursive CTEs walk the tree, and views feed the dashboards.

> Full design (ER diagram, schema, normalization, triggers and procedures): [docs/DATABASE_DESIGN.md](docs/DATABASE_DESIGN.md)

## Features

**Member:** register with a sponsor's referral link · dashboard (wallet, income, team, income chart, referral link with click tracking)
· My Team by level · visual **genealogy tree** · income history · wallet ledger · withdrawal requests · buy packages · profile

**Admin:** company dashboard with charts · members (search, block or activate) · member detail with upline chain
· tree for any member · approve or reject commissions (single or bulk) · approve or reject withdrawals
· edit the **level commission plan** and packages · live **SQL reports** page · trigger-written **audit log**

## Project structure

```
dbms_pro/
├── sql/
│   ├── 01_schema.sql                 11 tables, keys, CHECK constraints, indexes
│   ├── 02_functions_procedures.sql   3 functions, 8 stored procedures
│   ├── 03_triggers.sql               11 triggers
│   ├── 04_views.sql                  6 views
│   ├── 05_seed_data.sql              31 members in a 6-level tree, 38 orders, commissions, withdrawals, clicks
│   └── 06_sample_queries.sql         15 demo queries + constraint-violation demos for the viva
├── app/                              Flask application (raw SQL via PyMySQL, no ORM)
│   ├── auth.py  member.py  admin.py  tree.py  db.py
│   └── templates/                    Bootstrap 5 pages
├── public/static/css/style.css       styles (in public/ so Vercel's CDN serves them)
├── docs/
│   ├── ReferNet_Project_Report.docx  30-page project report (fill in names on the cover page)
│   ├── DATABASE_DESIGN.md            design notes with Mermaid ER diagram
│   └── er_diagram.png                ER diagram image
├── config.py                         DB connection settings
├── init_db.py                        builds the database from sql/
├── run.py                            starts the web server locally
├── main.py                           entry point used by Vercel
└── requirements.txt
```

## Setup

1. Install **MySQL Server 8.0+** and **Python 3.10+**.
2. Install the Python packages:
   ```powershell
   pip install -r requirements.txt
   ```
3. Tell the app your MySQL password (defaults: user `root`, host `localhost`, port `3306`):
   ```powershell
   $env:DB_PASSWORD = "your_mysql_root_password"
   ```
4. Create the database with sample data:
   ```powershell
   python init_db.py
   ```
   *(Alternatively, run `sql/01` … `sql/05` in order in MySQL Workbench. The files use `DELIMITER`, so they work there unchanged.)*
5. Start the app and open http://127.0.0.1:5000
   ```powershell
   python run.py
   ```

### On this machine

MySQL 8.4 was installed with winget, but not as a Windows service. Its data folder is
`%LOCALAPPDATA%\MySQL84\data`, and `root` has **no password** (fine for local development; this matches
`config.py`'s default). After a reboot, start the server in its own terminal before running the app:
```powershell
& "C:\Program Files\MySQL\MySQL Server 8.4\bin\mysqld.exe" --defaults-file="$env:LOCALAPPDATA\MySQL84\my.ini" --console
```
`python init_db.py` can be re-run at any time to reset the demo data.

## Deploying online (Vercel + hosted MySQL)

Vercel's Flask preset runs the app from [main.py](main.py) and serves `public/` from its CDN. The database must be a
**real MySQL 8** server, because the project needs stored procedures and triggers. **Aiven for MySQL**
(free plan) works. TiDB Serverless and PlanetScale do **not** support triggers or stored procedures.

1. **Create the database.** On [aiven.io](https://aiven.io) create a free *MySQL* service. From its
   overview page, note the host, port, user (`avnadmin`) and password, and download the **CA certificate**.
   In *Advanced configuration*, turn on `mysql.log_bin_trust_function_creators`. Without it, creating
   triggers and functions fails.
2. **Load the schema and data from your PC** (keep `DB_NAME` as `refernet_db`):
   ```powershell
   $env:DB_HOST = "<aiven-host>"; $env:DB_PORT = "<aiven-port>"; $env:DB_USER = "avnadmin"
   $env:DB_PASSWORD = "<aiven-password>"; $env:DB_SSL_CA = "C:\path\to\ca.pem"
   $env:ADMIN_PASSWORD = "<choose-a-strong-admin-password>"
   $env:MEMBER_PASSWORD = "<new-password-for-all-demo-members>"
   python init_db.py
   ```
   The demo passwords below are public, so replace them on any online copy. To change passwords later
   **without** resetting data, set `ADMIN_PASSWORD` and/or `MEMBER_PASSWORD` and run `python init_db.py --set-passwords`.
3. **Deploy on Vercel.** Go to *Add New → Project* and import this GitHub repo. Vercel detects Flask automatically.
   Under *Environment Variables* add:

   | Name | Value |
   |---|---|
   | `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD` | from Aiven |
   | `DB_SSL_CA` | the full text of `ca.pem` (starts with `-----BEGIN CERTIFICATE-----`) |
   | `SECRET_KEY` | a long random string |
   | `SHOW_DEMO_LOGINS` | `false` (hides the demo passwords on the login page) |

   Click **Deploy**. Every push to `main` redeploys automatically.

## Demo logins

For a local copy built with `python init_db.py`. Online copies should use their own passwords (see above).

| Role | Login | Password |
|---|---|---|
| Admin | `admin` | `admin123` |
| Member (root of tree) | `arjun@refernet.test` | `password123` |
| Member (mid-tree) | `karan@refernet.test` | `password123` |
| Any other member | `<firstname>@refernet.test` | `password123` |

## Things to try in a demo

1. Log in as **Omkar** (`omkar@refernet.test`) → *Packages* → buy Platinum. The upline table shows exactly who earns what.
2. Log in as **admin** → *Commissions* → the 5 new PENDING rows → approve them → *Audit Log* shows the trigger entries.
3. Log in as **Lakshmi** → wallet balance went up by ₹1,000 and a CREDIT ledger row appeared.
4. Copy a referral link from a member dashboard, open it in a private window → click counted → register a new member.
5. Try to withdraw more than the available balance → the **trigger** rejects it with a database error.
6. Admin → *Plan & Packages* → change Level 1 to 12% → new orders use 12%, old commissions keep 10%.
7. Admin → *SQL Reports* shows recursive CTEs, window functions, self-joins and a ledger integrity check.

## DBMS concepts covered

DDL · DML · PK / FK / UNIQUE / CHECK / DEFAULT / ENUM · **self-referencing FK** · indexes · INNER / LEFT / self joins
· GROUP BY / HAVING · subqueries (correlated and `NOT IN`) · **recursive CTEs** · **window functions** (`RANK`, running `SUM`)
· **views** · **stored functions** · **stored procedures** with IN/OUT params, a WHILE-loop tree walk
· **triggers** (BEFORE/AFTER, INSERT/UPDATE, `SIGNAL`) · **transactions** with `ROLLBACK` handlers · normalization to 3NF/BCNF.
