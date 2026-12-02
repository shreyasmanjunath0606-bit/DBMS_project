"""Application settings. Override any value with an environment variable."""
import os
import tempfile

DB_HOST = os.environ.get("DB_HOST", "localhost")
DB_PORT = int(os.environ.get("DB_PORT", "3306"))
DB_USER = os.environ.get("DB_USER", "root")
DB_PASSWORD = os.environ.get("DB_PASSWORD", "")
DB_NAME = os.environ.get("DB_NAME", "refernet_db")

# TLS for hosted MySQL (Aiven, RDS, ...):
#   DB_SSL=true                -> encrypted connection
#   DB_SSL_CA=<path or PEM>    -> also verify the server certificate (recommended)
DB_SSL = os.environ.get("DB_SSL", "false").lower() in ("1", "true", "yes")
DB_SSL_CA = os.environ.get("DB_SSL_CA", "").strip()

SECRET_KEY = os.environ.get("SECRET_KEY", "refernet-dev-secret-change-me")

# Show the "Demo: admin / admin123" hints on the login page (turn off in production)
SHOW_DEMO_LOGINS = os.environ.get("SHOW_DEMO_LOGINS", "true").lower() in ("1", "true", "yes")

# How many levels of the genealogy tree are drawn at once
TREE_DEPTH = 3

_ca_file = None


def ssl_options():
    """Return the `ssl` argument for pymysql.connect, or None for a plain connection."""
    global _ca_file
    if not DB_SSL and not DB_SSL_CA:
        return None
    if not DB_SSL_CA:
        return {"verify_mode": "none"}            # encrypted, certificate not verified
    if DB_SSL_CA.startswith("-----BEGIN"):        # PEM text pasted into an env var (e.g. on Vercel)
        if _ca_file is None:
            fd, _ca_file = tempfile.mkstemp(suffix=".pem")
            with os.fdopen(fd, "w") as fh:
                fh.write(DB_SSL_CA.replace("\\n", "\n"))
        return {"ca": _ca_file}
    return {"ca": DB_SSL_CA}                      # path to a CA file


def connect_kwargs(with_database=True):
    """Keyword arguments shared by every pymysql.connect call."""
    kwargs = dict(host=DB_HOST, port=DB_PORT, user=DB_USER, password=DB_PASSWORD,
                  charset="utf8mb4", autocommit=True, ssl=ssl_options())
    if with_database:
        kwargs["database"] = DB_NAME
    return kwargs
