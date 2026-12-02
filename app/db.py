"""Thin database layer: raw SQL through PyMySQL, one connection per request."""
import pymysql
from flask import g

import config


def get_db():
    if "db" not in g:
        g.db = pymysql.connect(
            host=config.DB_HOST, port=config.DB_PORT, user=config.DB_USER,
            password=config.DB_PASSWORD, database=config.DB_NAME,
            cursorclass=pymysql.cursors.DictCursor, autocommit=True, charset="utf8mb4",
        )
    return g.db


def close_db(_exc=None):
    db = g.pop("db", None)
    if db is not None:
        db.close()


def query(sql, args=None, one=False):
    """Run a SELECT (or CALL that returns rows) and return list of dicts / one dict."""
    with get_db().cursor() as cur:
        cur.execute(sql, args)
        rows = cur.fetchall()
        while cur.nextset():          # CALL statements return an extra status result
            pass
    if one:
        return rows[0] if rows else None
    return list(rows)


def execute(sql, args=None):
    """Run INSERT / UPDATE / DELETE. Returns (rowcount, lastrowid)."""
    with get_db().cursor() as cur:
        cur.execute(sql, args)
        return cur.rowcount, cur.lastrowid


def call_proc(name, in_args, n_out=0):
    """CALL a stored procedure with IN params followed by n_out OUT params.
    Returns the OUT values as a list."""
    placeholders = ", ".join(["%s"] * len(in_args) + [f"@_out{i}" for i in range(n_out)])
    with get_db().cursor() as cur:
        cur.execute(f"CALL {name}({placeholders})", in_args)
        while cur.nextset():
            pass
        if not n_out:
            return []
        cur.execute("SELECT " + ", ".join(f"@_out{i} AS o{i}" for i in range(n_out)))
        row = cur.fetchone()
        return [row[f"o{i}"] for i in range(n_out)]


def db_error_message(exc):
    """Turn a MySQL error (e.g. a SIGNAL raised by a trigger) into a readable message."""
    if isinstance(exc, pymysql.MySQLError) and len(exc.args) >= 2:
        code, msg = exc.args[0], exc.args[1]
        if code == 1062:
            return "That value already exists (duplicate entry)."
        if code == 3819:
            return "Value violates a database CHECK constraint."
        return msg
    return str(exc)
