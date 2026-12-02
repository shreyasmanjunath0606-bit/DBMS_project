"""Login, registration, referral-link tracking and access decorators."""
import re
from functools import wraps

import pymysql
from flask import Blueprint, flash, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

from .db import call_proc, db_error_message, execute, query

bp = Blueprint("auth", __name__)


def login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if not session.get("user_id"):
            flash("Please log in first.", "warning")
            return redirect(url_for("auth.login", next=request.path))
        return view(*args, **kwargs)
    return wrapped


def admin_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if not session.get("admin_id"):
            flash("Admin login required.", "warning")
            return redirect(url_for("auth.admin_login"))
        return view(*args, **kwargs)
    return wrapped


@bp.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        email = request.form.get("email", "").strip().lower()
        password = request.form.get("password", "")
        user = query("SELECT user_id, full_name, referral_code, password_hash, status "
                     "FROM users WHERE email = %s", (email,), one=True)
        if not user or not check_password_hash(user["password_hash"], password):
            flash("Invalid email or password.", "danger")
        elif user["status"] == "BLOCKED":
            flash("Your account is blocked. Contact the administrator.", "danger")
        else:
            session.clear()
            session.update(user_id=user["user_id"], name=user["full_name"],
                           code=user["referral_code"])
            nxt = request.args.get("next")
            return redirect(nxt if nxt and nxt.startswith("/") else url_for("member.dashboard"))
    return render_template("auth/login.html", mode="member")


@bp.route("/admin/login", methods=["GET", "POST"])
def admin_login():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        admin = query("SELECT * FROM admins WHERE username = %s", (username,), one=True)
        if not admin or not check_password_hash(admin["password_hash"], password):
            flash("Invalid admin credentials.", "danger")
        else:
            session.clear()
            session.update(admin_id=admin["admin_id"], name=admin["full_name"])
            return redirect(url_for("admin.dashboard"))
    return render_template("auth/login.html", mode="admin")


@bp.route("/logout")
def logout():
    session.clear()
    flash("You have been logged out.", "info")
    return redirect(url_for("auth.login"))


@bp.route("/r/<code>")
def referral(code):
    """Public referral link: record the click, then open the sign-up form."""
    sponsor = query("SELECT user_id FROM users WHERE referral_code = %s", (code,), one=True)
    if sponsor:
        execute("INSERT INTO referral_clicks (referrer_id, ip_address, user_agent) VALUES (%s, %s, %s)",
                (sponsor["user_id"], request.remote_addr, (request.user_agent.string or "")[:255]))
    return redirect(url_for("auth.register", ref=code))


@bp.route("/register", methods=["GET", "POST"])
def register():
    form = {"ref": request.args.get("ref", "")}
    if request.method == "POST":
        form = {k: request.form.get(k, "").strip() for k in
                ("full_name", "email", "phone", "ref")}
        password = request.form.get("password", "")
        errors = []
        if len(form["full_name"]) < 3:
            errors.append("Name must be at least 3 characters.")
        if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", form["email"]):
            errors.append("Enter a valid email address.")
        if not re.fullmatch(r"\d{10,15}", form["phone"]):
            errors.append("Phone must be 10-15 digits.")
        if len(password) < 6:
            errors.append("Password must be at least 6 characters.")
        if password != request.form.get("confirm", ""):
            errors.append("Passwords do not match.")
        if not form["ref"]:
            errors.append("A sponsor referral code is required to join.")

        if not errors:
            try:
                (user_id,) = call_proc("sp_register_user", (
                    form["full_name"], form["email"].lower(), form["phone"],
                    generate_password_hash(password), form["ref"].upper()), n_out=1)
                user = query("SELECT referral_code FROM users WHERE user_id = %s", (user_id,), one=True)
                session.clear()
                session.update(user_id=user_id, name=form["full_name"], code=user["referral_code"])
                flash(f"Welcome to ReferNet! Your referral code is {user['referral_code']}.", "success")
                return redirect(url_for("member.dashboard"))
            except pymysql.MySQLError as exc:
                msg = db_error_message(exc)
                if "Duplicate" in str(exc) or "already exists" in msg:
                    msg = "An account with this email already exists."
                errors.append(msg)
        for e in errors:
            flash(e, "danger")

    sponsor = None
    if form.get("ref"):
        sponsor = query("SELECT full_name, referral_code FROM users WHERE referral_code = %s AND status='ACTIVE'",
                        (form["ref"].upper(),), one=True)
    return render_template("auth/register.html", form=form, sponsor=sponsor)
