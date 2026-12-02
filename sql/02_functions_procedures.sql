-- =====================================================================
--  ReferNet : File 02 : STORED FUNCTIONS & STORED PROCEDURES
-- =====================================================================
USE refernet_db;

DROP FUNCTION  IF EXISTS fn_team_size;
DROP FUNCTION  IF EXISTS fn_direct_count;
DROP FUNCTION  IF EXISTS fn_available_balance;
DROP PROCEDURE IF EXISTS sp_register_user;
DROP PROCEDURE IF EXISTS sp_distribute_commission;
DROP PROCEDURE IF EXISTS sp_place_order;
DROP PROCEDURE IF EXISTS sp_process_commission;
DROP PROCEDURE IF EXISTS sp_approve_all_pending;
DROP PROCEDURE IF EXISTS sp_process_withdrawal;
DROP PROCEDURE IF EXISTS sp_get_downline;
DROP PROCEDURE IF EXISTS sp_get_upline;

DELIMITER $$

-- =====================================================================
--  FUNCTIONS
-- =====================================================================

-- F1. Total team size (whole downline, every level) using a RECURSIVE CTE
CREATE FUNCTION fn_team_size(p_user_id INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT DEFAULT 0;

    WITH RECURSIVE downline AS (
        SELECT user_id FROM users WHERE sponsor_id = p_user_id
        UNION ALL
        SELECT u.user_id
          FROM users u
          JOIN downline d ON u.sponsor_id = d.user_id
    )
    SELECT COUNT(*) INTO v_count FROM downline;

    RETURN v_count;
END$$

-- F2. Number of directly referred members (level 1 only)
CREATE FUNCTION fn_direct_count(p_user_id INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT DEFAULT 0;
    SELECT COUNT(*) INTO v_count FROM users WHERE sponsor_id = p_user_id;
    RETURN v_count;
END$$

-- F3. Balance that can still be withdrawn
--     = wallet balance - withdrawals that are waiting for approval
CREATE FUNCTION fn_available_balance(p_user_id INT)
RETURNS DECIMAL(12,2)
READS SQL DATA
BEGIN
    DECLARE v_balance DECIMAL(12,2) DEFAULT 0;
    DECLARE v_on_hold DECIMAL(12,2) DEFAULT 0;

    SELECT IFNULL(MAX(balance), 0) INTO v_balance FROM wallets WHERE user_id = p_user_id;

    SELECT IFNULL(SUM(amount), 0) INTO v_on_hold
      FROM withdrawals
     WHERE user_id = p_user_id AND status = 'REQUESTED';

    RETURN v_balance - v_on_hold;
END$$

-- =====================================================================
--  PROCEDURES
-- =====================================================================

-- P1. Register a member using the sponsor's referral code.
--     Runs as ONE transaction: insert user -> (trigger creates wallet)
--     -> generate the member's own referral code.
CREATE PROCEDURE sp_register_user(
    IN  p_full_name     VARCHAR(100),
    IN  p_email         VARCHAR(120),
    IN  p_phone         VARCHAR(15),
    IN  p_password_hash VARCHAR(255),
    IN  p_sponsor_code  VARCHAR(40),
    OUT p_user_id       INT
)
BEGIN
    DECLARE v_sponsor_id INT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SELECT MAX(user_id) INTO v_sponsor_id
      FROM users
     WHERE referral_code = p_sponsor_code AND status = 'ACTIVE';

    IF v_sponsor_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid or inactive referral code';
    END IF;

    START TRANSACTION;
        INSERT INTO users (full_name, email, phone, password_hash, referral_code, sponsor_id)
        VALUES (p_full_name, p_email, p_phone, p_password_hash, UUID(), v_sponsor_id);

        SET p_user_id = LAST_INSERT_ID();

        UPDATE users
           SET referral_code = CONCAT('RN', LPAD(p_user_id, 4, '0'))
         WHERE user_id = p_user_id;
    COMMIT;
END$$

-- P2. Walk UP the sponsor chain from the buyer and create one commission
--     row per upline level, using the % configured in commission_levels.
--     Inactive / blocked upline members are skipped (no payout for that level).
--     NOTE: no transaction here - it is always called inside sp_place_order.
CREATE PROCEDURE sp_distribute_commission(IN p_order_id INT)
BEGIN
    DECLARE v_buyer      INT;
    DECLARE v_amount     DECIMAL(10,2);
    DECLARE v_order_date DATETIME;
    DECLARE v_current    INT;
    DECLARE v_level      INT DEFAULT 1;
    DECLARE v_max_level  INT DEFAULT 0;
    DECLARE v_pct        DECIMAL(5,2);
    DECLARE v_status     VARCHAR(10);

    SELECT user_id, amount, order_date
      INTO v_buyer, v_amount, v_order_date
      FROM orders WHERE order_id = p_order_id;

    SELECT IFNULL(MAX(level_no), 0) INTO v_max_level FROM commission_levels;

    -- start with the buyer's direct sponsor (level 1)
    SELECT sponsor_id INTO v_current FROM users WHERE user_id = v_buyer;

    WHILE v_current IS NOT NULL AND v_level <= v_max_level DO

        SELECT MAX(percentage) INTO v_pct
          FROM commission_levels
         WHERE level_no = v_level AND is_active = TRUE;

        SELECT status INTO v_status FROM users WHERE user_id = v_current;

        IF v_pct IS NOT NULL AND v_pct > 0 AND v_status = 'ACTIVE' THEN
            INSERT INTO commissions
                   (earner_id, from_user_id, order_id, level_no, percentage, amount, created_at)
            VALUES (v_current, v_buyer, p_order_id, v_level, v_pct,
                    ROUND(v_amount * v_pct / 100, 2), v_order_date);
        END IF;

        -- move one level up the tree
        SELECT sponsor_id INTO v_current FROM users WHERE user_id = v_current;
        SET v_level = v_level + 1;
    END WHILE;
END$$

-- P3. Purchase a package. The order AND all of its commissions are saved
--     atomically: if anything fails, everything is rolled back.
CREATE PROCEDURE sp_place_order(
    IN  p_user_id    INT,
    IN  p_package_id INT,
    IN  p_order_date DATETIME,          -- NULL = now
    OUT p_order_id   INT
)
BEGIN
    DECLARE v_price  DECIMAL(10,2) DEFAULT NULL;
    DECLARE v_status VARCHAR(10)   DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SELECT MAX(price) INTO v_price
      FROM packages WHERE package_id = p_package_id AND is_active = TRUE;
    IF v_price IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Package not found or inactive';
    END IF;

    SELECT MAX(status) INTO v_status FROM users WHERE user_id = p_user_id;
    IF v_status IS NULL OR v_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only active members can place orders';
    END IF;

    START TRANSACTION;
        INSERT INTO orders (user_id, package_id, amount, order_date)
        VALUES (p_user_id, p_package_id, v_price, IFNULL(p_order_date, NOW()));

        SET p_order_id = LAST_INSERT_ID();

        CALL sp_distribute_commission(p_order_id);
    COMMIT;
END$$

-- P4. Approve or reject ONE commission (wallet credit happens in trigger T6)
CREATE PROCEDURE sp_process_commission(
    IN p_commission_id INT,
    IN p_action        VARCHAR(10)      -- 'APPROVED' or 'REJECTED'
)
BEGIN
    IF p_action NOT IN ('APPROVED', 'REJECTED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Action must be APPROVED or REJECTED';
    END IF;

    UPDATE commissions SET status = p_action WHERE commission_id = p_commission_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Commission not found';
    END IF;
END$$

-- P5. Approve every pending commission in one transaction; returns how many
CREATE PROCEDURE sp_approve_all_pending(OUT p_count INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        UPDATE commissions SET status = 'APPROVED' WHERE status = 'PENDING';
        SET p_count = ROW_COUNT();
    COMMIT;
END$$

-- P6. Approve or reject a withdrawal (wallet debit happens in trigger T9)
CREATE PROCEDURE sp_process_withdrawal(
    IN p_withdrawal_id INT,
    IN p_action        VARCHAR(10),     -- 'APPROVED' or 'REJECTED'
    IN p_remark        VARCHAR(255)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_action NOT IN ('APPROVED', 'REJECTED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Action must be APPROVED or REJECTED';
    END IF;

    START TRANSACTION;
        UPDATE withdrawals
           SET status = p_action, admin_remark = p_remark
         WHERE withdrawal_id = p_withdrawal_id;

        IF ROW_COUNT() = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Withdrawal not found';
        END IF;
    COMMIT;
END$$

-- P7. Full downline of a member, down to p_max_depth levels (recursive CTE)
CREATE PROCEDURE sp_get_downline(IN p_user_id INT, IN p_max_depth INT)
BEGIN
    WITH RECURSIVE downline AS (
        SELECT user_id, full_name, referral_code, sponsor_id, status, join_date,
               0 AS rel_level
          FROM users WHERE user_id = p_user_id
        UNION ALL
        SELECT u.user_id, u.full_name, u.referral_code, u.sponsor_id, u.status, u.join_date,
               d.rel_level + 1
          FROM users u
          JOIN downline d ON u.sponsor_id = d.user_id
         WHERE d.rel_level < p_max_depth
    )
    SELECT * FROM downline ORDER BY rel_level, user_id;
END$$

-- P8. Upline chain of a member (who earns from this member's purchases)
CREATE PROCEDURE sp_get_upline(IN p_user_id INT)
BEGIN
    WITH RECURSIVE upline AS (
        SELECT user_id, full_name, referral_code, sponsor_id, 0 AS levels_up
          FROM users WHERE user_id = p_user_id
        UNION ALL
        SELECT u.user_id, u.full_name, u.referral_code, u.sponsor_id, up.levels_up + 1
          FROM users u
          JOIN upline up ON u.user_id = up.sponsor_id
    )
    SELECT * FROM upline WHERE levels_up > 0 ORDER BY levels_up;
END$$

DELIMITER ;
