-- =====================================================================
--  ReferNet : File 05 : SAMPLE DATA
--  Admin login  : admin / admin123
--  Member login : <email> / password123   (e.g. arjun@refernet.test)
-- =====================================================================
USE refernet_db;

SET @admin_hash  = 'pbkdf2:sha256:100000$liYtKBk0AaeRwasv$93b31eebd533e0de8a008782b72b932283b7d60be07accd3e8f52c36536c3aa5';
SET @member_hash = 'pbkdf2:sha256:100000$apMDwvDa2zNGbIIv$106a7dcd689c2be83eb96f4c1db9940276b237d3e7f1b9200512f7ed27b3a931';

-- ---------------------------------------------------------------------
-- Admin
-- ---------------------------------------------------------------------
INSERT INTO admins (username, full_name, password_hash)
VALUES ('admin', 'System Administrator', @admin_hash);

-- ---------------------------------------------------------------------
-- Packages
-- ---------------------------------------------------------------------
INSERT INTO packages (package_id, name, price, bv, description) VALUES
(1, 'Starter',   1000.00,  100, 'Entry level wellness kit'),
(2, 'Silver',    2500.00,  250, 'Monthly nutrition bundle'),
(3, 'Gold',      5000.00,  500, 'Family health combo pack'),
(4, 'Platinum', 10000.00, 1000, 'Premium annual membership kit');

-- ---------------------------------------------------------------------
-- Commission plan : 5-level unilevel
-- ---------------------------------------------------------------------
INSERT INTO commission_levels (level_no, percentage, is_active) VALUES
(1, 10.00, TRUE),
(2,  5.00, TRUE),
(3,  3.00, TRUE),
(4,  2.00, TRUE),
(5,  1.00, TRUE);

-- ---------------------------------------------------------------------
-- Members  (parents are always inserted before their children;
--           trigger T1 computes level_depth, trigger T2 creates the wallet)
-- ---------------------------------------------------------------------
INSERT INTO users (user_id, full_name, email, phone, password_hash, referral_code, sponsor_id, join_date) VALUES
( 1, 'Arjun Mehta',      'arjun@refernet.test',    '9876500001', @member_hash, 'RN0001', NULL, '2026-06-01 10:00:00'),
-- level 1
( 2, 'Priya Sharma',     'priya@refernet.test',    '9876500002', @member_hash, 'RN0002',  1, '2026-06-03 11:15:00'),
( 3, 'Rahul Verma',      'rahul@refernet.test',    '9876500003', @member_hash, 'RN0003',  1, '2026-06-05 09:40:00'),
( 4, 'Sneha Iyer',       'sneha@refernet.test',    '9876500004', @member_hash, 'RN0004',  1, '2026-06-09 16:20:00'),
-- level 2
( 5, 'Karan Patel',      'karan@refernet.test',    '9876500005', @member_hash, 'RN0005',  2, '2026-06-14 12:00:00'),
( 6, 'Ananya Rao',       'ananya@refernet.test',   '9876500006', @member_hash, 'RN0006',  2, '2026-06-18 18:30:00'),
( 7, 'Vikram Singh',     'vikram@refernet.test',   '9876500007', @member_hash, 'RN0007',  2, '2026-06-25 10:10:00'),
( 8, 'Neha Gupta',       'neha@refernet.test',     '9876500008', @member_hash, 'RN0008',  3, '2026-06-28 14:45:00'),
( 9, 'Rohan Das',        'rohan@refernet.test',    '9876500009', @member_hash, 'RN0009',  3, '2026-07-02 09:05:00'),
(10, 'Meera Nair',       'meera@refernet.test',    '9876500010', @member_hash, 'RN0010',  4, '2026-07-06 17:50:00'),
(11, 'Aditya Kulkarni',  'aditya@refernet.test',   '9876500011', @member_hash, 'RN0011',  4, '2026-07-11 13:25:00'),
-- level 3
(12, 'Kavya Reddy',      'kavya@refernet.test',    '9876500012', @member_hash, 'RN0012',  5, '2026-07-15 10:30:00'),
(13, 'Siddharth Jain',   'siddharth@refernet.test','9876500013', @member_hash, 'RN0013',  5, '2026-07-20 15:15:00'),
(14, 'Pooja Menon',      'pooja@refernet.test',    '9876500014', @member_hash, 'RN0014',  6, '2026-07-24 11:40:00'),
(15, 'Harsh Vardhan',    'harsh@refernet.test',    '9876500015', @member_hash, 'RN0015',  7, '2026-07-29 19:00:00'),
(16, 'Ishita Bose',      'ishita@refernet.test',   '9876500016', @member_hash, 'RN0016',  7, '2026-08-03 08:55:00'),
(17, 'Manish Tiwari',    'manish@refernet.test',   '9876500017', @member_hash, 'RN0017',  8, '2026-08-07 12:20:00'),
(18, 'Divya Pillai',     'divya@refernet.test',    '9876500018', @member_hash, 'RN0018',  8, '2026-08-12 16:35:00'),
(19, 'Nikhil Joshi',     'nikhil@refernet.test',   '9876500019', @member_hash, 'RN0019',  9, '2026-08-16 10:00:00'),
(20, 'Riya Kapoor',      'riya@refernet.test',     '9876500020', @member_hash, 'RN0020', 10, '2026-08-21 14:10:00'),
(21, 'Aman Khanna',      'aman@refernet.test',     '9876500021', @member_hash, 'RN0021', 10, '2026-08-26 09:30:00'),
-- level 4
(22, 'Tanvi Desai',      'tanvi@refernet.test',    '9876500022', @member_hash, 'RN0022', 12, '2026-09-01 11:00:00'),
(23, 'Yash Malhotra',    'yash@refernet.test',     '9876500023', @member_hash, 'RN0023', 12, '2026-09-06 17:45:00'),
(24, 'Shreya Ghosh',     'shreya@refernet.test',   '9876500024', @member_hash, 'RN0024', 13, '2026-09-12 13:30:00'),
(25, 'Kunal Saxena',     'kunal@refernet.test',    '9876500025', @member_hash, 'RN0025', 14, '2026-09-18 10:20:00'),
(26, 'Aisha Khan',       'aisha@refernet.test',    '9876500026', @member_hash, 'RN0026', 17, '2026-09-24 15:50:00'),
(27, 'Varun Chopra',     'varun@refernet.test',    '9876500027', @member_hash, 'RN0027', 17, '2026-10-01 12:05:00'),
-- level 5
(28, 'Lakshmi Krishnan', 'lakshmi@refernet.test',  '9876500028', @member_hash, 'RN0028', 22, '2026-10-09 09:45:00'),
(29, 'Dev Agarwal',      'dev@refernet.test',      '9876500029', @member_hash, 'RN0029', 22, '2026-10-17 18:15:00'),
(30, 'Zoya Mirza',       'zoya@refernet.test',     '9876500030', @member_hash, 'RN0030', 24, '2026-10-26 11:35:00'),
-- level 6
(31, 'Omkar Patil',      'omkar@refernet.test',    '9876500031', @member_hash, 'RN0031', 28, '2026-11-05 14:00:00');

ALTER TABLE users AUTO_INCREMENT = 32;

-- ---------------------------------------------------------------------
-- Orders : every purchase goes through sp_place_order, so commissions
--          for up to 5 upline levels are generated automatically.
-- ---------------------------------------------------------------------
CALL sp_place_order( 1, 4, '2026-06-01 12:00:00', @o);
CALL sp_place_order( 2, 3, '2026-06-03 13:00:00', @o);
CALL sp_place_order( 3, 3, '2026-06-05 12:30:00', @o);
CALL sp_place_order( 4, 2, '2026-06-10 10:00:00', @o);
CALL sp_place_order( 5, 4, '2026-06-14 15:00:00', @o);
CALL sp_place_order( 6, 2, '2026-06-19 11:00:00', @o);
CALL sp_place_order( 7, 3, '2026-06-26 12:00:00', @o);
CALL sp_place_order( 8, 2, '2026-06-29 10:30:00', @o);
CALL sp_place_order( 9, 1, '2026-07-02 11:00:00', @o);
CALL sp_place_order(10, 3, '2026-07-07 09:00:00', @o);
CALL sp_place_order(11, 1, '2026-07-12 14:00:00', @o);
CALL sp_place_order(12, 4, '2026-07-15 12:00:00', @o);
CALL sp_place_order(13, 2, '2026-07-21 10:00:00', @o);
CALL sp_place_order(14, 3, '2026-07-25 16:00:00', @o);
CALL sp_place_order(15, 1, '2026-07-30 11:30:00', @o);
CALL sp_place_order(16, 2, '2026-08-03 12:00:00', @o);
CALL sp_place_order(17, 3, '2026-08-08 13:00:00', @o);
CALL sp_place_order(18, 1, '2026-08-12 18:00:00', @o);
CALL sp_place_order(19, 2, '2026-08-17 10:00:00', @o);
CALL sp_place_order(20, 2, '2026-08-22 11:00:00', @o);
CALL sp_place_order(21, 1, '2026-08-27 15:00:00', @o);
CALL sp_place_order( 5, 3, '2026-08-30 12:00:00', @o);   -- repeat purchase
CALL sp_place_order(22, 3, '2026-09-02 10:00:00', @o);
CALL sp_place_order(23, 2, '2026-09-07 12:00:00', @o);
CALL sp_place_order(24, 4, '2026-09-13 14:00:00', @o);
CALL sp_place_order(25, 1, '2026-09-19 09:30:00', @o);
CALL sp_place_order(26, 2, '2026-09-25 17:00:00', @o);
CALL sp_place_order(12, 3, '2026-09-28 11:00:00', @o);   -- repeat purchase
CALL sp_place_order(27, 3, '2026-10-02 13:00:00', @o);
CALL sp_place_order(28, 2, '2026-10-10 10:00:00', @o);
CALL sp_place_order(29, 1, '2026-10-18 19:00:00', @o);
CALL sp_place_order( 7, 4, '2026-10-22 12:00:00', @o);   -- repeat purchase
CALL sp_place_order(30, 3, '2026-10-27 12:30:00', @o);
CALL sp_place_order(17, 2, '2026-11-02 10:00:00', @o);   -- repeat purchase
CALL sp_place_order(31, 4, '2026-11-06 15:00:00', @o);
CALL sp_place_order(22, 2, '2026-11-15 11:00:00', @o);   -- repeat purchase
CALL sp_place_order(24, 1, '2026-11-22 16:00:00', @o);   -- repeat purchase
CALL sp_place_order(13, 3, '2026-11-28 13:00:00', @o);   -- repeat purchase

-- One member becomes inactive AFTER joining (shows commission skipping)
UPDATE users SET status = 'INACTIVE' WHERE user_id = 19;

-- ---------------------------------------------------------------------
-- Admin approves all commissions created before 20-Nov-2026.
-- Trigger T6 credits each wallet and writes the ledger entry.
-- The newer ones stay PENDING so the approval screen has work to do.
-- ---------------------------------------------------------------------
UPDATE commissions SET status = 'APPROVED' WHERE created_at < '2026-11-20';

-- Back-date the processing / ledger timestamps so history looks realistic
UPDATE commissions SET processed_at = DATE_ADD(created_at, INTERVAL 2 DAY) WHERE status = 'APPROVED';
UPDATE transactions t
  JOIN commissions c ON t.ref_type = 'COMMISSION' AND t.ref_id = c.commission_id
   SET t.created_at = c.processed_at;

-- ---------------------------------------------------------------------
-- Withdrawals (trigger T7 checks the balance, T9 debits on approval)
-- ---------------------------------------------------------------------
INSERT INTO withdrawals (user_id, amount, method, account_details, requested_at)
VALUES (1, 2000.00, 'BANK', 'HDFC XXXX4521', '2026-09-10 10:00:00');
CALL sp_process_withdrawal(LAST_INSERT_ID(), 'APPROVED', 'Paid via NEFT');

INSERT INTO withdrawals (user_id, amount, method, account_details, requested_at)
VALUES (2, 1500.00, 'UPI', 'priya@okaxis', '2026-10-05 12:00:00');
CALL sp_process_withdrawal(LAST_INSERT_ID(), 'APPROVED', 'Paid via UPI');

INSERT INTO withdrawals (user_id, amount, method, account_details, requested_at)
VALUES (5, 1000.00, 'UPI', 'karan@ybl', '2026-11-01 09:30:00');
CALL sp_process_withdrawal(LAST_INSERT_ID(), 'REJECTED', 'UPI ID could not be verified');

INSERT INTO withdrawals (user_id, amount, method, account_details, requested_at)
VALUES (5, 800.00, 'BANK', 'SBI XXXX7788', '2026-11-25 11:00:00');

INSERT INTO withdrawals (user_id, amount, method, account_details, requested_at)
VALUES (3, 1000.00, 'BANK', 'ICICI XXXX1290', '2026-11-27 15:45:00');

UPDATE withdrawals SET processed_at = DATE_ADD(requested_at, INTERVAL 1 DAY) WHERE status <> 'REQUESTED';
UPDATE transactions t
  JOIN withdrawals w ON t.ref_type = 'WITHDRAWAL' AND t.ref_id = w.withdrawal_id
   SET t.created_at = w.processed_at;

-- ---------------------------------------------------------------------
-- Referral link clicks (generated with a recursive CTE number series)
-- ---------------------------------------------------------------------
INSERT INTO referral_clicks (referrer_id, ip_address, user_agent, clicked_at)
WITH RECURSIVE n AS (
    SELECT 1 AS x
    UNION ALL
    SELECT x + 1 FROM n WHERE x < 240
)
SELECT  1 + MOD(x * 7, 18),
        CONCAT('103.21.', MOD(x, 50), '.', MOD(x * 3, 250)),
        'Mozilla/5.0',
        TIMESTAMP('2026-06-01 09:00:00') + INTERVAL MOD(x * 13, 180) DAY + INTERVAL MOD(x * 37, 600) MINUTE
FROM n;
