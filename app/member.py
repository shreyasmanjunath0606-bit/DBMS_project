"""Member-facing pages: dashboard, team, tree, income, wallet, withdraw, packages, profile."""
import pymysql
from flask import Blueprint, abort, flash, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

import config
from .auth import login_required
from .db import call_proc, db_error_message, execute, query
from .tree import build_tree, in_downline, last_n_months, month_label

bp = Blueprint("member", __name__)


def me():
    return session["user_id"]


@bp.route("/dashboard")
@login_required
def dashboard():
    stats = query("SELECT * FROM v_user_dashboard WHERE user_id = %s", (me(),), one=True)
    if stats is None:
        session.clear()
        return redirect(url_for("auth.login"))

    months = last_n_months(6)
    income = {r["month"]: float(r["income"]) for r in query(
        "SELECT month, income FROM v_monthly_income WHERE user_id = %s", (me(),))}
    chart = {"labels": [month_label(m) for m in months],
             "data": [income.get(m, 0) for m in months]}

    recent = query("""SELECT level_no, from_name, from_code, amount, status, created_at
                      FROM v_commission_details WHERE earner_id = %s
                      ORDER BY created_at DESC LIMIT 6""", (me(),))
    level_split = query("""SELECT level_no, SUM(amount) AS total FROM commissions
                           WHERE earner_id = %s AND status = 'APPROVED'
                           GROUP BY level_no ORDER BY level_no""", (me(),))
    sponsor = query("""SELECT s.full_name, s.referral_code FROM users u
                       JOIN users s ON s.user_id = u.sponsor_id WHERE u.user_id = %s""", (me(),), one=True)
    ref_link = url_for("auth.referral", code=stats["referral_code"], _external=True)
    return render_template("member/dashboard.html", s=stats, chart=chart, recent=recent,
                           level_split=level_split, sponsor=sponsor, ref_link=ref_link)


@bp.route("/team")
@login_required
def team():
    level = request.args.get("level", type=int)
    rows = query("""
        WITH RECURSIVE downline AS (
            SELECT user_id, sponsor_id, 0 AS lvl FROM users WHERE user_id = %s
            UNION ALL
            SELECT u.user_id, u.sponsor_id, d.lvl + 1
              FROM users u JOIN downline d ON u.sponsor_id = d.user_id
        )
        SELECT d.lvl, u.user_id, u.full_name, u.email, u.phone, u.referral_code, u.status, u.join_date,
               s.full_name AS sponsor_name,
               fn_direct_count(u.user_id) AS direct_team,
               IFNULL((SELECT SUM(o.amount) FROM orders o WHERE o.user_id = u.user_id), 0) AS purchases
          FROM downline d
          JOIN users u ON u.user_id = d.user_id
          LEFT JOIN users s ON s.user_id = u.sponsor_id
         WHERE d.lvl > 0
         ORDER BY d.lvl, u.join_date""", (me(),))
    level_counts = {}
    for r in rows:
        level_counts[r["lvl"]] = level_counts.get(r["lvl"], 0) + 1
    if level:
        rows = [r for r in rows if r["lvl"] == level]
    return render_template("member/team.html", rows=rows, level=level, level_counts=level_counts)


@bp.route("/tree")
@bp.route("/tree/<int:root_id>")
@login_required
def tree(root_id=None):
    root_id = root_id or me()
    if root_id != me() and not in_downline(me(), root_id):
        abort(403)
    root = build_tree(root_id, config.TREE_DEPTH)
    parent_id = root["sponsor_id"] if root_id != me() else None
    return render_template("member/tree.html", root=root, parent_id=parent_id,
                           tree_endpoint="member.tree", is_admin=False)


@bp.route("/income")
@login_required
def income():
    status = request.args.get("status", "")
    sql = "SELECT * FROM v_commission_details WHERE earner_id = %s"
    args = [me()]
    if status in ("PENDING", "APPROVED", "REJECTED"):
        sql += " AND status = %s"
        args.append(status)
    rows = query(sql + " ORDER BY created_at DESC", args)
    summary = query("""SELECT status, COUNT(*) AS n, SUM(amount) AS total
                       FROM commissions WHERE earner_id = %s GROUP BY status""", (me(),))
    by_level = query("""SELECT level_no, COUNT(*) AS n, SUM(amount) AS total
                        FROM commissions WHERE earner_id = %s AND status = 'APPROVED'
                        GROUP BY level_no ORDER BY level_no""", (me(),))
    return render_template("member/income.html", rows=rows, status=status,
                           summary={r["status"]: r for r in summary}, by_level=by_level)


@bp.route("/wallet")
@login_required
def wallet():
    w = query("SELECT *, fn_available_balance(user_id) AS available FROM wallets WHERE user_id = %s",
              (me(),), one=True)
    txns = query("SELECT * FROM transactions WHERE user_id = %s ORDER BY created_at DESC, txn_id DESC",
                 (me(),))
    return render_template("member/wallet.html", w=w, txns=txns)


@bp.route("/withdraw", methods=["GET", "POST"])
@login_required
def withdraw():
    if request.method == "POST":
        amount = request.form.get("amount", type=float)
        method = request.form.get("method")
        account = request.form.get("account_details", "").strip()
        if not amount or amount < 100:
            flash("Minimum withdrawal is ₹100.", "danger")
        elif method not in ("BANK", "UPI") or len(account) < 4:
            flash("Choose a method and enter valid account details.", "danger")
        else:
            try:
                execute("""INSERT INTO withdrawals (user_id, amount, method, account_details)
                           VALUES (%s, %s, %s, %s)""", (me(), amount, method, account))
                flash("Withdrawal request submitted. It will be processed after admin approval.", "success")
                return redirect(url_for("member.withdraw"))
            except pymysql.MySQLError as exc:
                flash(db_error_message(exc), "danger")

    available = query("SELECT fn_available_balance(%s) AS a", (me(),), one=True)["a"]
    history = query("SELECT * FROM withdrawals WHERE user_id = %s ORDER BY requested_at DESC", (me(),))
    return render_template("member/withdraw.html", available=available, history=history)


@bp.route("/packages")
@login_required
def packages():
    pkgs = query("SELECT * FROM packages WHERE is_active = TRUE ORDER BY price")
    levels = query("SELECT * FROM commission_levels WHERE is_active = TRUE ORDER BY level_no")
    orders = query("""SELECT o.*, p.name AS package_name,
                             (SELECT COUNT(*) FROM commissions c WHERE c.order_id = o.order_id) AS payouts
                      FROM orders o JOIN packages p ON p.package_id = o.package_id
                      WHERE o.user_id = %s ORDER BY o.order_date DESC""", (me(),))
    upline = query("CALL sp_get_upline(%s)", (me(),))
    return render_template("member/packages.html", pkgs=pkgs, levels=levels, orders=orders, upline=upline)


@bp.route("/packages/buy/<int:package_id>", methods=["POST"])
@login_required
def buy(package_id):
    try:
        (order_id,) = call_proc("sp_place_order", (me(), package_id, None), n_out=1)
        n = query("SELECT COUNT(*) AS n FROM commissions WHERE order_id = %s", (order_id,), one=True)["n"]
        flash(f"Order #{order_id} placed. {n} upline commission(s) generated and awaiting approval.", "success")
    except pymysql.MySQLError as exc:
        flash(db_error_message(exc), "danger")
    return redirect(url_for("member.packages"))


@bp.route("/profile", methods=["GET", "POST"])
@login_required
def profile():
    if request.method == "POST":
        action = request.form.get("action")
        if action == "details":
            name = request.form.get("full_name", "").strip()
            phone = request.form.get("phone", "").strip()
            if len(name) < 3 or not phone.isdigit() or not 10 <= len(phone) <= 15:
                flash("Enter a valid name and a 10-15 digit phone number.", "danger")
            else:
                execute("UPDATE users SET full_name = %s, phone = %s WHERE user_id = %s", (name, phone, me()))
                session["name"] = name
                flash("Profile updated.", "success")
        elif action == "password":
            row = query("SELECT password_hash FROM users WHERE user_id = %s", (me(),), one=True)
            new = request.form.get("new_password", "")
            if not check_password_hash(row["password_hash"], request.form.get("current_password", "")):
                flash("Current password is incorrect.", "danger")
            elif len(new) < 6 or new != request.form.get("confirm", ""):
                flash("New passwords must match and be at least 6 characters.", "danger")
            else:
                execute("UPDATE users SET password_hash = %s WHERE user_id = %s",
                        (generate_password_hash(new), me()))
                flash("Password changed.", "success")
        return redirect(url_for("member.profile"))

    user = query("""SELECT u.*, s.full_name AS sponsor_name, s.referral_code AS sponsor_code
                    FROM users u LEFT JOIN users s ON s.user_id = u.sponsor_id
                    WHERE u.user_id = %s""", (me(),), one=True)
    return render_template("member/profile.html", u=user)
