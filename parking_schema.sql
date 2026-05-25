-- =============================================
-- 智慧停車場管理系統 - 資料庫 Schema
-- parking_management
-- =============================================

DROP Database parking_management;
CREATE DATABASE parking_management;
USE parking_management;

-- =============================================
-- 資料表定義
-- =============================================

-- 1. 會員表
CREATE TABLE Member (
    member_id   VARCHAR(20)  NOT NULL,
    name        VARCHAR(50)  NOT NULL,
    phone       VARCHAR(20)  NOT NULL,
    email       VARCHAR(100) NULL,
   -- created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_Member PRIMARY KEY (member_id),
    CONSTRAINT uq_Member_phone UNIQUE (phone)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- 2. 車輛表
CREATE TABLE Vehicle (
    license_plate VARCHAR(15)  NOT NULL,
    member_id     VARCHAR(20)  NULL,
    CONSTRAINT pk_Vehicle PRIMARY KEY (license_plate),
    CONSTRAINT fk_Vehicle_Member FOREIGN KEY (member_id)
        REFERENCES Member(member_id)
        ON UPDATE CASCADE
        ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- 3. 車位表
CREATE TABLE ParkingSpot (
    spot_id   VARCHAR(10)  NOT NULL,
    floor     VARCHAR(5)   NOT NULL,
    zone      VARCHAR(5)   NOT NULL,
    status    VARCHAR(15)  NOT NULL DEFAULT 'vacant',
    occupant  VARCHAR(15)  NULL,
    CONSTRAINT pk_ParkingSpot PRIMARY KEY (spot_id),
    CONSTRAINT chk_ParkingSpot_status
        CHECK (status IN ('vacant', 'occupied', 'reserved', 'maintenance')),
    CONSTRAINT fk_ParkingSpot_Vehicle FOREIGN KEY (occupant)
        REFERENCES Vehicle(license_plate)
        ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE INDEX idx_ParkingSpot_status  ON ParkingSpot(status);
CREATE INDEX idx_ParkingSpot_occupant ON ParkingSpot(occupant);

-- 4. 停車紀錄表
CREATE TABLE ParkingRecord (
    record_id     INT          NOT NULL AUTO_INCREMENT,
    license_plate VARCHAR(15)  NOT NULL,
    spot_id       VARCHAR(10)  NULL,
    start_time    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    pay_time      DATETIME     NULL,
    end_time      DATETIME     NULL,
    rate          DECIMAL(10,2) NOT NULL DEFAULT 50.00,
    fee           DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    CONSTRAINT pk_ParkingRecord PRIMARY KEY (record_id),
    CONSTRAINT fk_ParkingRecord_Vehicle FOREIGN KEY (license_plate)
        REFERENCES Vehicle(license_plate)
        ON UPDATE CASCADE,
    CONSTRAINT fk_ParkingRecord_Spot FOREIGN KEY (spot_id)
        REFERENCES ParkingSpot(spot_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE INDEX idx_ParkingRecord_plate_end ON ParkingRecord(license_plate, end_time);
CREATE INDEX idx_ParkingRecord_start     ON ParkingRecord(start_time);

-- 5. 折抵表
CREATE TABLE Discount (
    discount_id     INT          NOT NULL AUTO_INCREMENT,
    record_id       INT          NOT NULL,
    member_id       VARCHAR(20)  NULL,
    discount_amount DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    apply_time      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_Discount PRIMARY KEY (discount_id),
    CONSTRAINT fk_Discount_Record FOREIGN KEY (record_id)
        REFERENCES ParkingRecord(record_id)
        ON DELETE CASCADE,
    CONSTRAINT fk_Discount_Member FOREIGN KEY (member_id)
        REFERENCES Member(member_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- =============================================
-- Trigger：車子開出閘門後釋放車位
-- =============================================
DELIMITER $$
/*
CREATE TRIGGER trg_ReleaseSpotAfterExit
AFTER UPDATE ON ParkingRecord
FOR EACH ROW
BEGIN
    -- 只有 end_time 從 NULL 被寫入時才觸發（車子真正離場）
    IF OLD.end_time IS NULL AND NEW.end_time IS NOT NULL THEN
        UPDATE ParkingSpot
        SET status   = 'vacant',
            occupant = NULL
        WHERE spot_id = NEW.spot_id;
    END IF;
END$$
 */
-- =============================================
-- Stored Procedures
-- =============================================

-- F01 / 第1次寫入：車輛入場（閘門攝影機）
CREATE PROCEDURE proc_VehicleEntry(IN p_plate VARCHAR(15))
BEGIN
    -- 臨時客自動建檔
    IF NOT EXISTS (SELECT 1 FROM Vehicle WHERE license_plate = p_plate) THEN
        INSERT INTO Vehicle (license_plate) VALUES (p_plate);
    END IF;
    -- 初始化停車紀錄
    INSERT INTO ParkingRecord (license_plate, start_time, rate)
    VALUES (p_plate, NOW(), 50.00);
    SELECT LAST_INSERT_ID() AS record_id, 'SUCCESS' AS status_code;
END$$

-- 第2次寫入：車位攝影機綁定車位（車停妥後）
CREATE PROCEDURE proc_SpotCameraEnter(IN p_plate VARCHAR(15), IN p_spot VARCHAR(10))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SELECT 'ERROR' AS status_code;
    END;

    START TRANSACTION;
    -- 寫入熱快取
    UPDATE ParkingSpot
    SET status   = 'occupied',
        occupant = p_plate
    WHERE spot_id = p_spot;

    -- 補登大表 spot_id
    UPDATE ParkingRecord
    SET spot_id = p_spot
    WHERE license_plate = p_plate
      AND end_time IS NULL
    ORDER BY start_time DESC
    LIMIT 1;
    COMMIT;
    SELECT 'SUCCESS' AS status_code;
END$$

-- 車位攝影機：車輛離開車位（釋出但尚未出場）
CREATE PROCEDURE proc_SpotCameraLeave(IN p_spot VARCHAR(10))
BEGIN
    UPDATE ParkingSpot
    SET status   = 'vacant',
        occupant = NULL
    WHERE spot_id = p_spot;
    SELECT 'SUCCESS' AS status_code;
END$$

-- 第3次寫入：建立折扣（消費折抵）
CREATE PROCEDURE proc_CreateDiscount(
    IN p_plate  VARCHAR(15),
    IN p_amount DECIMAL(10,2),
    IN p_mem_id VARCHAR(20)
)
BEGIN
    DECLARE v_record_id INT;

    SELECT record_id INTO v_record_id
    FROM ParkingRecord
    WHERE license_plate = p_plate
      AND end_time IS NULL
    ORDER BY start_time DESC
    LIMIT 1;

    IF v_record_id IS NULL THEN
        SELECT 'NOT_IN_LOT' AS status_code;
    ELSE
        INSERT INTO Discount (record_id, member_id, discount_amount)
        VALUES (v_record_id, p_mem_id, p_amount);
        SELECT 'SUCCESS' AS status_code, v_record_id AS record_id;
    END IF;
END$$

-- 取得計費資訊
CREATE PROCEDURE proc_GetDataForBilling(IN p_record_id INT)
BEGIN
    SELECT
        r.record_id,
        r.license_plate,
        r.spot_id,
        r.start_time,
        r.rate,
        COALESCE(SUM(d.discount_amount), 0) AS total_discount,
        TIMESTAMPDIFF(MINUTE, r.start_time, NOW()) AS minutes_parked,
        GREATEST(0,
            CEIL(TIMESTAMPDIFF(MINUTE, r.start_time, NOW()) / 60.0) * r.rate
            - COALESCE(SUM(d.discount_amount), 0)
        ) AS estimated_fee
    FROM ParkingRecord r
    LEFT JOIN Discount d ON d.record_id = r.record_id
    WHERE r.record_id = p_record_id
    GROUP BY r.record_id;
END$$

-- 第4次寫入：繳費
CREATE PROCEDURE proc_PayParkingFee(
    IN p_record_id      INT,
    IN p_amount_received DECIMAL(10,2)
)
BEGIN
    DECLARE v_exists INT DEFAULT 0;
    SELECT COUNT(1) INTO v_exists FROM ParkingRecord
    WHERE record_id = p_record_id AND pay_time IS NULL AND end_time IS NULL;

    IF v_exists = 0 THEN
        SELECT 'RECORD_NOT_FOUND_OR_ALREADY_PAID' AS status_code;
    ELSE
        UPDATE ParkingRecord
        SET pay_time = NOW(),
            fee      = p_amount_received
        WHERE record_id = p_record_id;
        SELECT 'SUCCESS' AS status_code;
    END IF;
END$$

-- 出口閘門放行（歸檔 end_time，Trigger 自動釋放車位）
CREATE PROCEDURE proc_VehicleExitGate(IN p_plate VARCHAR(15))
BEGIN
    DECLARE v_paid INT DEFAULT 0;
    DECLARE v_record_id INT;

    SELECT record_id INTO v_record_id
    FROM ParkingRecord
    WHERE license_plate = p_plate AND end_time IS NULL
    ORDER BY start_time DESC LIMIT 1;

    SELECT COUNT(1) INTO v_paid
    FROM ParkingRecord
    WHERE record_id = v_record_id AND pay_time IS NOT NULL;

    IF v_paid = 0 THEN
        SELECT 'NOT_PAID' AS status_code;
    ELSE
        UPDATE ParkingRecord
        SET end_time = NOW()
        WHERE record_id = v_record_id;
        SELECT 'SUCCESS' AS status_code;
    END IF;
END$$

-- 反向尋車（Kiosk）
CREATE PROCEDURE proc_GetActiveVehicleSpot(IN p_plate VARCHAR(15))
BEGIN
    SELECT spot_id, floor, zone, status
    FROM ParkingSpot
    WHERE occupant = p_plate;
END$$

-- 查詢即時空車位
CREATE PROCEDURE proc_GetVacantSpot()
BEGIN
    SELECT spot_id, floor, zone
    FROM ParkingSpot
    WHERE status = 'vacant'
    ORDER BY zone, floor, spot_id;
END$$

-- 會員名下在場車輛
CREATE PROCEDURE proc_MemberVehicleParking(IN p_member_id VARCHAR(20))
BEGIN
    SELECT v.license_plate, ps.spot_id, ps.floor, ps.zone
    FROM Vehicle v
    JOIN ParkingSpot ps ON ps.occupant = v.license_plate
    WHERE v.member_id = p_member_id;
END$$

-- 取當前停車紀錄 ID
CREATE PROCEDURE proc_VehicleRecordNow(IN p_plate VARCHAR(15))
BEGIN
    SELECT record_id, start_time, spot_id
    FROM ParkingRecord
    WHERE license_plate = p_plate AND end_time IS NULL
    ORDER BY start_time DESC LIMIT 1;
END$$

-- 歷史紀錄查詢
CREATE PROCEDURE proc_GetParkingRecord(IN p_plate VARCHAR(15))
BEGIN
    SELECT
        r.record_id,
        r.license_plate,
        r.spot_id,
        r.start_time,
        r.pay_time,
        r.end_time,
        r.rate,
        r.fee,
        COALESCE(SUM(d.discount_amount), 0) AS total_discount
    FROM ParkingRecord r
    LEFT JOIN Discount d ON d.record_id = r.record_id
    WHERE r.license_plate = p_plate
      AND r.end_time IS NOT NULL
    GROUP BY r.record_id
    ORDER BY r.start_time DESC;
END$$

-- 管理員修改車位狀態
CREATE PROCEDURE proc_ManagementSpotStatus(
    IN p_spot_id VARCHAR(10),
    IN p_status  VARCHAR(15)
)
BEGIN
    UPDATE ParkingSpot SET status = p_status WHERE spot_id = p_spot_id;
    SELECT ROW_COUNT() AS affected, 'SUCCESS' AS status_code;
END$$

-- 建立會員
CREATE PROCEDURE proc_CreateMember(
    IN p_id    VARCHAR(20),
    IN p_name  VARCHAR(50),
    IN p_phone VARCHAR(20),
    IN p_email VARCHAR(100)
)
BEGIN
    DECLARE dup INT DEFAULT 0;
    SELECT COUNT(1) INTO dup FROM Member WHERE phone = p_phone;
    IF dup > 0 THEN
        SELECT 'PHONE_DUPLICATE' AS status_code;
    ELSE
        INSERT INTO Member (member_id, name, phone, email)
        VALUES (p_id, p_name, p_phone, p_email);
        SELECT 'SUCCESS' AS status_code;
    END IF;
END$$

DELIMITER ;

-- =============================================
-- 範例資料
-- =============================================
INSERT INTO Member VALUES
('M001', '王小明', '0912-345678', 'wang@example.com'),
('M002', '李大華', '0923-456789', 'lee@example.com'),
('M003', '陳美玲', '0934-567890', NULL);

INSERT INTO Vehicle VALUES
('ABC-1234', 'M001'),
('XYZ-5678', 'M001'),
('DEF-9012', 'M002'),
('GHI-3456', NULL);  -- 臨時客

INSERT INTO ParkingSpot (spot_id, floor, zone, status, occupant) VALUES
('A001','1F','A','occupied','ABC-1234'),
('A002','1F','A','vacant',   NULL),
('A003','1F','A','vacant',   NULL),
('A004','1F','A','reserved', NULL),
('B001','1F','B','occupied','DEF-9012'),
('B002','1F','B','vacant',   NULL),
('B003','1F','B','maintenance',NULL),
('B004','1F','B','vacant',   NULL),
('C001','B1','C','occupied','GHI-3456'),
('C002','B1','C','vacant',   NULL),
('C003','B1','C','vacant',   NULL),
('C004','B1','C','vacant',   NULL);

-- 停車紀錄範例
INSERT INTO ParkingRecord (license_plate, spot_id, start_time, pay_time, end_time, rate, fee) VALUES
('ABC-1234', 'A001', DATE_SUB(NOW(), INTERVAL 2 HOUR), NULL, NULL, 50.00, 0.00),
('DEF-9012', 'B001', DATE_SUB(NOW(), INTERVAL 1 HOUR), NULL, NULL, 50.00, 0.00),
('GHI-3456', 'C001', DATE_SUB(NOW(), INTERVAL 90 MINUTE), NULL, NULL, 50.00, 0.00),
-- 歷史紀錄
('XYZ-5678', 'A002', DATE_SUB(NOW(), INTERVAL 2 DAY), DATE_SUB(NOW(), INTERVAL 46 HOUR), DATE_SUB(NOW(), INTERVAL 46 HOUR), 50.00, 100.00),
('ABC-1234', 'A003', DATE_SUB(NOW(), INTERVAL 5 DAY), DATE_SUB(NOW(), INTERVAL 117 HOUR), DATE_SUB(NOW(), INTERVAL 117 HOUR), 50.00, 150.00);
