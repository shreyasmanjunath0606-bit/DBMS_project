"""Application settings. Override any value with an environment variable."""
import os

DB_HOST = os.environ.get("DB_HOST", "localhost")
DB_PORT = int(os.environ.get("DB_PORT", "3306"))
DB_USER = os.environ.get("DB_USER", "root")
DB_PASSWORD = os.environ.get("DB_PASSWORD", "")
DB_NAME = os.environ.get("DB_NAME", "refernet_db")

SECRET_KEY = os.environ.get("SECRET_KEY", "refernet-dev-secret-change-me")

# How many levels of the genealogy tree are drawn at once
TREE_DEPTH = 3
