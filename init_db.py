"""
Create the ReferNet database from the SQL files in ./sql

    python init_db.py              -> runs 01..05 (schema, functions/procedures, triggers, views, seed)
    python init_db.py --no-seed    -> runs 01..04 only (empty database)
    python init_db.py --queries    -> also runs 06_sample_queries.sql and prints a summary

    python init_db.py --set-passwords  -> only change passwords (from the env vars below), keep all data

Set ADMIN_PASSWORD to replace the demo admin password (admin123), and/or MEMBER_PASSWORD to
replace every member's demo password (password123).
Connection settings (DB_HOST, DB_SSL, ...) come from config.py / environment variables.

Understands the MySQL client's DELIMITER command, so the same .sql files also
run unchanged in MySQL Workbench or the mysql command-line client.
"""
import os
import sys
from pathlib import Path

import pymysql

import config

SQL_DIR = Path(__file__).parent / "sql"


def split_sql(text):
    """Split a SQL script into statements, honouring DELIMITER, quotes and comments."""
    statements, buf = [], []
    delimiter = ";"
    i, n = 0, len(text)
    in_quote = None
    at_line_start = True

    while i < n:
        ch = text[i]

        if in_quote:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(text[i + 1])
                i += 2
                continue
            if ch == in_quote:
                in_quote = None
            i += 1
            at_line_start = ch == "\n"
            continue

        # DELIMITER command (only at the start of a line, outside a statement)
        if at_line_start and text[i:i + 9].upper() == "DELIMITER" and not "".join(buf).strip():
            end = text.find("\n", i)
            end = n if end == -1 else end
            delimiter = text[i + 9:end].strip()
            buf = []
            i = end + 1
            at_line_start = True
            continue

        # -- line comment / # comment
        if text.startswith("--", i) and (i + 2 >= n or text[i + 2] in " \t\r\n"):
            end = text.find("\n", i)
            i = n if end == -1 else end
            continue
        # /* block comment */
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end == -1 else end + 2
            continue

        if ch in ("'", '"', "`"):
            in_quote = ch
            buf.append(ch)
            i += 1
            at_line_start = False
            continue

        if text.startswith(delimiter, i):
            stmt = "".join(buf).strip()
            if stmt:
                statements.append(stmt)
            buf = []
            i += len(delimiter)
            at_line_start = False
            continue

        buf.append(ch)
        at_line_start = ch == "\n" or (at_line_start and ch in " \t\r")
        i += 1

    tail = "".join(buf).strip()
    if tail:
        statements.append(tail)
    return statements


def run_file(conn, path, show_results=False):
    print(f"-> {path.name}")
    with conn.cursor() as cur:
        for stmt in split_sql(path.read_text(encoding="utf-8")):
            try:
                cur.execute(stmt)
                while True:          # drain every result set (CALL can return several)
                    rows = cur.fetchall()
                    if show_results and rows and cur.description:
                        first = " ".join(stmt.split())[:70]
                        print(f"   {len(rows):>3} row(s) : {first}...")
                    if not cur.nextset():
                        break
            except pymysql.MySQLError as exc:
                print(f"\nFAILED in {path.name}:\n{stmt[:400]}\n\n{exc}")
                if exc.args and exc.args[0] in (1419, 1227):
                    print("\nHint: this server has binary logging on. Enable the setting "
                          "'log_bin_trust_function_creators' in your MySQL provider's console, then re-run.")
                raise SystemExit(1)


def apply_passwords(conn):
    """Replace the public demo passwords using ADMIN_PASSWORD / MEMBER_PASSWORD (each optional).
    Every member gets their own salted hash of MEMBER_PASSWORD."""
    from werkzeug.security import generate_password_hash
    db = config.DB_NAME
    with conn.cursor() as cur:
        admin_pw = os.environ.get("ADMIN_PASSWORD")
        if admin_pw:
            cur.execute(f"UPDATE {db}.admins SET password_hash = %s WHERE username = 'admin'",
                        (generate_password_hash(admin_pw),))
            print("-> admin password replaced from ADMIN_PASSWORD")
        member_pw = os.environ.get("MEMBER_PASSWORD")
        if member_pw:
            cur.execute(f"SELECT user_id FROM {db}.users")
            ids = [r[0] for r in cur.fetchall()]
            for uid in ids:
                cur.execute(f"UPDATE {db}.users SET password_hash = %s WHERE user_id = %s",
                            (generate_password_hash(member_pw), uid))
            print(f"-> password replaced for {len(ids)} member(s) from MEMBER_PASSWORD")


def main():
    args = set(sys.argv[1:])
    conn = pymysql.connect(**config.connect_kwargs(with_database=False))

    if "--set-passwords" in args:           # change passwords only, keep all data
        if not (os.environ.get("ADMIN_PASSWORD") or os.environ.get("MEMBER_PASSWORD")):
            print("Set ADMIN_PASSWORD and/or MEMBER_PASSWORD first.")
            raise SystemExit(1)
        try:
            apply_passwords(conn)
        finally:
            conn.close()
        print("\nPasswords updated. No other data was changed.")
        return

    files = ["01_schema.sql", "02_functions_procedures.sql", "03_triggers.sql", "04_views.sql"]
    if "--no-seed" not in args:
        files.append("05_seed_data.sql")
    try:
        for name in files:
            run_file(conn, SQL_DIR / name)
        if "--queries" in args:
            run_file(conn, SQL_DIR / "06_sample_queries.sql", show_results=True)
        apply_passwords(conn)
    finally:
        conn.close()
    print(f"\nDatabase '{config.DB_NAME}' is ready.")


if __name__ == "__main__":
    main()
