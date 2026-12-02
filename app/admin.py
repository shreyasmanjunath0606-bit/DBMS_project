"""Admin pages: dashboard, members, tree, commissions, withdrawals, plan settings, reports."""
import pymysql
from flask import Blueprint, flash, redirect, render_template, request, url_for

import config
from .auth import admin_required
from .db import call_proc, db_error_message, execute, query
from .tree import build_tree, last_n_months, month_label

bp = Blueprint("admin", __name__, url_prefix="/admin")


@bp.route("/")
@admin_required
def dashboard():
    s = query("SELECT * FROM v_admin_summary", one=True)
    months = last_n_months(6)
    sales = {r["month"]: r for r in query("SELECT * FROM v_monthly_sales")}
    paid = {r["month"]: float(r["paid"]) for r in query(
        """SELECT DATE_FORMAT(created_at, '%Y-%m') AS month, SUM(amount) AS paid
           FROM commissions WHERE status = 'APPROVED' GROUP BY month""")}
    joins = {r["month"]: r["n"] for r in query(
        "SELECT DATE_FORMAT(join_date, '%Y-%m') AS month, COUNT(*) AS n FROM users GROUP BY month")}
    chart = {
        "labels": [month_label(m) for m in months],
        "sales": [float(sales[m]["sales"]) if m in sales else 0 for m in months],
        "paid": [paid.get(m, 0) for m in months],
        "joins": [joins.get(m, 0) for m in months],
    }
    level_paid = query("""SELECT level_no, SUM(amount) AS total FROM commissions
                          WHERE status = 'APPROVED' GROUP BY level_no ORDER BY level_no""")
    top = query("SELECT * FROM v_top_earners ORDER BY earner_rank LIMIT 5")
    latest = query("""SELECT u.user_id, u.full_name, u.referral_code, u.join_date, s.full_name AS sponsor
                      FROM users u LEFT JOIN users s ON s.user_id = u.sponsor_id
                      ORDER BY u.join_date DESC LIMIT 6""")
    return render_template("admin/dashboard.html", s=s, chart=chart, level_paid=level_paid,
                           top=top, latest=latest)


@bp.route("/members")
@admin_required
def members():
    q = request.args.get("q", "").strip()
    status = request.args.get("status", "")
    sql = """SELECT d.*, s.full_name AS sponsor_name, s.referral_code AS sponsor_code
             FROM v_user_dashboard d
             JOIN users u ON u.user_id = d.user_id
             LEFT JOIN users s ON s.user_id = u.sponsor_id WHERE 1 = 1"""
    args = []
    if q:
        sql += " AND (d.full_name LIKE %s OR d.email LIKE %s OR d.referral_code LIKE %s)"
        args += [f"%{q}%"] * 3
    if status in ("ACTIVE", "INACTIVE", "BLOCKED"):
        sql += " AND d.status = %s"
        args.append(status)
    rows = query(sql + " ORDER BY d.user_id", args)
    return render_template("admin/members.html", rows=rows, q=q, status=status)


@bp.route("/members/<int:user_id>")
@admin_required
def member_detail(user_id):
    d = query("""SELECT d.*, u.phone, s.full_name AS sponsor_name, s.referral_code AS sponsor_code
                 FROM v_user_dashboard d JOIN users u ON u.user_id = d.user_id
                 LEFT JOIN users s ON s.user_id = u.sponsor_id
                 WHERE d.user_id = %s""", (user_id,), one=True)
    if not d:
        flash("Member not found.", "warning")
        return redirect(url_for("admin.members"))
    upline = query("CALL sp_get_upline(%s)", (user_id,))
    orders = query("""SELECT o.*, p.name AS package_name FROM orders o
                      JOIN packages p ON p.package_id = o.package_id
                      WHERE o.user_id = %s ORDER BY o.order_date DESC""", (user_id,))
    comms = query("SELECT * FROM v_commission_details WHERE earner_id = %s ORDER BY created_at DESC LIMIT 15",
                  (user_id,))
    return render_template("admin/member_detail.html", d=d, upline=upline, orders=orders, comms=comms)


@bp.route("/members/<int:user_id>/status", methods=["POST"])
@admin_required
def member_status(user_id):
    status = request.form.get("status")
    if status in ("ACTIVE", "INACTIVE", "BLOCKED"):
        execute("UPDATE users SET status = %s WHERE user_id = %s", (status, user_id))
        flash(f"Member status changed to {status}.", "success")
    return redirect(request.referrer or url_for("admin.members"))


@bp.route("/tree")
@bp.route("/tree/<int:root_id>")
@admin_required
def tree(root_id=None):
    code = request.args.get("code", "").strip().upper()
    if code:
        row = query("SELECT user_id FROM users WHERE referral_code = %s", (code,), one=True)
        if row:
            return redirect(url_for("admin.tree", root_id=row["user_id"]))
        flash(f"No member with code {code}.", "warning")
    if root_id is None:
        root_id = query("SELECT MIN(user_id) AS r FROM users WHERE sponsor_id IS NULL", one=True)["r"]
    root = build_tree(root_id, config.TREE_DEPTH) if root_id else None
    if not root:
        flash("Member not found.", "warning")
        return redirect(url_for("admin.tree"))
    return render_template("member/tree.html", root=root, parent_id=root["sponsor_id"],
                           tree_endpoint="admin.tree", is_admin=True)


@bp.route("/commissions")
@admin_required
def commissions():
    status = request.args.get("status", "PENDING")
    sql = "SELECT * FROM v_commission_details"
    args = []
    if status in ("PENDING", "APPROVED", "REJECTED"):
        sql += " WHERE status = %s"
        args.append(status)
    rows = query(sql + " ORDER BY created_at DESC, commission_id DESC LIMIT 300", args)
    counts = {r["status"]: r for r in query(
        "SELECT status, COUNT(*) AS n, SUM(amount) AS total FROM commissions GROUP BY status")}
    return render_template("admin/commissions.html", rows=rows, status=status, counts=counts)


@bp.route("/commissions/<int:cid>/<action>", methods=["POST"])
@admin_required
def process_commission(cid, action):
    try:
        call_proc("sp_process_commission", (cid, action.upper()))
        flash(f"Commission #{cid} {action.lower()}.", "success")
    except pymysql.MySQLError as exc:
        flash(db_error_message(exc), "danger")
    return redirect(request.referrer or url_for("admin.commissions"))


@bp.route("/commissions/approve-all", methods=["POST"])
@admin_required
def approve_all():
    try:
        (n,) = call_proc("sp_approve_all_pending", (), n_out=1)
        flash(f"{n} pending commission(s) approved and credited to wallets.", "success")
    except pymysql.MySQLError as exc:
        flash(db_error_message(exc), "danger")
    return redirect(url_for("admin.commissions"))


@bp.route("/withdrawals")
@admin_required
def withdrawals():
    status = request.args.get("status", "REQUESTED")
    sql = """SELECT w.*, u.full_name, u.referral_code, wl.balance
             FROM withdrawals w JOIN users u ON u.user_id = w.user_id
             JOIN wallets wl ON wl.user_id = w.user_id"""
    args = []
    if status in ("REQUESTED", "APPROVED", "REJECTED"):
        sql += " WHERE w.status = %s"
        args.append(status)
    rows = query(sql + " ORDER BY w.requested_at DESC", args)
    return render_template("admin/withdrawals.html", rows=rows, status=status)


@bp.route("/withdrawals/<int:wid>", methods=["POST"])
@admin_required
def process_withdrawal(wid):
    action = request.form.get("action", "").upper()
    remark = request.form.get("remark", "").strip() or None
    try:
        call_proc("sp_process_withdrawal", (wid, action, remark))
        flash(f"Withdrawal #{wid} {action.lower()}.", "success")
    except pymysql.MySQLError as exc:
        flash(db_error_message(exc), "danger")
    return redirect(url_for("admin.withdrawals"))


@bp.route("/settings", methods=["GET", "POST"])
@admin_required
def settings():
    if request.method == "POST":
        form = request.form.get("form")
        try:
            if form == "levels":
                for lvl in query("SELECT level_no FROM commission_levels"):
                    n = lvl["level_no"]
                    pct = request.form.get(f"pct_{n}", type=float)
                    active = bool(request.form.get(f"active_{n}"))
                    if pct is not None:
                        execute("UPDATE commission_levels SET percentage = %s, is_active = %s WHERE level_no = %s",
                                (pct, active, n))
                flash("Commission plan saved.", "success")
            elif form == "add_level":
                nxt = query("SELECT IFNULL(MAX(level_no), 0) + 1 AS n FROM commission_levels", one=True)["n"]
                execute("INSERT INTO commission_levels (level_no, percentage) VALUES (%s, %s)",
                        (nxt, request.form.get("percentage", type=float) or 0.5))
                flash(f"Level {nxt} added.", "success")
            elif form == "remove_level":
                execute("DELETE FROM commission_levels WHERE level_no = "
                        "(SELECT m FROM (SELECT MAX(level_no) AS m FROM commission_levels) t)")
                flash("Deepest level removed.", "success")
            elif form == "package":
                pid = request.form.get("package_id", type=int)
                vals = (request.form.get("name", "").strip(), request.form.get("price", type=float),
                        request.form.get("bv", type=int) or 0, request.form.get("description", "").strip(),
                        bool(request.form.get("is_active")))
                if pid:
                    execute("""UPDATE packages SET name=%s, price=%s, bv=%s, description=%s, is_active=%s
                               WHERE package_id=%s""", vals + (pid,))
                else:
                    execute("""INSERT INTO packages (name, price, bv, description, is_active)
                               VALUES (%s, %s, %s, %s, %s)""", vals)
                flash("Package saved.", "success")
        except pymysql.MySQLError as exc:
            flash(db_error_message(exc), "danger")
        return redirect(url_for("admin.settings"))

    levels = query("SELECT * FROM commission_levels ORDER BY level_no")
    pkgs = query("SELECT * FROM packages ORDER BY price")
    total_pct = sum(float(l["percentage"]) for l in levels if l["is_active"])
    return render_template("admin/settings.html", levels=levels, pkgs=pkgs, total_pct=total_pct)


@bp.route("/reports")
@admin_required
def reports():
    reports_ = [
        ("Commission paid per level", "GROUP BY + aggregates",
         """SELECT level_no AS `Level`, COUNT(*) AS `Payouts`, SUM(amount) AS `Total Paid`,
                   ROUND(AVG(amount), 2) AS `Average`
            FROM commissions WHERE status = 'APPROVED' GROUP BY level_no ORDER BY level_no"""),
        ("Team size at each depth (from root)", "Recursive CTE",
         """WITH RECURSIVE d AS (
                SELECT user_id, 0 AS lvl FROM users WHERE sponsor_id IS NULL
                UNION ALL SELECT u.user_id, d.lvl + 1 FROM users u JOIN d ON u.sponsor_id = d.user_id)
            SELECT lvl AS `Depth`, COUNT(*) AS `Members` FROM d GROUP BY lvl ORDER BY lvl"""),
        ("Top 10 earners", "View + RANK() window function",
         """SELECT earner_rank AS `Rank`, full_name AS `Member`, referral_code AS `Code`,
                   total_earned AS `Earned`, direct_team AS `Direct Team`
            FROM v_top_earners WHERE earner_rank <= 10"""),
        ("Package popularity", "JOIN + GROUP BY",
         """SELECT p.name AS `Package`, COUNT(o.order_id) AS `Orders`, IFNULL(SUM(o.amount), 0) AS `Revenue`
            FROM packages p LEFT JOIN orders o ON o.package_id = p.package_id
            GROUP BY p.package_id, p.name ORDER BY `Revenue` DESC"""),
        ("Referral link conversion", "LEFT JOIN + CASE",
         """SELECT u.full_name AS `Member`, COUNT(rc.click_id) AS `Clicks`,
                   fn_direct_count(u.user_id) AS `Sign-ups`,
                   CASE WHEN COUNT(rc.click_id) = 0 THEN 0
                        ELSE ROUND(fn_direct_count(u.user_id) * 100 / COUNT(rc.click_id), 1) END AS `Conversion %`
            FROM users u LEFT JOIN referral_clicks rc ON rc.referrer_id = u.user_id
            GROUP BY u.user_id, u.full_name HAVING `Clicks` > 0 ORDER BY `Clicks` DESC LIMIT 10"""),
        ("Members who earned more than their sponsor", "Self-join",
         """SELECT m.full_name AS `Member`, wm.total_earned AS `Earned`,
                   s.full_name AS `Sponsor`, ws.total_earned AS `Sponsor Earned`
            FROM users m JOIN wallets wm ON wm.user_id = m.user_id
            JOIN users s ON s.user_id = m.sponsor_id JOIN wallets ws ON ws.user_id = s.user_id
            WHERE wm.total_earned > ws.total_earned"""),
        ("Members with no purchase", "NOT IN subquery",
         """SELECT referral_code AS `Code`, full_name AS `Member`, join_date AS `Joined`
            FROM users WHERE user_id NOT IN (SELECT DISTINCT user_id FROM orders)"""),
        ("Wallet vs ledger integrity check", "Should be empty",
         """SELECT w.user_id AS `User`, w.balance AS `Wallet`,
                   IFNULL(SUM(CASE WHEN t.txn_type='CREDIT' THEN t.amount ELSE -t.amount END), 0) AS `Ledger`
            FROM wallets w LEFT JOIN transactions t ON t.user_id = w.user_id
            GROUP BY w.user_id, w.balance HAVING `Wallet` <> `Ledger`"""),
    ]
    results = []
    for title, concept, sql in reports_:
        rows = query(sql)
        cols = list(rows[0].keys()) if rows else []
        results.append({"title": title, "concept": concept, "sql": " ".join(sql.split()),
                        "cols": cols, "rows": rows})
    return render_template("admin/reports.html", results=results)


@bp.route("/audit")
@admin_required
def audit():
    table = request.args.get("table", "")
    sql, args = "SELECT * FROM audit_log", []
    if table:
        sql += " WHERE table_name = %s"
        args.append(table)
    rows = query(sql + " ORDER BY log_id DESC LIMIT 300", args)
    tables = [r["table_name"] for r in query("SELECT DISTINCT table_name FROM audit_log ORDER BY table_name")]
    return render_template("admin/audit.html", rows=rows, table=table, tables=tables)
