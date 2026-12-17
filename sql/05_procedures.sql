-- =============================================================================
-- P01/P02: controlled operations. MySQL 8.4 / InnoDB.
--
-- Both procedures are standalone transaction boundaries: call them with no
-- transaction already active. On failure each rolls back only its own work.
-- P01 signature:
--   sp_sell_tickets(IN p_visit_date DATE, IN p_session_id BIGINT UNSIGNED,
--     IN p_sales_channel VARCHAR(15), IN p_buyer_email VARCHAR(254),
--     IN p_items JSON)
-- p_items is a nonempty array of {"tariff_id": unsigned integer,
-- "quantity": positive unsigned integer}. Repeated tariff IDs are accepted
-- and aggregated; JSON numbers must be integer tokens (MySQL INTEGER or
-- UNSIGNED INTEGER), not strings/fractions. tariff_id is checked against the
-- full unsigned BIGINT range before casting; quantity is capped at 1,000,000.
-- Example:
--   CALL sp_sell_tickets('2027-01-15', NULL, 'ONLINE', 'a@example.test',
--     JSON_ARRAY(JSON_OBJECT('tariff_id',1,'quantity',2),
--                JSON_OBJECT('tariff_id',2,'quantity',1)));
-- It returns order_id, order_number and total_ticket_count after COMMIT.
-- For TOUR use its session_id; every item must have TOUR tariffs.
--
-- P02 signature:
--   sp_move_artwork(IN p_artwork_id BIGINT UNSIGNED,
--     IN p_to_location_id BIGINT UNSIGNED,
--     IN p_employee_id BIGINT UNSIGNED, IN p_reason VARCHAR(255))
-- First movement has NULL from_location_id. Only active REGISTRAR may register
-- movement, per the operational role policy; timestamp is New York local time.
-- =============================================================================
DELIMITER $$

CREATE PROCEDURE sp_sell_tickets(
    IN p_visit_date DATE,
    IN p_session_id BIGINT UNSIGNED,
    IN p_sales_channel VARCHAR(15),
    IN p_buyer_email VARCHAR(254),
    IN p_items JSON
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
    DECLARE v_now DATETIME(6);
    DECLARE v_order_id BIGINT UNSIGNED;
    DECLARE v_order_number VARCHAR(64);
    DECLARE v_count BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_total BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_kind VARCHAR(20);
    DECLARE v_session_date DATE;
    DECLARE v_session_status VARCHAR(20);
    DECLARE v_access_mode VARCHAR(20);
    DECLARE v_start TIME;
    DECLARE v_end TIME;
    DECLARE v_capacity INT UNSIGNED;
    DECLARE v_program_active BOOLEAN;
    DECLARE v_open BOOLEAN;
    DECLARE v_opens TIME;
    DECLARE v_closes TIME;
    DECLARE v_occupied BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_i INT UNSIGNED DEFAULT 0;
    DECLARE v_qty BIGINT UNSIGNED;
    DECLARE v_tariff_id BIGINT UNSIGNED;
    DECLARE v_tariff_text VARCHAR(32);
    DECLARE v_quantity_text VARCHAR(32);
    DECLARE v_tariff_kind VARCHAR(20);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE v_started BOOLEAN DEFAULT FALSE;
    DECLARE v_temp_owned BOOLEAN DEFAULT FALSE;
    DECLARE c_items CURSOR FOR
        SELECT tariff_id, quantity FROM tmp_sell_items ORDER BY tariff_id;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_started THEN ROLLBACK; END IF;
        IF v_temp_owned THEN DROP TEMPORARY TABLE tmp_sell_items; END IF;
        RESIGNAL;
    END;

    IF p_visit_date IS NULL OR p_sales_channel IS NULL
       OR p_sales_channel NOT IN ('ONLINE','BOX_OFFICE')
       OR (p_buyer_email IS NOT NULL AND
           (CHAR_LENGTH(TRIM(p_buyer_email)) = 0 OR p_buyer_email NOT LIKE '%_@_%._%')) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid sale input';
    END IF;
    SET v_now = CONVERT_TZ(UTC_TIMESTAMP(6), '+00:00', 'America/New_York');
    IF v_now IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'America/New_York time zone is unavailable';
    END IF;
    IF p_visit_date < DATE(v_now) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Visit date cannot be in the past in New York';
    END IF;
    IF p_items IS NULL OR JSON_TYPE(p_items) <> 'ARRAY'
       OR JSON_LENGTH(p_items) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Items must be a nonempty JSON array';
    END IF;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SET v_started = TRUE;
    CREATE TEMPORARY TABLE tmp_sell_items (
        tariff_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
        quantity BIGINT UNSIGNED NOT NULL
    ) ENGINE=InnoDB;
    SET v_temp_owned = TRUE;

    SET v_count = JSON_LENGTH(p_items);
    WHILE v_i < v_count DO
        IF JSON_TYPE(JSON_EXTRACT(p_items, CONCAT('$[',v_i,']'))) <> 'OBJECT'
           OR JSON_LENGTH(JSON_EXTRACT(p_items, CONCAT('$[',v_i,']'))) <> 2
           OR JSON_CONTAINS_PATH(JSON_EXTRACT(p_items, CONCAT('$[',v_i,']')),
                                 'all', '$.tariff_id', '$.quantity') <> 1
           OR JSON_TYPE(JSON_EXTRACT(p_items, CONCAT('$[',v_i,'].tariff_id'))) NOT IN ('INTEGER','UNSIGNED INTEGER')
           OR JSON_TYPE(JSON_EXTRACT(p_items, CONCAT('$[',v_i,'].quantity'))) NOT IN ('INTEGER','UNSIGNED INTEGER') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Each item must contain exactly integer tariff_id and quantity';
        END IF;
        SET v_tariff_text = JSON_UNQUOTE(JSON_EXTRACT(p_items, CONCAT('$[',v_i,'].tariff_id')));
        SET v_quantity_text = JSON_UNQUOTE(JSON_EXTRACT(p_items, CONCAT('$[',v_i,'].quantity')));
        IF v_tariff_text NOT REGEXP '^[0-9]+$'
           OR v_quantity_text NOT REGEXP '^[0-9]+$'
           OR CHAR_LENGTH(v_tariff_text) > 20
           OR (CHAR_LENGTH(v_tariff_text) = 20
               AND BINARY v_tariff_text > BINARY '18446744073709551615')
           OR CHAR_LENGTH(v_quantity_text) > 7
           OR (CHAR_LENGTH(v_quantity_text) = 7 AND BINARY v_quantity_text > BINARY '1000000') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'tariff_id and quantity must be unsigned integers';
        END IF;
        SET v_tariff_id = CAST(v_tariff_text AS UNSIGNED);
        SET v_qty = CAST(v_quantity_text AS UNSIGNED);
        IF v_tariff_id IS NULL OR v_tariff_id = 0 OR v_qty IS NULL OR v_qty = 0
           OR v_qty > 1000000 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'tariff_id and quantity must be positive in-range integers';
        END IF;
        INSERT INTO tmp_sell_items VALUES (v_tariff_id, v_qty)
        ON DUPLICATE KEY UPDATE quantity = quantity + VALUES(quantity);
        IF (SELECT quantity FROM tmp_sell_items WHERE tariff_id = v_tariff_id) > 1000000 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Aggregated tariff quantity exceeds limit';
        END IF;
        SET v_i = v_i + 1;
    END WHILE;
    SELECT COALESCE(SUM(quantity),0) INTO v_total FROM tmp_sell_items;
    IF v_total = 0 OR v_total > 1000000 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Package quantity must be positive and within limit';
    END IF;

    -- READ COMMITTED makes subsequent nonlocking reads see a transaction that
    -- committed while this call waited for the session mutex.

    -- Lock schedule row to serialize against schedule edits; verify open day.
    SELECT is_open, opens_at, closes_at INTO v_open, v_opens, v_closes
      FROM museum_schedule WHERE visit_date = p_visit_date FOR SHARE;
    IF v_open IS NULL OR v_open <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Museum is closed or schedule date is missing';
    END IF;

    IF p_session_id IS NULL THEN
        SET v_kind = 'ADMISSION';
    ELSE
        -- Mandatory first serialization point for TOUR; all seat reads follow it.
        SELECT s.visit_date, s.status, s.access_mode, s.starts_at, s.ends_at,
               s.capacity, tp.is_active
          INTO v_session_date, v_session_status, v_access_mode, v_start, v_end,
               v_capacity, v_program_active
          FROM tour_sessions s JOIN tour_programs tp ON tp.program_id=s.program_id
         WHERE s.session_id=p_session_id FOR UPDATE;
        IF v_session_date IS NULL OR v_session_date <> p_visit_date
           OR UPPER(v_session_status) <> 'SCHEDULED' OR v_program_active <> 1
           OR TIMESTAMP(p_visit_date,v_start) <= v_now THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Session is missing, inactive, not scheduled, or not in the future';
        END IF;
        IF UPPER(v_access_mode) = 'REGULAR'
           AND (v_start < v_opens OR v_end > v_closes) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'REGULAR session must fit museum opening hours';
        END IF;
        -- PRIVATE sessions need an open day but may be outside public hours.
        SET v_kind = 'TOUR';
        SELECT COUNT(*) INTO v_occupied FROM tickets
         WHERE session_id=p_session_id AND visit_date=p_visit_date
           AND status IN ('ISSUED','USED');
        IF v_occupied + v_total > v_capacity THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient session capacity';
        END IF;
    END IF;

    -- Lock each tariff in deterministic order. The trigger T01 remains the
    -- sole authority that copies the paid price into each ticket.
    OPEN c_items;
    tariff_loop: LOOP
        FETCH c_items INTO v_tariff_id, v_qty;
        IF v_done THEN LEAVE tariff_loop; END IF;
        SET v_done = FALSE;
        SET v_tariff_kind = NULL;
        SELECT ticket_kind INTO v_tariff_kind FROM ticket_tariffs
         WHERE tariff_id=v_tariff_id AND is_active=1
           AND valid_from <= DATE(v_now) AND (valid_to IS NULL OR valid_to >= DATE(v_now))
         FOR SHARE;
        IF v_tariff_kind IS NULL OR UPPER(v_tariff_kind) <> UPPER(v_kind) THEN
            CLOSE c_items;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Missing, inactive, expired, or incompatible tariff';
        END IF;
    END LOOP;
    CLOSE c_items;

    SET v_order_number = CONCAT('ORD-', UUID());
    INSERT INTO orders(order_number, created_at, sales_channel, buyer_email)
    VALUES (v_order_number, v_now, p_sales_channel, p_buyer_email);
    SET v_order_id = LAST_INSERT_ID();

    SET v_done = FALSE;
    OPEN c_items;
    ticket_loop: LOOP
        FETCH c_items INTO v_tariff_id, v_qty;
        IF v_done THEN LEAVE ticket_loop; END IF;
        SET v_i = 0;
        WHILE v_i < v_qty DO
            INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,
                                paid_price_usd,status,used_at,cancelled_at)
            VALUES (CONCAT('TKT-',UUID()),v_order_id,v_tariff_id,p_visit_date,p_session_id,
                    0,'ISSUED',NULL,NULL);
            SET v_i = v_i + 1;
        END WHILE;
    END LOOP;
    CLOSE c_items;
    COMMIT;
    SET v_started = FALSE;
    DROP TEMPORARY TABLE tmp_sell_items;
    SET v_temp_owned = FALSE;
    SELECT v_order_id AS order_id, v_order_number AS order_number,
           v_total AS total_ticket_count;
END$$

CREATE PROCEDURE sp_move_artwork(
    IN p_artwork_id BIGINT UNSIGNED,
    IN p_to_location_id BIGINT UNSIGNED,
    IN p_employee_id BIGINT UNSIGNED,
    IN p_reason VARCHAR(255)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
    DECLARE v_artwork BIGINT UNSIGNED;
    DECLARE v_previous BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_previous_time DATETIME(6);
    DECLARE v_to_type VARCHAR(20);
    DECLARE v_employee_active BOOLEAN;
    DECLARE v_role VARCHAR(20);
    DECLARE v_in_progress BIGINT DEFAULT 0;
    DECLARE v_show_conflict BIGINT DEFAULT 0;
    DECLARE v_now DATETIME(6);
    DECLARE v_started BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_artwork = NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_started THEN ROLLBACK; END IF;
        RESIGNAL;
    END;

    SET v_artwork = NULL;
    IF p_artwork_id IS NULL OR p_artwork_id=0 OR p_to_location_id IS NULL
       OR p_to_location_id=0 OR p_employee_id IS NULL OR p_employee_id=0
       OR p_reason IS NULL OR CHAR_LENGTH(TRIM(p_reason))=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid movement input';
    END IF;
    SET v_now = CONVERT_TZ(UTC_TIMESTAMP(6), '+00:00', 'America/New_York');
    IF v_now IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'America/New_York time zone is unavailable';
    END IF;
    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SET v_started = TRUE;
    SELECT artwork_id INTO v_artwork FROM artworks
     WHERE artwork_id=p_artwork_id FOR UPDATE;
    IF v_artwork IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Artwork does not exist';
    END IF;
    SELECT location_type INTO v_to_type FROM locations
     WHERE location_id=p_to_location_id FOR SHARE;
    IF v_to_type IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Destination location does not exist';
    END IF;
    SELECT is_active,job_role INTO v_employee_active,v_role FROM employees
     WHERE employee_id=p_employee_id FOR SHARE;
    IF v_employee_active IS NULL OR v_employee_active<>1 OR UPPER(v_role)<>'REGISTRAR' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Movement requires an active REGISTRAR';
    END IF;

    SELECT to_location_id,moved_at
      INTO v_previous,v_previous_time
      FROM artwork_movements WHERE artwork_id=p_artwork_id
     ORDER BY moved_at DESC,movement_id DESC LIMIT 1 FOR UPDATE;
    IF v_previous IS NOT NULL AND v_previous=p_to_location_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Artwork is already at destination';
    END IF;
    IF v_previous_time IS NOT NULL AND v_previous_time >= v_now THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'New movement time must strictly follow latest movement';
    END IF;

    SELECT COUNT(*) INTO v_in_progress FROM restoration_works
     WHERE artwork_id=p_artwork_id AND UPPER(status)='IN_PROGRESS';
    IF v_in_progress > 0 AND
       (v_previous IS NULL OR
        UPPER((SELECT location_type FROM locations WHERE location_id=v_previous)) <> 'WORKSHOP'
        OR UPPER(v_to_type) <> 'WORKSHOP') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'During IN_PROGRESS restoration movement must remain between WORKSHOP locations';
    END IF;

    SELECT COUNT(*) INTO v_show_conflict
      FROM exhibition_artworks ea
      JOIN exhibitions e ON e.exhibition_id=ea.exhibition_id
      WHERE ea.artwork_id=p_artwork_id AND ea.location_id=v_previous
        AND UPPER(e.status)='CONFIRMED' AND e.starts_on <= DATE(v_now) AND e.ends_on >= DATE(v_now);
    IF v_show_conflict > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot remove artwork from a hall during an active confirmed exhibition';
    END IF;

    INSERT INTO artwork_movements(artwork_id,from_location_id,to_location_id,moved_at,employee_id,reason)
    VALUES(p_artwork_id,v_previous,p_to_location_id,v_now,p_employee_id,TRIM(p_reason));
    COMMIT;
    SET v_started = FALSE;
END$$

-- Controlled DRAFT -> CONFIRMED transition. Invoke without an active caller
-- transaction. Direct DML on exhibition composition/dates/status is outside
-- this procedure's protection; production permissions must restrict it.
--   CALL sp_confirm_exhibition(123);
-- Failures use SQLSTATE 45000; rollback covers this call's own transaction.
CREATE PROCEDURE sp_confirm_exhibition(IN p_exhibition_id BIGINT UNSIGNED)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
    DECLARE v_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE v_start DATE;
    DECLARE v_end DATE;
    DECLARE v_art BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_last_art BIGINT UNSIGNED DEFAULT 0;
    DECLARE v_count BIGINT DEFAULT 0;
    DECLARE v_started BOOLEAN DEFAULT FALSE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_started THEN ROLLBACK; END IF;
        RESIGNAL;
    END;

    IF p_exhibition_id IS NULL OR p_exhibition_id=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid exhibition id';
    END IF;
    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SET v_started=TRUE;
    SELECT exhibition_id,status,starts_on,ends_on
      INTO v_id,v_status,v_start,v_end
      FROM exhibitions WHERE exhibition_id=p_exhibition_id FOR UPDATE;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Exhibition does not exist';
    END IF;
    IF UPPER(v_status)<>'DRAFT' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only DRAFT exhibitions can be confirmed';
    END IF;

    SELECT COUNT(*) INTO v_count FROM exhibition_locations WHERE exhibition_id=p_exhibition_id;
    IF v_count=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Exhibition requires at least one hall';
    END IF;
    SELECT COUNT(*) INTO v_count
      FROM exhibition_locations el JOIN locations l ON l.location_id=el.location_id
     WHERE el.exhibition_id=p_exhibition_id AND UPPER(l.location_type)<>'GALLERY';
    IF v_count>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Exhibition halls must all be GALLERY locations';
    END IF;
    SELECT COUNT(*) INTO v_count FROM exhibition_artworks WHERE exhibition_id=p_exhibition_id;
    IF v_count=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Exhibition requires at least one artwork';
    END IF;

    -- Lock all artwork mutex rows in ascending ID before reading cross-workflow
    -- conflicts. The exhibition row is the first (and only) exhibit mutex.
    SET v_last_art=0;
    artwork_lock_loop: LOOP
        SET v_art=NULL;
        SELECT MIN(artwork_id) INTO v_art FROM exhibition_artworks
         WHERE exhibition_id=p_exhibition_id AND artwork_id>v_last_art;
        IF v_art IS NULL THEN LEAVE artwork_lock_loop; END IF;
        SELECT artwork_id INTO v_last_art FROM artworks WHERE artwork_id=v_art FOR UPDATE;
    END LOOP;

    SELECT COUNT(*) INTO v_count
      FROM exhibition_artworks mine
      JOIN exhibition_artworks theirs ON theirs.artwork_id=mine.artwork_id
      JOIN exhibitions other ON other.exhibition_id=theirs.exhibition_id
     WHERE mine.exhibition_id=p_exhibition_id AND theirs.exhibition_id<>p_exhibition_id
       AND UPPER(other.status) IN ('CONFIRMED','COMPLETED')
       AND other.starts_on<=v_end AND other.ends_on>=v_start;
    IF v_count>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Artwork overlaps another confirmed or completed exhibition';
    END IF;
    SELECT COUNT(*) INTO v_count
      FROM exhibition_artworks ea JOIN restoration_works rw ON rw.artwork_id=ea.artwork_id
     WHERE ea.exhibition_id=p_exhibition_id AND UPPER(rw.status)='IN_PROGRESS'
       AND DATE(rw.started_at)<=v_end;
    IF v_count>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Artwork has an in-progress restoration overlapping exhibition';
    END IF;

    UPDATE exhibitions SET status='CONFIRMED' WHERE exhibition_id=p_exhibition_id;
    COMMIT;
    SET v_started=FALSE;
END$$

-- Controlled PLANNED -> IN_PROGRESS transition; started_at is New York local
-- time. IN_PROGRESS is open-ended until actually completed: planned_end is
-- not treated as an actual finish. Invoke without an active caller transaction.
--   CALL sp_start_restoration(456);
-- Failures use SQLSTATE 45000. Raw DML is outside this workflow's protection.
CREATE PROCEDURE sp_start_restoration(IN p_restoration_id BIGINT UNSIGNED)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
    DECLARE v_restoration BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_artwork BIGINT UNSIGNED;
    DECLARE v_status VARCHAR(20);
    DECLARE v_active BOOLEAN;
    DECLARE v_role VARCHAR(20);
    DECLARE v_now DATETIME(6);
    DECLARE v_count BIGINT DEFAULT 0;
    DECLARE v_started BOOLEAN DEFAULT FALSE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_started THEN ROLLBACK; END IF;
        RESIGNAL;
    END;

    IF p_restoration_id IS NULL OR p_restoration_id=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid restoration id';
    END IF;
    SET v_now=CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York');
    IF v_now IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='America/New_York time zone is unavailable';
    END IF;
    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SET v_started=TRUE;
    SELECT restoration_id,artwork_id,status INTO v_restoration,v_artwork,v_status
      FROM restoration_works WHERE restoration_id=p_restoration_id;
    IF v_restoration IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Restoration does not exist';
    END IF;
    -- This is the common mutex with confirmation and P02. Do not lock an
    -- exhibition row after artwork: confirmation holds its own exhibit row
    -- before waiting for artwork, and takes no other exhibit locks.
    SELECT artwork_id INTO v_artwork FROM artworks WHERE artwork_id=v_artwork FOR UPDATE;
    SELECT restoration_id,status INTO v_restoration,v_status
      FROM restoration_works WHERE restoration_id=p_restoration_id FOR UPDATE;
    IF UPPER(v_status)<>'PLANNED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only PLANNED restorations can be started';
    END IF;
    SELECT is_active,job_role INTO v_active,v_role FROM employees
     WHERE employee_id=(SELECT conservator_id FROM restoration_works
                         WHERE restoration_id=p_restoration_id) FOR SHARE;
    IF v_active IS NULL OR v_active<>1 OR UPPER(v_role)<>'CONSERVATOR' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Restoration requires an active CONSERVATOR';
    END IF;
    SELECT COUNT(*) INTO v_count FROM restoration_works
     WHERE artwork_id=v_artwork AND restoration_id<>p_restoration_id AND UPPER(status)='IN_PROGRESS';
    IF v_count>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Artwork already has an in-progress restoration';
    END IF;
    SELECT COUNT(*) INTO v_count
      FROM exhibition_artworks ea JOIN exhibitions e ON e.exhibition_id=ea.exhibition_id
     WHERE ea.artwork_id=v_artwork AND UPPER(e.status)='CONFIRMED'
       AND e.ends_on>=DATE(v_now);
    IF v_count>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Artwork has a future or active confirmed exhibition';
    END IF;
    UPDATE restoration_works
       SET status='IN_PROGRESS',started_at=v_now,finished_at=NULL
     WHERE restoration_id=p_restoration_id;
    COMMIT;
    SET v_started=FALSE;
END$$

-- TC13 controlled creation only. Call as a standalone transaction; raw
-- INSERT/UPDATE/rescheduling of tour_sessions is outside this API's protection.
--   CALL sp_schedule_tour_session(program_id,guide_id,visit_date,starts_at,
--     ends_at,language_code,access_mode,capacity);
-- Call separately, with no caller transaction; the procedure owns COMMIT/
-- ROLLBACK. Errors (all SQLSTATE 45000) are: 'Invalid tour session input',
-- 'America/New_York time zone is unavailable',
-- 'Tour session must start in the future in New York',
-- 'Guide must be an active GUIDE',
-- 'Museum is closed or schedule date is missing',
-- 'REGULAR session must fit museum opening hours',
-- 'Tour program does not exist or is inactive', and
-- 'Guide already has an overlapping session'.
-- Capacity must be positive. REGULAR sessions fit the museum's NY-local
-- opening hours; PRIVATE only needs an open day. CANCELLED rows do not reserve
-- GUIDE time. Creation only; reschedule/cancellation and protection from raw
-- DML are outside TC13; restrict direct DML in production permissions.
CREATE PROCEDURE sp_schedule_tour_session(
    IN p_program_id BIGINT UNSIGNED,
    IN p_guide_id BIGINT UNSIGNED,
    IN p_visit_date DATE,
    IN p_starts_at TIME,
    IN p_ends_at TIME,
    IN p_language_code VARCHAR(20),
    IN p_access_mode VARCHAR(20),
    IN p_capacity SMALLINT UNSIGNED
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
    DECLARE v_guide_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_role VARCHAR(20);
    DECLARE v_guide_active BOOLEAN;
    DECLARE v_program_active BOOLEAN;
    DECLARE v_open BOOLEAN;
    DECLARE v_opens TIME;
    DECLARE v_closes TIME;
    DECLARE v_conflicts BIGINT DEFAULT 0;
    DECLARE v_now DATETIME(6);
    DECLARE v_started BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_guide_id=NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_started THEN ROLLBACK; END IF;
        RESIGNAL;
    END;

    IF p_program_id IS NULL OR p_program_id=0 OR p_guide_id IS NULL OR p_guide_id=0
       OR p_visit_date IS NULL OR p_starts_at IS NULL OR p_ends_at IS NULL
       OR p_starts_at>=p_ends_at OR p_language_code IS NULL
       OR CHAR_LENGTH(TRIM(p_language_code))=0
       OR p_access_mode IS NULL OR UPPER(p_access_mode) NOT IN ('REGULAR','PRIVATE')
       OR p_capacity IS NULL OR p_capacity=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid tour session input';
    END IF;
    SET v_now=CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York');
    IF v_now IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='America/New_York time zone is unavailable';
    END IF;
    IF p_visit_date<DATE(v_now) OR TIMESTAMP(p_visit_date,p_starts_at)<=v_now THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Tour session must start in the future in New York';
    END IF;

    SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
    START TRANSACTION;
    SET v_started=TRUE;

    -- Common GUIDE mutex; take it before reading intervals. Under READ
    -- COMMITTED, a waiter sees the preceding creator's committed session.
    SET v_guide_id=NULL;
    SELECT employee_id,is_active,job_role
      INTO v_guide_id,v_guide_active,v_role
      FROM employees WHERE employee_id=p_guide_id FOR UPDATE;
    IF v_guide_id IS NULL OR v_guide_active<>1 OR UPPER(v_role)<>'GUIDE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Guide must be an active GUIDE';
    END IF;

    SELECT is_open,opens_at,closes_at INTO v_open,v_opens,v_closes
      FROM museum_schedule WHERE visit_date=p_visit_date FOR SHARE;
    IF v_open IS NULL OR v_open<>1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Museum is closed or schedule date is missing';
    END IF;
    IF UPPER(p_access_mode)='REGULAR' AND
       (p_starts_at<v_opens OR p_ends_at>v_closes) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='REGULAR session must fit museum opening hours';
    END IF;

    SET v_program_active=NULL;
    SELECT is_active INTO v_program_active FROM tour_programs
     WHERE program_id=p_program_id FOR SHARE;
    IF v_program_active IS NULL OR v_program_active<>1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Tour program does not exist or is inactive';
    END IF;

    SELECT COUNT(*) INTO v_conflicts FROM tour_sessions
     WHERE guide_id=p_guide_id AND visit_date=p_visit_date
       AND status<>'CANCELLED'
       AND starts_at<p_ends_at AND ends_at>p_starts_at;
    IF v_conflicts>0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Guide already has an overlapping session';
    END IF;

    INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,
                              language_code,access_mode,capacity,status)
    VALUES(p_program_id,p_guide_id,p_visit_date,p_starts_at,p_ends_at,
           TRIM(p_language_code),UPPER(p_access_mode),p_capacity,'SCHEDULED');
    COMMIT;
    SET v_started=FALSE;
END$$

DELIMITER ;
