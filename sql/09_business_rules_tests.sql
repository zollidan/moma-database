-- =============================================================================
-- 09_business_rules_tests.sql
-- FOCUSED TESTS ONLY. Run exactly once on a freshly created, disposable MySQL
-- 8.4 server/database after installing 01,06,03,04,05,02, then 07 is optional.
-- NEVER run on moma-mysql, any shared/live database, or with mysql --force.
-- Required disposable schema/user: moma_audit; MYSQL_USER-style account with
-- CREATE ROUTINE and DML rights on this schema. All fixtures/DML are enclosed
-- in one transaction and ROLLBACK; helper routines are dropped at the end.
-- Run the mysql client in batch mode. Unexpected SQL/environment failures
-- SIGNAL and must stop the client nonzero.
-- =============================================================================
USE moma_audit;

DELIMITER $$
DROP PROCEDURE IF EXISTS audit09_guard$$
CREATE PROCEDURE audit09_guard()
BEGIN
  DECLARE v_tables INT;
  DECLARE v_missing INT;
  SELECT COUNT(*) INTO v_tables
    FROM information_schema.tables
    WHERE table_schema=DATABASE() AND table_type='BASE TABLE';
  SELECT COUNT(*) INTO v_missing
    FROM information_schema.tables
    WHERE table_schema=DATABASE() AND table_name IN
      ('artworks','employees','exhibitions','exhibition_locations','exhibition_artworks',
       'locations','museum_schedule','tour_sessions','orders','tickets','ticket_tariffs',
       'restoration_works','condition_reports','artwork_movements','departments',
       'classifications','artists','artwork_artists','tour_programs');
  IF DATABASE()<>'moma_audit' OR v_tables<>19 OR v_missing<>19
     OR (SELECT COUNT(*) FROM artworks)<7
     OR (SELECT COUNT(*) FROM tickets)<7
     OR (SELECT COUNT(*) FROM tour_sessions)<7
     OR (SELECT COUNT(*) FROM employees)<7
     OR (SELECT COUNT(*) FROM ticket_tariffs)<7
     OR (SELECT COUNT(*) FROM v_tour_availability)<7
     OR (SELECT COUNT(*) FROM v_artwork_latest_condition)<7
     OR (SELECT COUNT(*) FROM v_artwork_current_location)<7
     OR (SELECT COUNT(*) FROM information_schema.routines
          WHERE routine_schema=DATABASE() AND routine_name IN
            ('sp_sell_tickets','sp_move_artwork','sp_confirm_exhibition',
             'sp_start_restoration','sp_schedule_tour_session'))<>5
     OR (SELECT COUNT(*) FROM information_schema.triggers
          WHERE trigger_schema=DATABASE() AND trigger_name IN
            ('trg_tickets_before_insert','trg_tickets_before_update'))<>2 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT='09 guard failed: expected seeded moma_audit schema with views, triggers, and procedures';
  END IF;
  SELECT 'GUARD PASS: schema=moma_audit, seeded 19 base tables, expected routines/triggers/views present' AS actual;
END$$

DROP PROCEDURE IF EXISTS audit09_expect_error$$
CREATE PROCEDURE audit09_expect_error(
  IN p_id VARCHAR(12), IN p_br VARCHAR(12), IN p_expected_errno INT,
  IN p_expected_state CHAR(5), IN p_sql LONGTEXT
)
BEGIN
  DECLARE v_errno INT DEFAULT NULL;
  DECLARE v_state CHAR(5) DEFAULT NULL;
  DECLARE v_message TEXT DEFAULT NULL;
  SET @audit09_sql=p_sql;
  BEGIN
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
      GET DIAGNOSTICS CONDITION 1 v_state=RETURNED_SQLSTATE,
        v_errno=MYSQL_ERRNO,v_message=MESSAGE_TEXT;
    END;
    PREPARE audit09_stmt FROM @audit09_sql;
    EXECUTE audit09_stmt;
    DEALLOCATE PREPARE audit09_stmt;
  END;
  IF v_errno IS NULL THEN
    SELECT CONCAT('FAIL ',p_id,' ',p_br,': expected SQLSTATE ',p_expected_state,
                  ' errno ',p_expected_errno,'; statement succeeded') AS actual;
  ELSEIF v_errno<>p_expected_errno OR v_state<>p_expected_state THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT='09 environment/test failure: expected SQL error did not match';
  ELSE
    SELECT CONCAT(p_id,' PASS constraint probe: observed SQLSTATE ',v_state,
                  ' errno ',v_errno,' message=',v_message) AS actual;
  END IF;
END$$

DROP PROCEDURE IF EXISTS audit09_run$$
CREATE PROCEDURE audit09_run()
BEGIN
  DECLARE v_base_orders BIGINT;
  DECLARE v_base_tickets BIGINT;
  DECLARE v_base_schedule BIGINT;
  DECLARE v_base_sessions BIGINT;
  DECLARE v_base_artworks BIGINT;
  DECLARE v_base_exhibitions BIGINT;
  DECLARE v_base_exhibition_locations BIGINT;
  DECLARE v_base_exhibition_artworks BIGINT;
  DECLARE v_base_locations BIGINT;
  DECLARE v_base_restorations BIGINT;
  DECLARE v_base_reports BIGINT;
  DECLARE v_base_movements BIGINT;
  DECLARE v_base_tariffs BIGINT;
  DECLARE v_order BIGINT UNSIGNED;
  DECLARE v_session BIGINT UNSIGNED;
  DECLARE v_session2 BIGINT UNSIGNED;
  DECLARE v_session3 BIGINT UNSIGNED;
  DECLARE v_day DATE;
  DECLARE v_day2 DATE;
  DECLARE v_actual_exh_start DATE;
  DECLARE v_actual_exh_end DATE;
  DECLARE v_exh1 BIGINT UNSIGNED;
  DECLARE v_exh2 BIGINT UNSIGNED;
  DECLARE v_art BIGINT UNSIGNED;
  DECLARE v_loc BIGINT UNSIGNED;
  DECLARE v_rest BIGINT UNSIGNED;
  DECLARE v_report BIGINT UNSIGNED;
  DECLARE v_latest_report BIGINT UNSIGNED;
  DECLARE v_guide BIGINT UNSIGNED;
  DECLARE v_guide2 BIGINT UNSIGNED;
  DECLARE v_non_guide BIGINT UNSIGNED;
  DECLARE v_now DATETIME(6);
  DECLARE v_count BIGINT;
  DECLARE v_total BIGINT;
  DECLARE v_ok BIGINT;
  DECLARE v_base_day DATE;

  SELECT COUNT(*) INTO v_base_orders FROM orders;
  SELECT COUNT(*) INTO v_base_tickets FROM tickets;
  SELECT COUNT(*) INTO v_base_schedule FROM museum_schedule;
  SELECT COUNT(*) INTO v_base_sessions FROM tour_sessions;
  SELECT COUNT(*) INTO v_base_artworks FROM artworks;
  SELECT COUNT(*) INTO v_base_exhibitions FROM exhibitions;
  SELECT COUNT(*) INTO v_base_exhibition_locations FROM exhibition_locations;
  SELECT COUNT(*) INTO v_base_exhibition_artworks FROM exhibition_artworks;
  SELECT COUNT(*) INTO v_base_locations FROM locations;
  SELECT COUNT(*) INTO v_base_restorations FROM restoration_works;
  SELECT COUNT(*) INTO v_base_reports FROM condition_reports;
  SELECT COUNT(*) INTO v_base_movements FROM artwork_movements;
  SELECT COUNT(*) INTO v_base_tariffs FROM ticket_tariffs;

  SET v_now=CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York');
  SET v_base_day=DATE(v_now);
  IF v_base_day IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 environment failure: NY timezone tables unavailable';
  END IF;
  SET v_day=v_base_day+INTERVAL 30 DAY;
  SET v_day2=v_base_day+INTERVAL 31 DAY;
  SELECT employee_id INTO v_guide FROM employees
    WHERE job_role='GUIDE' AND is_active=1 ORDER BY employee_id LIMIT 1;
  SELECT employee_id INTO v_guide2 FROM employees
    WHERE job_role='GUIDE' AND is_active=1 AND employee_id<>v_guide
    ORDER BY employee_id LIMIT 1;
  SELECT employee_id INTO v_non_guide FROM employees
    WHERE job_role<>'GUIDE' AND is_active=1 ORDER BY employee_id LIMIT 1;
  IF v_guide IS NULL OR v_guide2 IS NULL OR v_non_guide IS NULL OR v_now IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 environment failure: seeded active role fixtures/time unavailable';
  END IF;

  START TRANSACTION;

  -- A. Direct issue bypasses P01 capacity serialization/check.
  INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note)
    VALUES(v_day,1,'10:00:00','18:00:00','09-A disposable fixture');
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_guide,v_day,'10:00:00','11:00:00','en','REGULAR',1,'SCHEDULED');
  SET v_session=LAST_INSERT_ID();
  INSERT INTO orders(order_number,created_at,sales_channel)
    VALUES(CONCAT('09-A-ORDER-',UUID()),v_now,'ONLINE');
  SET v_order=LAST_INSERT_ID();
  INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status)
    VALUES(CONCAT('09-A-T1-',UUID()),v_order,5,v_day,v_session,12,'ISSUED'),
          (CONCAT('09-A-T2-',UUID()),v_order,5,v_day,v_session,12,'ISSUED');
  SELECT COUNT(*) INTO v_count FROM tickets WHERE session_id=v_session AND status IN ('ISSUED','USED');
  SELECT occupied_count INTO v_total FROM v_tour_availability WHERE session_id=v_session;
  IF NOT (v_count <=> 2) OR NOT (v_total <=> 2)
     OR NOT ((SELECT capacity FROM tour_sessions WHERE session_id=v_session) <=> 1)
     OR NOT ((SELECT status FROM tour_sessions WHERE session_id=v_session) <=> 'SCHEDULED')
     OR (SELECT COUNT(*) FROM tickets WHERE session_id=v_session AND status='ISSUED')<>2 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-A: expected capacity 1 and two persisted ISSUED tickets';
  END IF;
  SELECT CONCAT('FAIL P09-A BR-15: capacity=1, direct ISSUED TOUR tickets=',v_count,
                ', view occupied_count=',v_total,
                ', persisted in transaction=YES') AS actual;

  -- B1. Cancel a scheduled session after issuing a ticket; ticket remains.
  INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note)
    VALUES(v_day2,1,'10:00:00','18:00:00','09-B1 disposable fixture');
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_guide2,v_day2,'10:00:00','11:00:00','en','REGULAR',2,'SCHEDULED');
  SET v_session2=LAST_INSERT_ID();
  INSERT INTO orders(order_number,created_at,sales_channel)
    VALUES(CONCAT('09-B1-ORDER-',UUID()),v_now,'ONLINE');
  SET v_order=LAST_INSERT_ID();
  INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status)
    VALUES(CONCAT('09-B1-T-',UUID()),v_order,5,v_day2,v_session2,12,'ISSUED');
  UPDATE tour_sessions SET status='CANCELLED' WHERE session_id=v_session2;
  SELECT CONCAT('FAIL P09-B1 BR-16: status=',status,', attached tickets=',
                (SELECT COUNT(*) FROM tickets WHERE session_id=v_session2),
                ', persisted in transaction=YES') AS actual
    FROM tour_sessions WHERE session_id=v_session2;

  -- B2. Close an open schedule day after a ticket exists; ticket remains.
  UPDATE museum_schedule SET is_open=0,opens_at=NULL,closes_at=NULL WHERE visit_date=v_day;
  SELECT CONCAT('FAIL P09-B2 BR-24: is_open=',is_open,', tickets on date=',
                (SELECT COUNT(*) FROM tickets WHERE visit_date=v_day),
                ', session rows=',(SELECT COUNT(*) FROM tour_sessions WHERE visit_date=v_day),
                ', persisted in transaction=YES') AS actual
    FROM museum_schedule WHERE visit_date=v_day;
  -- Restore the fixture to open for the independent mixed-order probe below.
  UPDATE museum_schedule SET is_open=1,opens_at='10:00:00',closes_at='18:00:00'
    WHERE visit_date=v_day;

  -- C. A raw order may mix ADMISSION and TOUR tickets.
  INSERT INTO orders(order_number,created_at,sales_channel)
    VALUES(CONCAT('09-C-MIX-',UUID()),v_now,'ONLINE');
  SET v_order=LAST_INSERT_ID();
  INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status)
    VALUES(CONCAT('09-C-ADM-',UUID()),v_order,1,v_day,NULL,30,'ISSUED'),
          (CONCAT('09-C-TOUR-',UUID()),v_order,5,v_day,v_session,12,'ISSUED');
  SELECT CONCAT('FAIL P09-C BR-17/order composition: distinct tariff kinds=',
                (SELECT COUNT(DISTINCT tt.ticket_kind) FROM tickets t JOIN ticket_tariffs tt USING(tariff_id)
                   WHERE t.order_id=v_order),
                ', tickets=',(SELECT COUNT(*) FROM tickets WHERE order_id=v_order),
                ', persisted in transaction=YES') AS actual;

  -- D1. Raw UPDATE creates overlapping sessions for the same GUIDE.
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_guide,v_day2,'12:00:00','13:00:00','en','REGULAR',3,'SCHEDULED');
  SET v_session2=LAST_INSERT_ID();
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_guide2,v_day2,'13:00:00','14:00:00','en','REGULAR',3,'SCHEDULED');
  SET v_session3=LAST_INSERT_ID();
  UPDATE tour_sessions SET guide_id=v_guide,starts_at='12:30:00',ends_at='13:30:00'
    WHERE session_id=v_session3;
  SET v_ok=ROW_COUNT();
  SELECT COUNT(*) INTO v_count FROM tour_sessions
    WHERE guide_id=v_guide AND visit_date=v_day2 AND status<>'CANCELLED'
      AND starts_at<'13:00:00' AND ends_at>'12:30:00';
  IF NOT (v_ok <=> 1) OR NOT (v_count <=> 2)
     OR NOT ((SELECT guide_id FROM tour_sessions WHERE session_id=v_session2) <=> v_guide)
     OR NOT ((SELECT guide_id FROM tour_sessions WHERE session_id=v_session3) <=> v_guide)
     OR NOT ((SELECT starts_at FROM tour_sessions WHERE session_id=v_session3) <=> CAST('12:30:00' AS TIME))
     OR NOT ((SELECT ends_at FROM tour_sessions WHERE session_id=v_session3) <=> CAST('13:30:00' AS TIME)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-D1: raw overlapping UPDATE did not persist expected rows';
  END IF;
  SELECT CONCAT('FAIL P09-D1 BR-13/14: overlapping non-cancelled sessions for guide=',
                v_guide,', rows=',v_count,', persisted in transaction=YES') AS actual;

  -- D2. Raw INSERT creates another overlapping session for the same GUIDE.
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_guide,v_day2,'12:45:00','13:15:00','en','REGULAR',3,'SCHEDULED');
  SET v_session=LAST_INSERT_ID();
  SELECT COUNT(*) INTO v_count FROM tour_sessions
    WHERE guide_id=v_guide AND visit_date=v_day2 AND status<>'CANCELLED'
      AND starts_at<'13:15:00' AND ends_at>'12:45:00';
  IF NOT (v_count <=> 3)
     OR NOT ((SELECT status FROM tour_sessions WHERE session_id=v_session) <=> 'SCHEDULED')
     OR NOT ((SELECT guide_id FROM tour_sessions WHERE session_id=v_session) <=> v_guide) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-D2: raw overlapping INSERT did not persist expected rows';
  END IF;
  SELECT CONCAT('FAIL P09-D2 BR-14: overlapping raw INSERT accepted; guide=',
                v_guide,', overlapping rows=',v_count,', persisted in transaction=YES') AS actual;

  -- D3. Raw INSERT accepts an employee with a non-GUIDE role.
  INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                            access_mode,capacity,status)
    VALUES(1,v_non_guide,v_day2,'15:00:00','16:00:00','en','REGULAR',3,'SCHEDULED');
  SELECT CONCAT('FAIL P09-D3 BR-13: assigned employee role=',
                (SELECT job_role FROM employees WHERE employee_id=v_non_guide),
                ', accepted session id=',LAST_INSERT_ID(),', persisted in transaction=YES') AS actual;

  -- E. Create two overlapping events for one artwork and raw-confirm both.
  INSERT INTO artworks(accession_number,title,department_id,classification_id,source_kind)
    VALUES('EDU-09-E-ART','09-E overlap artwork',1,1,'SYNTHETIC');
  SET v_art=LAST_INSERT_ID();
  INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id)
    VALUES('09-E event one',v_base_day,v_base_day+INTERVAL 2 DAY,'DRAFT',2);
  SET v_exh1=LAST_INSERT_ID();
  INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id)
    VALUES('09-E event two',v_base_day+INTERVAL 1 DAY,v_base_day+INTERVAL 3 DAY,'DRAFT',2);
  SET v_exh2=LAST_INSERT_ID();
  INSERT INTO exhibition_locations(exhibition_id,location_id)
    VALUES(v_exh1,1),(v_exh2,1);
  INSERT INTO exhibition_artworks(exhibition_id,artwork_id,location_id)
    VALUES(v_exh1,v_art,1),(v_exh2,v_art,1);
  UPDATE exhibitions SET status='CONFIRMED' WHERE exhibition_id IN (v_exh1,v_exh2);
  SET v_ok=ROW_COUNT();
  SELECT COUNT(*) INTO v_count
    FROM exhibitions e JOIN exhibition_artworks ea USING(exhibition_id)
    WHERE ea.artwork_id=v_art AND e.status='CONFIRMED'
      AND e.starts_on<=v_base_day+INTERVAL 1 DAY
      AND e.ends_on>=v_base_day+INTERVAL 1 DAY;
  IF NOT (v_ok <=> 2) OR NOT (v_count <=> 2)
     OR NOT ((SELECT status FROM exhibitions WHERE exhibition_id=v_exh1) <=> 'CONFIRMED')
     OR NOT ((SELECT status FROM exhibitions WHERE exhibition_id=v_exh2) <=> 'CONFIRMED')
     OR NOT ((SELECT starts_on FROM exhibitions WHERE exhibition_id=v_exh1) <=> v_base_day)
     OR NOT ((SELECT starts_on FROM exhibitions WHERE exhibition_id=v_exh2) <=> v_base_day+INTERVAL 1 DAY) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-E1: overlapping confirmed event fixtures not persisted';
  END IF;
  SELECT CONCAT('FAIL P09-E1 BR-09/12: overlapping confirmed events=',
                v_count,', overlap date=',v_base_day+INTERVAL 1 DAY,
                ', persisted in transaction=YES') AS actual;

  -- E2. Raw start of restoration during confirmed event; timestamps satisfy CHECK.
  INSERT INTO restoration_works(artwork_id,conservator_id,work_type,description,
                               planned_start,planned_end,status)
    VALUES(v_art,5,'09-E work one','audit probe',v_base_day,v_base_day+INTERVAL 1 DAY,'PLANNED');
  SET v_rest=LAST_INSERT_ID();
  UPDATE restoration_works SET status='IN_PROGRESS',started_at=v_now WHERE restoration_id=v_rest;
  SET v_ok=ROW_COUNT();
  SELECT COUNT(*) INTO v_count FROM exhibitions e
    JOIN exhibition_artworks ea USING(exhibition_id)
    WHERE ea.artwork_id=v_art AND e.status='CONFIRMED'
      AND e.starts_on<=DATE(v_now) AND e.ends_on>=DATE(v_now);
  SELECT MIN(e.starts_on),MAX(e.ends_on) INTO v_actual_exh_start,v_actual_exh_end
    FROM exhibitions e JOIN exhibition_artworks ea USING(exhibition_id)
    WHERE ea.artwork_id=v_art AND e.status='CONFIRMED'
      AND e.starts_on<=DATE(v_now) AND e.ends_on>=DATE(v_now);
  IF NOT (v_ok <=> 1) OR NOT (v_count <=> 1)
     OR v_actual_exh_start IS NULL OR v_actual_exh_end IS NULL
     OR DATE(v_now)<v_actual_exh_start OR DATE(v_now)>v_actual_exh_end
     OR NOT ((SELECT status FROM restoration_works WHERE restoration_id=v_rest) <=> 'IN_PROGRESS')
     OR NOT ((SELECT started_at IS NOT NULL AND finished_at IS NULL
                FROM restoration_works WHERE restoration_id=v_rest) <=> 1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-E2: restoration did not start during current confirmed event';
  END IF;
  SELECT CONCAT('FAIL P09-E2 BR-29: restoration status=',
                (SELECT status FROM restoration_works WHERE restoration_id=v_rest),
                ', started_at=',(SELECT started_at FROM restoration_works WHERE restoration_id=v_rest),
                ', actual exhibition interval=',v_actual_exh_start,'..',v_actual_exh_end,
                ', restoration actual start date=',DATE(v_now),
                ', active confirmed overlapping events=',v_count,
                ', persisted in transaction=YES') AS actual;

  -- E3. A second active restoration for the same artwork is accepted.
  INSERT INTO restoration_works(artwork_id,conservator_id,work_type,description,
                               planned_start,planned_end,status,started_at)
    VALUES(v_art,5,'09-E work two','audit probe',v_base_day,v_base_day+INTERVAL 1 DAY,
           'IN_PROGRESS',v_now);
  SET v_rest=LAST_INSERT_ID();
  SELECT COUNT(*) INTO v_count FROM restoration_works
    WHERE artwork_id=v_art AND status='IN_PROGRESS';
  IF NOT (v_count <=> 2)
     OR NOT ((SELECT status FROM restoration_works WHERE artwork_id=v_art
                ORDER BY restoration_id DESC LIMIT 1) <=> 'IN_PROGRESS')
     OR NOT ((SELECT started_at IS NOT NULL AND finished_at IS NULL
                FROM restoration_works WHERE restoration_id=v_rest) <=> 1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-E3: second active restoration not persisted';
  END IF;
  SELECT CONCAT('FAIL P09-E3 BR-34: active restorations=',
                v_count,', second restoration id=',v_rest,', persisted in transaction=YES') AS actual;

  -- F. A non-gallery can be assigned as an exhibition hall; a used gallery's
  -- location_type can also be changed directly.
  INSERT INTO locations(code,name,location_type) VALUES('09-F-STORAGE','09-F storage','STORAGE');
  SET v_loc=LAST_INSERT_ID();
  INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id)
    VALUES('09-F non-gallery event',v_day,v_day,'DRAFT',2);
  SET v_exh2=LAST_INSERT_ID();
  INSERT INTO exhibition_locations(exhibition_id,location_id) VALUES(v_exh2,v_loc);
  UPDATE locations SET location_type='STORAGE' WHERE location_id=1;
  SELECT CONCAT('FAIL P09-F BR-11: assigned hall type=',
                (SELECT location_type FROM locations WHERE location_id=v_loc),
                '; used gallery type after direct UPDATE=',
                (SELECT location_type FROM locations WHERE location_id=1),
                ', persisted in transaction=YES') AS actual;

  -- G. An active non-CONSERVATOR may directly author an inspection.
  INSERT INTO condition_reports(artwork_id,inspector_id,inspected_at,condition_grade,findings)
    VALUES(v_art,v_non_guide,v_now,'GOOD','09-G direct inspection probe');
  SELECT CONCAT('FAIL P09-G BR-27: accepted inspector role=',
                (SELECT job_role FROM employees WHERE employee_id=v_non_guide),
                ', report_id=',LAST_INSERT_ID(),', persisted in transaction=YES') AS actual;

  -- I. Equal inspected_at tie deterministically resolves to highest report_id.
  INSERT INTO condition_reports(artwork_id,inspector_id,inspected_at,condition_grade,findings)
    VALUES(v_art,5,v_now,'FAIR','09-I tie first');
  SET v_report=LAST_INSERT_ID();
  INSERT INTO condition_reports(artwork_id,inspector_id,inspected_at,condition_grade,findings)
    VALUES(v_art,5,v_now,'POOR','09-I tie second');
  SET v_latest_report=LAST_INSERT_ID();
  SELECT COUNT(*) INTO v_count FROM condition_reports
    WHERE artwork_id=v_art AND inspected_at=v_now AND findings LIKE '09-I tie %';
  IF NOT (v_count <=> 2)
     OR NOT ((SELECT report_id FROM v_artwork_latest_condition WHERE artwork_id=v_art) <=> v_latest_report)
     OR NOT ((SELECT inspected_at FROM v_artwork_latest_condition WHERE artwork_id=v_art) <=> v_now)
     OR NOT ((SELECT condition_grade FROM v_artwork_latest_condition WHERE artwork_id=v_art) <=> 'POOR') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-I: equal-timestamp tie rows or latest view result missing';
  END IF;
  SELECT CONCAT('P09-I PASS BR-25 view tie: equal inspected_at=',v_now,
                ', selected report_id=',report_id,
                ', expected greatest report_id=',v_latest_report,
                ', grade=',condition_grade) AS actual
    FROM v_artwork_latest_condition WHERE artwork_id=v_art;

  -- H. Additional direct, isolated negative constraint/trigger probes.
  CALL audit09_expect_error('P09-H1','BR-NN',1048,'23000',
    CONCAT('INSERT INTO orders(order_number,created_at,sales_channel) VALUES(NULL,NOW(6),''ONLINE'')'));
  CALL audit09_expect_error('P09-H2','BR-31',1644,'45000',
    CONCAT('INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status) VALUES(',
      QUOTE(CONCAT('09-H-KIND-',UUID())),',',v_order,',1,',QUOTE(v_day),',',v_session,',30,''ISSUED'')'));
  CALL audit09_expect_error('P09-H3','BR-31',1644,'45000',
    CONCAT('INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status) VALUES(',
      QUOTE(CONCAT('09-H-NULL-SESSION-',UUID())),',',v_order,',5,',QUOTE(v_day),',NULL,12,''ISSUED'')'));
  CALL audit09_expect_error('P09-H4','BR-NN',1048,'23000',
    CONCAT('INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status) VALUES(NULL,',
      v_order,',1,',QUOTE(v_day),',NULL,30,''ISSUED'')'));
  IF NOT ((SELECT (is_active=0 OR valid_to IS NOT NULL AND valid_to<DATE(v_now))
             FROM ticket_tariffs WHERE tariff_id=4) <=> 1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 fixture/assertion failure P09-H5: seed tariff 4 is not inactive/expired';
  END IF;
  SELECT CONCAT('P09-H5 context: seed tariff_id=4 active=',
                (SELECT is_active FROM ticket_tariffs WHERE tariff_id=4),
                ', valid_to=',(SELECT valid_to FROM ticket_tariffs WHERE tariff_id=4),
                ', order_date=',DATE(v_now),
                '; expected trigger message=Ticket tariff is inactive or not valid on order date') AS actual;
  CALL audit09_expect_error('P09-H5','BR-32',1644,'45000',
    CONCAT('INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status) VALUES(',
      QUOTE(CONCAT('09-H-EXP-',UUID())),',',v_order,',4,',QUOTE(v_day),',NULL,30,''ISSUED'')'));
  CALL audit09_expect_error('P09-H6','BR-18',1062,'23000',
    CONCAT('INSERT INTO orders(order_number,created_at,sales_channel) SELECT order_number,NOW(6),''ONLINE'' FROM orders WHERE order_id=',
      (SELECT MIN(order_id) FROM orders)));
  CALL audit09_expect_error('P09-H7','BR-18',1062,'23000',
    CONCAT('INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status) ',
      'SELECT ticket_number,',v_order,',1,',QUOTE(v_day),',NULL,30,''ISSUED'' FROM tickets ORDER BY ticket_id LIMIT 1'));
  CALL audit09_expect_error('P09-H8','BR-19',3819,'HY000',
    'UPDATE ticket_tariffs SET price_usd=-1 WHERE tariff_id=1');
  CALL audit09_expect_error('P09-H9','BR-24',3819,'HY000',
    CONCAT('INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note) VALUES(',
      QUOTE(v_base_day+INTERVAL 40 DAY),',1,''10:00:00'',''24:00:00'',''P09-H8'')'));
  CALL audit09_expect_error('P09-H10','BR-28/30',3819,'HY000',
    CONCAT('INSERT INTO restoration_works(artwork_id,conservator_id,work_type,description,planned_start,planned_end,status) VALUES(',
      v_art,',5,''09-H-completed'',''audit probe'',',QUOTE(v_day),',',QUOTE(v_day),
      ',''COMPLETED'')'));
  ROLLBACK;

  -- Verify rollback restored all base-table counts touched by this script.
  SELECT COUNT(*) INTO v_total FROM orders;
  SELECT COUNT(*) INTO v_ok FROM tickets;
  IF v_total<>v_base_orders OR v_ok<>v_base_tickets
     OR (SELECT COUNT(*) FROM museum_schedule)<>v_base_schedule
     OR (SELECT COUNT(*) FROM tour_sessions)<>v_base_sessions
     OR (SELECT COUNT(*) FROM artworks)<>v_base_artworks
     OR (SELECT COUNT(*) FROM exhibitions)<>v_base_exhibitions
     OR (SELECT COUNT(*) FROM exhibition_locations)<>v_base_exhibition_locations
     OR (SELECT COUNT(*) FROM exhibition_artworks)<>v_base_exhibition_artworks
     OR (SELECT COUNT(*) FROM locations)<>v_base_locations
     OR (SELECT COUNT(*) FROM restoration_works)<>v_base_restorations
     OR (SELECT COUNT(*) FROM condition_reports)<>v_base_reports
     OR (SELECT COUNT(*) FROM artwork_movements)<>v_base_movements
     OR (SELECT COUNT(*) FROM ticket_tariffs)<>v_base_tariffs THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='09 cleanup failure: baseline counts differ after rollback';
  END IF;
  SELECT CONCAT('CLEANUP PASS: orders ',v_total,'/',v_base_orders,
                ', tickets ',v_ok,'/',v_base_tickets,
                ', schedule ',(SELECT COUNT(*) FROM museum_schedule),'/',v_base_schedule,
                ', sessions ',(SELECT COUNT(*) FROM tour_sessions),'/',v_base_sessions,
                ', artworks ',(SELECT COUNT(*) FROM artworks),'/',v_base_artworks,
                ', exhibitions ',(SELECT COUNT(*) FROM exhibitions),'/',v_base_exhibitions,
                ', exhibition links ',(SELECT COUNT(*) FROM exhibition_locations),'/',v_base_exhibition_locations,
                ', placements ',(SELECT COUNT(*) FROM exhibition_artworks),'/',v_base_exhibition_artworks,
                ', locations ',(SELECT COUNT(*) FROM locations),'/',v_base_locations,
                ', restorations ',(SELECT COUNT(*) FROM restoration_works),'/',v_base_restorations,
                ', reports ',(SELECT COUNT(*) FROM condition_reports),'/',v_base_reports,
                ', movements ',(SELECT COUNT(*) FROM artwork_movements),'/',v_base_movements,
                ', tariffs ',(SELECT COUNT(*) FROM ticket_tariffs),'/',v_base_tariffs) AS actual;
END$$
DELIMITER ;

CALL audit09_guard();
CALL audit09_run();
DROP PROCEDURE audit09_run;
DROP PROCEDURE audit09_expect_error;
DROP PROCEDURE audit09_guard;
