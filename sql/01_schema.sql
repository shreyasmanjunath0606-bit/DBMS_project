-- =====================================================================
--  ReferNet : Multi-Level Marketing (MLM) / Referral Commission System
--  File 01  : Database & table definitions (DDL)
--  DBMS     : MySQL 8.0+
-- =====================================================================

DROP DATABASE IF EXISTS refernet_db;
CREATE DATABASE refernet_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE refernet_db;

-- ---------------------------------------------------------------------
-- 1. ADMINS : people who manage the system
-- ---------------------------------------------------------------------
CREATE TABLE admins (
    admin_id       INT AUTO_INCREMENT PRIMARY KEY,
    username       VARCHAR(50)  NOT NULL UNIQUE,
    full_name      VARCHAR(100) NOT NULL,
    password_hash  VARCHAR(255) NOT NULL,
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 2. USERS : members of the network.
--    sponsor_id is a SELF-REFERENCING foreign key -> forms the referral tree
-- ---------------------------------------------------------------------
CREATE TABLE users (
    user_id        INT AUTO_INCREMENT PRIMARY KEY,
    full_name      VARCHAR(100) NOT NULL,
    email          VARCHAR(120) NOT NULL UNIQUE,
    phone          VARCHAR(15)  NOT NULL,
    password_hash  VARCHAR(255) NOT NULL,
    referral_code  VARCHAR(40)  NOT NULL UNIQUE,
    sponsor_id     INT          NULL,
    level_depth    INT          NOT NULL DEFAULT 0,      -- distance from the root member
    status         ENUM('ACTIVE','INACTIVE','BLOCKED') NOT NULL DEFAULT 'ACTIVE',
    join_date      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_users_sponsor FOREIGN KEY (sponsor_id) REFERENCES users(user_id),
    CONSTRAINT chk_users_phone  CHECK (CHAR_LENGTH(phone) >= 10),
    CONSTRAINT chk_users_depth  CHECK (level_depth >= 0)
) ENGINE = InnoDB;

CREATE INDEX idx_users_sponsor ON users(sponsor_id);
CREATE INDEX idx_users_status  ON users(status);

-- ---------------------------------------------------------------------
-- 3. WALLETS : one wallet per user (1 : 1 relationship)
-- ---------------------------------------------------------------------
CREATE TABLE wallets (
    user_id          INT PRIMARY KEY,
    balance          DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_earned     DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_withdrawn  DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    updated_at       DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_wallet_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT chk_wallet_balance   CHECK (balance >= 0),
    CONSTRAINT chk_wallet_earned    CHECK (total_earned >= 0),
    CONSTRAINT chk_wallet_withdrawn CHECK (total_withdrawn >= 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 4. PACKAGES : products / joining packages a member can buy
-- ---------------------------------------------------------------------
CREATE TABLE packages (
    package_id   INT AUTO_INCREMENT PRIMARY KEY,
    name         VARCHAR(50)   NOT NULL UNIQUE,
    price        DECIMAL(10,2) NOT NULL,
    bv           INT           NOT NULL DEFAULT 0,      -- business volume points
    description  VARCHAR(255)  NULL,
    is_active    BOOLEAN       NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_package_price CHECK (price > 0),
    CONSTRAINT chk_package_bv    CHECK (bv >= 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 5. COMMISSION_LEVELS : % paid to each upline level (admin configurable)
-- ---------------------------------------------------------------------
CREATE TABLE commission_levels (
    level_no    TINYINT      PRIMARY KEY,
    percentage  DECIMAL(5,2) NOT NULL,
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_level_no  CHECK (level_no BETWEEN 1 AND 10),
    CONSTRAINT chk_level_pct CHECK (percentage BETWEEN 0 AND 100)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 6. ORDERS : a package purchase by a member -> triggers commissions
-- ---------------------------------------------------------------------
CREATE TABLE orders (
    order_id    INT AUTO_INCREMENT PRIMARY KEY,
    user_id     INT           NOT NULL,
    package_id  INT           NOT NULL,
    amount      DECIMAL(10,2) NOT NULL,
    order_date  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_order_user    FOREIGN KEY (user_id)    REFERENCES users(user_id),
    CONSTRAINT fk_order_package FOREIGN KEY (package_id) REFERENCES packages(package_id),
    CONSTRAINT chk_order_amount CHECK (amount > 0)
) ENGINE = InnoDB;

CREATE INDEX idx_orders_user ON orders(user_id);

-- ---------------------------------------------------------------------
-- 7. COMMISSIONS : money earned by an upline member from a downline order
-- ---------------------------------------------------------------------
CREATE TABLE commissions (
    commission_id  INT AUTO_INCREMENT PRIMARY KEY,
    earner_id      INT           NOT NULL,             -- who receives the money
    from_user_id   INT           NOT NULL,             -- whose purchase generated it
    order_id       INT           NOT NULL,
    level_no       TINYINT       NOT NULL,
    percentage     DECIMAL(5,2)  NOT NULL,             -- % at the time of payout (history)
    amount         DECIMAL(10,2) NOT NULL,
    status         ENUM('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
    created_at     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at   DATETIME      NULL,
    CONSTRAINT fk_comm_earner FOREIGN KEY (earner_id)    REFERENCES users(user_id),
    CONSTRAINT fk_comm_from   FOREIGN KEY (from_user_id) REFERENCES users(user_id),
    CONSTRAINT fk_comm_order  FOREIGN KEY (order_id)     REFERENCES orders(order_id),
    CONSTRAINT uq_comm_order_earner UNIQUE (order_id, earner_id),   -- no double payout
    CONSTRAINT chk_comm_amount CHECK (amount >= 0),
    CONSTRAINT chk_comm_level  CHECK (level_no BETWEEN 1 AND 10)
) ENGINE = InnoDB;

CREATE INDEX idx_comm_earner_status ON commissions(earner_id, status);

-- ---------------------------------------------------------------------
-- 8. TRANSACTIONS : wallet ledger (every credit / debit)
-- ---------------------------------------------------------------------
CREATE TABLE transactions (
    txn_id         INT AUTO_INCREMENT PRIMARY KEY,
    user_id        INT           NOT NULL,
    txn_type       ENUM('CREDIT','DEBIT') NOT NULL,
    amount         DECIMAL(12,2) NOT NULL,
    balance_after  DECIMAL(12,2) NOT NULL,
    ref_type       ENUM('COMMISSION','WITHDRAWAL','ADJUSTMENT') NOT NULL,
    ref_id         INT           NULL,
    description    VARCHAR(255)  NULL,
    created_at     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_txn_user FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    CONSTRAINT chk_txn_amount CHECK (amount > 0)
) ENGINE = InnoDB;

CREATE INDEX idx_txn_user_date ON transactions(user_id, created_at);

-- ---------------------------------------------------------------------
-- 9. WITHDRAWALS : payout requests from wallet
-- ---------------------------------------------------------------------
CREATE TABLE withdrawals (
    withdrawal_id    INT AUTO_INCREMENT PRIMARY KEY,
    user_id          INT           NOT NULL,
    amount           DECIMAL(12,2) NOT NULL,
    method           ENUM('BANK','UPI') NOT NULL,
    account_details  VARCHAR(150)  NOT NULL,
    status           ENUM('REQUESTED','APPROVED','REJECTED') NOT NULL DEFAULT 'REQUESTED',
    admin_remark     VARCHAR(255)  NULL,
    requested_at     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    processed_at     DATETIME      NULL,
    CONSTRAINT fk_wd_user FOREIGN KEY (user_id) REFERENCES users(user_id),
    CONSTRAINT chk_wd_amount CHECK (amount >= 100)          -- minimum withdrawal
) ENGINE = InnoDB;

CREATE INDEX idx_wd_status ON withdrawals(status);

-- ---------------------------------------------------------------------
-- 10. REFERRAL_CLICKS : every visit to a referral link (for conversion stats)
-- ---------------------------------------------------------------------
CREATE TABLE referral_clicks (
    click_id     INT AUTO_INCREMENT PRIMARY KEY,
    referrer_id  INT          NOT NULL,
    ip_address   VARCHAR(45)  NULL,
    user_agent   VARCHAR(255) NULL,
    clicked_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_click_user FOREIGN KEY (referrer_id) REFERENCES users(user_id) ON DELETE CASCADE
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 11. AUDIT_LOG : filled automatically by triggers
-- ---------------------------------------------------------------------
CREATE TABLE audit_log (
    log_id      INT AUTO_INCREMENT PRIMARY KEY,
    table_name  VARCHAR(50)  NOT NULL,
    action      VARCHAR(30)  NOT NULL,
    record_id   INT          NULL,
    details     VARCHAR(255) NULL,
    logged_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB;
