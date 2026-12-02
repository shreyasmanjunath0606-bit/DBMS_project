"""Builds the nested genealogy tree from the recursive-CTE stored procedure."""
from datetime import date

from .db import query


def build_tree(root_id, depth):
    """Return a nested dict {user..., children: [...], hidden: n} rooted at root_id.

    Fetches depth+1 levels with sp_get_downline so we can show how many members
    exist below the last drawn level ("+N more")."""
    rows = query("CALL sp_get_downline(%s, %s)", (root_id, depth + 1))
    if not rows:
        return None

    ids = [r["user_id"] for r in rows if r["rel_level"] <= depth]
    marks = ", ".join(["%s"] * len(ids))
    stats = {s["user_id"]: s for s in query(
        f"""SELECT u.user_id,
                   fn_direct_count(u.user_id) AS direct_team,
                   fn_team_size(u.user_id)    AS total_team,
                   IFNULL((SELECT SUM(o.amount) FROM orders o WHERE o.user_id = u.user_id), 0) AS purchases
            FROM users u WHERE u.user_id IN ({marks})""", ids)}

    nodes = {}
    for r in rows:
        if r["rel_level"] <= depth:
            node = dict(r, **stats.get(r["user_id"], {}), children=[], hidden=0)
            nodes[r["user_id"]] = node
            if r["rel_level"] > 0:
                nodes[r["sponsor_id"]]["children"].append(node)
        else:
            nodes[r["sponsor_id"]]["hidden"] += 1
    return nodes[root_id]


def in_downline(ancestor_id, user_id):
    """True if user_id is ancestor_id or anywhere below ancestor_id."""
    row = query("""
        WITH RECURSIVE up AS (
            SELECT user_id, sponsor_id FROM users WHERE user_id = %s
            UNION ALL
            SELECT u.user_id, u.sponsor_id FROM users u JOIN up ON u.user_id = up.sponsor_id
        )
        SELECT COUNT(*) AS n FROM up WHERE user_id = %s""", (user_id, ancestor_id), one=True)
    return bool(row and row["n"])


def last_n_months(n=6, today=None):
    """['2026-07', ..., '2026-12'] ending with the current month."""
    today = today or date.today()
    y, m = today.year, today.month
    out = []
    for _ in range(n):
        out.insert(0, f"{y:04d}-{m:02d}")
        m -= 1
        if m == 0:
            y, m = y - 1, 12
    return out


def month_label(ym):
    y, m = ym.split("-")
    return date(int(y), int(m), 1).strftime("%b %y")
