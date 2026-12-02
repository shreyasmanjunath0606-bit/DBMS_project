-- =====================================================================
--  ReferNet : File 03 : TRIGGERS
--  Business rules enforced inside the database itself.
-- =====================================================================
USE refernet_db;

DROP TRIGGER IF EXISTS trg_users_before_insert;
DROP TRIGGER IF EXISTS trg_users_after_insert;
DROP TRIGGER IF EXISTS trg_users_before_update;
DROP TRIGGER IF EXISTS trg_users_after_update;
DROP TRIGGER IF EXISTS trg_commissions_before_update;
DROP TRIGGER IF EXISTS trg_commissions_after_update;
DROP TRIGGER IF EXISTS trg_withdrawals_before_insert;
DROP TRIGGER IF EXISTS trg_withdrawals_after_insert;
DROP TRIGGER IF EXISTS trg_withdrawals_before_update;
DROP TRIGGER IF EXISTS trg_withdrawals_after_update;
DROP TRIGGER IF EXISTS trg_levels_after_update;

DELIMITER $$

-- ---------------------------------------------------------------------
-- T1. Before a member is inserted: validate sponsor & compute tree depth
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_users_before_insert
BEFORE INSERT ON users
FOR EACH ROW
BEGIN
    DECLARE v_depth INT DEFAULT NULL;

    IF NEW.sponsor_id IS NOT NULL THEN
        SELECT level_depth INTO v_depth FROM users WHERE user_id = NEW.sponsor_id;
        IF v_depth IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sponsor does not exist';
        END IF;
        SET NEW.level_depth = v_depth + 1;
    ELSE
        SET NEW.level_depth = 0;
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T2. After a member is inserted: auto-create their wallet + audit entry
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_users_after_insert
AFTER INSERT ON users
FOR EACH ROW
BEGIN
    INSERT INTO wallets (user_id) VALUES (NEW.user_id);

    INSERT INTO audit_log (table_name, action, record_id, details)
    VALUES ('users', 'REGISTER', NEW.user_id,
            CONCAT('New member ', NEW.full_name, ' joined under sponsor #', IFNULL(NEW.sponsor_id, 'ROOT')));
END$$

-- ---------------------------------------------------------------------
-- T3. A member's sponsor can never be changed (protects the tree)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_users_before_update
BEFORE UPDATE ON users
FOR EACH ROW
BEGIN
    IF NOT (NEW.sponsor_id <=> OLD.sponsor_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sponsor of a member cannot be changed';
    END IF;
    SET NEW.level_depth = OLD.level_depth;
END$$

-- ---------------------------------------------------------------------
-- T4. Log member status changes (ACTIVE / INACTIVE / BLOCKED)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_users_after_update
AFTER UPDATE ON users
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('users', 'STATUS_CHANGE', NEW.user_id,
                CONCAT(OLD.status, ' -> ', NEW.status));
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T5. A commission can be processed only once (PENDING -> APPROVED/REJECTED)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_commissions_before_update
BEFORE UPDATE ON commissions
FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        IF OLD.status <> 'PENDING' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Commission has already been processed';
        END IF;
        SET NEW.processed_at = NOW();
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T6. When a commission is APPROVED -> credit wallet + write ledger entry
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_commissions_after_update
AFTER UPDATE ON commissions
FOR EACH ROW
BEGIN
    DECLARE v_balance DECIMAL(12,2);

    IF OLD.status = 'PENDING' AND NEW.status = 'APPROVED' THEN
        UPDATE wallets
           SET balance      = balance + NEW.amount,
               total_earned = total_earned + NEW.amount
         WHERE user_id = NEW.earner_id;

        SELECT balance INTO v_balance FROM wallets WHERE user_id = NEW.earner_id;

        INSERT INTO transactions (user_id, txn_type, amount, balance_after, ref_type, ref_id, description)
        VALUES (NEW.earner_id, 'CREDIT', NEW.amount, v_balance, 'COMMISSION', NEW.commission_id,
                CONCAT('Level ', NEW.level_no, ' commission from order #', NEW.order_id));

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('commissions', 'APPROVED', NEW.commission_id,
                CONCAT('Credited ', NEW.amount, ' to member #', NEW.earner_id));

    ELSEIF OLD.status = 'PENDING' AND NEW.status = 'REJECTED' THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('commissions', 'REJECTED', NEW.commission_id,
                CONCAT('Rejected ', NEW.amount, ' for member #', NEW.earner_id));
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T7. A withdrawal request cannot exceed the AVAILABLE balance
--     (balance minus other requests still waiting for approval)
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_withdrawals_before_insert
BEFORE INSERT ON withdrawals
FOR EACH ROW
BEGIN
    IF NEW.amount > fn_available_balance(NEW.user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient available wallet balance';
    END IF;
    SET NEW.status = 'REQUESTED';
END$$

CREATE TRIGGER trg_withdrawals_after_insert
AFTER INSERT ON withdrawals
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, action, record_id, details)
    VALUES ('withdrawals', 'REQUESTED', NEW.withdrawal_id,
            CONCAT('Member #', NEW.user_id, ' requested ', NEW.amount, ' via ', NEW.method));
END$$

-- ---------------------------------------------------------------------
-- T8. A withdrawal can be processed only once
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_withdrawals_before_update
BEFORE UPDATE ON withdrawals
FOR EACH ROW
BEGIN
    DECLARE v_balance DECIMAL(12,2);

    IF NEW.status <> OLD.status THEN
        IF OLD.status <> 'REQUESTED' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Withdrawal has already been processed';
        END IF;
        IF NEW.status = 'APPROVED' THEN
            SELECT balance INTO v_balance FROM wallets WHERE user_id = NEW.user_id;
            IF v_balance < NEW.amount THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Wallet balance is lower than the withdrawal amount';
            END IF;
        END IF;
        SET NEW.processed_at = NOW();
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T9. When a withdrawal is APPROVED -> debit wallet + ledger entry
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_withdrawals_after_update
AFTER UPDATE ON withdrawals
FOR EACH ROW
BEGIN
    DECLARE v_balance DECIMAL(12,2);

    IF OLD.status = 'REQUESTED' AND NEW.status = 'APPROVED' THEN
        UPDATE wallets
           SET balance         = balance - NEW.amount,
               total_withdrawn = total_withdrawn + NEW.amount
         WHERE user_id = NEW.user_id;

        SELECT balance INTO v_balance FROM wallets WHERE user_id = NEW.user_id;

        INSERT INTO transactions (user_id, txn_type, amount, balance_after, ref_type, ref_id, description)
        VALUES (NEW.user_id, 'DEBIT', NEW.amount, v_balance, 'WITHDRAWAL', NEW.withdrawal_id,
                CONCAT('Withdrawal via ', NEW.method));
    END IF;

    IF NEW.status <> OLD.status THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('withdrawals', NEW.status, NEW.withdrawal_id,
                CONCAT('Withdrawal of ', NEW.amount, ' for member #', NEW.user_id, ' ', NEW.status));
    END IF;
END$$

-- ---------------------------------------------------------------------
-- T10. Log every change to the commission plan
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_levels_after_update
AFTER UPDATE ON commission_levels
FOR EACH ROW
BEGIN
    IF NEW.percentage <> OLD.percentage OR NEW.is_active <> OLD.is_active THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('commission_levels', 'PLAN_CHANGE', NEW.level_no,
                CONCAT('Level ', NEW.level_no, ': ', OLD.percentage, '% -> ', NEW.percentage,
                       '%, active=', NEW.is_active));
    END IF;
END$$

DELIMITER ;
