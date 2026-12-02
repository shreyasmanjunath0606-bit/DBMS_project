-- =====================================================================
--  ReferNet : File 04 : VIEWS
--  Pre-built "virtual tables" the application reads for dashboards.
-- =====================================================================
USE refernet_db;

-- V1. Everything the member dashboard needs, one row per member
CREATE OR REPLACE VIEW v_user_dashboard AS
SELECT  u.user_id,
        u.full_name,
        u.email,
        u.referral_code,
        u.status,
        u.join_date,
        u.level_depth,
        w.balance,
        w.total_earned,
        w.total_withdrawn,
        fn_available_balance(u.user_id)                         AS available_balance,
        fn_direct_count(u.user_id)                              AS direct_team,
        fn_team_size(u.user_id)                                 AS total_team,
        (SELECT IFNULL(SUM(c.amount), 0) FROM commissions c
          WHERE c.earner_id = u.user_id AND c.status = 'PENDING') AS pending_income,
        (SELECT COUNT(*) FROM referral_clicks rc
          WHERE rc.referrer_id = u.user_id)                     AS total_clicks
FROM    users u
JOIN    wallets w ON w.user_id = u.user_id;

-- V2. Commissions with readable names (used by income pages & admin)
CREATE OR REPLACE VIEW v_commission_details AS
SELECT  c.commission_id,
        c.earner_id,
        e.full_name      AS earner_name,
        e.referral_code  AS earner_code,
        c.from_user_id,
        f.full_name      AS from_name,
        f.referral_code  AS from_code,
        c.order_id,
        p.name           AS package_name,
        o.amount         AS order_amount,
        c.level_no,
        c.percentage,
        c.amount,
        c.status,
        c.created_at,
        c.processed_at
FROM    commissions c
JOIN    users    e ON e.user_id    = c.earner_id
JOIN    users    f ON f.user_id    = c.from_user_id
JOIN    orders   o ON o.order_id   = c.order_id
JOIN    packages p ON p.package_id = o.package_id;

-- V3. Leaderboard using a WINDOW FUNCTION (RANK)
CREATE OR REPLACE VIEW v_top_earners AS
SELECT  u.user_id,
        u.full_name,
        u.referral_code,
        w.total_earned,
        fn_direct_count(u.user_id) AS direct_team,
        RANK() OVER (ORDER BY w.total_earned DESC) AS earner_rank
FROM    users u
JOIN    wallets w ON w.user_id = u.user_id;

-- V4. Approved income per member per month (for line charts)
CREATE OR REPLACE VIEW v_monthly_income AS
SELECT  earner_id                          AS user_id,
        DATE_FORMAT(created_at, '%Y-%m')   AS month,
        SUM(amount)                        AS income,
        COUNT(*)                           AS commission_count
FROM    commissions
WHERE   status = 'APPROVED'
GROUP BY earner_id, DATE_FORMAT(created_at, '%Y-%m');

-- V5. Company-wide totals for the admin dashboard (single row)
CREATE OR REPLACE VIEW v_admin_summary AS
SELECT  (SELECT COUNT(*) FROM users)                                        AS total_members,
        (SELECT COUNT(*) FROM users WHERE status = 'ACTIVE')                AS active_members,
        (SELECT IFNULL(SUM(amount), 0) FROM orders)                         AS total_sales,
        (SELECT COUNT(*) FROM orders)                                       AS total_orders,
        (SELECT IFNULL(SUM(amount), 0) FROM commissions
          WHERE status = 'APPROVED')                                        AS commissions_paid,
        (SELECT IFNULL(SUM(amount), 0) FROM commissions
          WHERE status = 'PENDING')                                         AS commissions_pending,
        (SELECT COUNT(*) FROM commissions WHERE status = 'PENDING')         AS pending_commission_count,
        (SELECT IFNULL(SUM(amount), 0) FROM withdrawals
          WHERE status = 'APPROVED')                                        AS total_withdrawn,
        (SELECT COUNT(*) FROM withdrawals WHERE status = 'REQUESTED')       AS pending_withdrawals,
        (SELECT IFNULL(SUM(balance), 0) FROM wallets)                       AS wallet_liability;

-- V6. Sales per month (company level)
CREATE OR REPLACE VIEW v_monthly_sales AS
SELECT  DATE_FORMAT(order_date, '%Y-%m') AS month,
        COUNT(*)                         AS orders,
        SUM(amount)                      AS sales
FROM    orders
GROUP BY DATE_FORMAT(order_date, '%Y-%m');
