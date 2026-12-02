import os
from datetime import datetime
from decimal import Decimal

from flask import Flask, redirect, session, url_for

import config
from .db import close_db


def inr(value, decimals=2):
    """Format a number as Indian Rupees with lakh/crore grouping: 12,34,567.89"""
    if value is None:
        value = 0
    value = Decimal(value)
    sign = "-" if value < 0 else ""
    whole, _, frac = f"{abs(value):.{decimals}f}".partition(".")
    if len(whole) > 3:
        head, tail = whole[:-3], whole[-3:]
        groups = []
        while len(head) > 2:
            groups.insert(0, head[-2:])
            head = head[:-2]
        if head:
            groups.insert(0, head)
        whole = ",".join(groups) + "," + tail
    return f"{sign}₹{whole}" + (f".{frac}" if decimals else "")


def fmt_date(value, pattern="%d %b %Y"):
    if not value:
        return "-"
    if isinstance(value, str):
        return value
    return value.strftime(pattern)


def initials(name):
    parts = (name or "?").split()
    return (parts[0][0] + (parts[-1][0] if len(parts) > 1 else "")).upper()


def create_app():
    # Static files live in /public so Vercel's CDN can serve them; Flask serves the same folder locally.
    app = Flask(__name__, static_folder=os.path.join(os.path.dirname(os.path.dirname(__file__)), "public", "static"),
                static_url_path="/static")
    app.config["SECRET_KEY"] = config.SECRET_KEY

    app.teardown_appcontext(close_db)
    app.jinja_env.filters["inr"] = inr
    app.jinja_env.filters["date"] = fmt_date
    app.jinja_env.filters["initials"] = initials

    @app.context_processor
    def inject_globals():
        return {"now": datetime.now(), "session": session, "show_demo": config.SHOW_DEMO_LOGINS}

    from .auth import bp as auth_bp
    from .member import bp as member_bp
    from .admin import bp as admin_bp

    app.register_blueprint(auth_bp)
    app.register_blueprint(member_bp)
    app.register_blueprint(admin_bp)

    @app.route("/")
    def index():
        if session.get("admin_id"):
            return redirect(url_for("admin.dashboard"))
        if session.get("user_id"):
            return redirect(url_for("member.dashboard"))
        return redirect(url_for("auth.login"))

    return app
