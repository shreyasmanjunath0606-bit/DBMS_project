-- =====================================================================
--  ReferNet : File 06 : SAMPLE QUERIES (for viva / demonstration)
--  Run after files 01-05.  Each query is labelled with the concept it shows.
-- =====================================================================
USE refernet_db;

-- Q1. [JOIN + self-join] Every member with the name of their sponsor
SELECT  m.referral_code, m.full_name AS member, s.full_name AS sponsor, m.level_depth
FROM    users m
LEFT JOIN users s ON s.user_id = m.sponsor_id
ORDER BY m.level_depth, m.user_id;

-- Q2. [RECURSIVE CTE] Full downline of Priya Sharma (user 2) with relative level
WITH RECURSIVE downline AS (
    SELECT user_id, full_name, sponsor_id, 0 AS lvl FROM users WHERE user_id = 2
    UNION ALL
    SELECT u.user_id, u.full_name, u.sponsor_id, d.lvl + 1
      FROM users u JOIN downline d ON u.sponsor_id = d.user_id
)
SELECT * FROM downline WHERE lvl > 0 ORDER BY lvl, user_id;

-- Q3. [RECURSIVE CTE + GROUP BY] Team count at each level under the root
WITH RECURSIVE downline AS (
    SELECT user_id, 0 AS lvl FROM users WHERE user_id = 1
    UNION ALL
    SELECT u.user_id, d.lvl + 1 FROM users u JOIN downline d ON u.sponsor_id = d.user_id
)
SELECT lvl AS level_no, COUNT(*) AS members
FROM downline WHERE lvl > 0
GROUP BY lvl ORDER BY lvl;

-- Q4. [STORED PROCEDURE] Upline chain of Omkar Patil (the deepest member)
CALL sp_get_upline(31);

-- Q5. [STORED FUNCTION] Direct and total team for each level-1 member
SELECT full_name, fn_direct_count(user_id) AS direct_team, fn_team_size(user_id) AS total_team
FROM   users WHERE level_depth = 1;

-- Q6. [VIEW + WINDOW FUNCTION] Top 10 earners
SELECT * FROM v_top_earners WHERE earner_rank <= 10;

-- Q7. [AGGREGATE + HAVING] Members who earned more than 1,000 from level-1 commissions
SELECT  e.full_name, SUM(c.amount) AS level1_income
FROM    commissions c JOIN users e ON e.user_id = c.earner_id
WHERE   c.level_no = 1 AND c.status = 'APPROVED'
GROUP BY e.user_id, e.full_name
HAVING  SUM(c.amount) > 1000
ORDER BY level1_income DESC;

-- Q8. [GROUP BY] Commission paid per level (how the plan spends money)
SELECT  level_no, COUNT(*) AS payouts, SUM(amount) AS total_paid,
        ROUND(AVG(amount), 2) AS avg_payout
FROM    commissions WHERE status = 'APPROVED'
GROUP BY level_no ORDER BY level_no;

-- Q9. [SUBQUERY] Members who have never placed an order
SELECT user_id, full_name FROM users
WHERE  user_id NOT IN (SELECT DISTINCT user_id FROM orders);

-- Q10. [CORRELATED SUBQUERY] Members who earned more than their own sponsor
SELECT  m.full_name, wm.total_earned, s.full_name AS sponsor, ws.total_earned AS sponsor_earned
FROM    users m
JOIN    wallets wm ON wm.user_id = m.user_id
JOIN    users s    ON s.user_id  = m.sponsor_id
JOIN    wallets ws ON ws.user_id = s.user_id
WHERE   wm.total_earned > ws.total_earned;

-- Q11. [LEFT JOIN + CASE] Referral link conversion rate per member
SELECT  u.full_name,
        COUNT(DISTINCT rc.click_id)                       AS clicks,
        fn_direct_count(u.user_id)                        AS signups,
        CASE WHEN COUNT(DISTINCT rc.click_id) = 0 THEN 0
             ELSE ROUND(fn_direct_count(u.user_id) * 100 / COUNT(DISTINCT rc.click_id), 2)
        END                                               AS conversion_pct
FROM    users u
LEFT JOIN referral_clicks rc ON rc.referrer_id = u.user_id
GROUP BY u.user_id, u.full_name
ORDER BY clicks DESC;

-- Q12. [VIEW] Monthly company sales
SELECT * FROM v_monthly_sales ORDER BY month;

-- Q13. [VIEW] Admin dashboard totals
SELECT * FROM v_admin_summary;

-- Q14. [WINDOW FUNCTION] Running wallet balance check against the ledger for user 1
SELECT  txn_id, txn_type, amount, balance_after,
        SUM(CASE WHEN txn_type = 'CREDIT' THEN amount ELSE -amount END)
            OVER (ORDER BY txn_id) AS running_total
FROM    transactions WHERE user_id = 1 ORDER BY txn_id;

-- Q15. [INTEGRITY CHECK] Wallet balance must equal credits - debits for every user
SELECT  w.user_id, w.balance,
        IFNULL(SUM(CASE WHEN t.txn_type = 'CREDIT' THEN t.amount ELSE -t.amount END), 0) AS ledger
FROM    wallets w LEFT JOIN transactions t ON t.user_id = w.user_id
GROUP BY w.user_id, w.balance
HAVING  w.balance <> ledger;          -- should return 0 rows

-- ---------------------------------------------------------------------
--  Demonstrations of rules being ENFORCED (each one is expected to fail).
--  Uncomment one at a time to show the error message.
-- ---------------------------------------------------------------------
-- (a) CHECK constraint : negative package price
-- INSERT INTO packages (name, price) VALUES ('Bad', -10);

-- (b) Trigger T7 : withdrawal larger than available balance
-- INSERT INTO withdrawals (user_id, amount, method, account_details) VALUES (31, 999999, 'UPI', 'x@upi');

-- (c) Trigger T3 : changing a sponsor is not allowed
-- UPDATE users SET sponsor_id = 3 WHERE user_id = 5;

-- (d) Trigger T5 : approving an already-approved commission
-- UPDATE commissions SET status = 'REJECTED' WHERE commission_id = 1;

-- (e) Procedure P1 : registering with an invalid referral code
-- CALL sp_register_user('Test', 't@x.com', '9999999999', 'hash', 'NOPE', @id);

-- (f) UNIQUE constraint : same order cannot pay the same earner twice
-- INSERT INTO commissions (earner_id, from_user_id, order_id, level_no, percentage, amount)
-- SELECT earner_id, from_user_id, order_id, level_no, percentage, amount FROM commissions LIMIT 1;
