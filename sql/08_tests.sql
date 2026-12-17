-- =============================================================================
-- 08_tests.sql — tests for a disposable, freshly seeded MySQL 8.4 database only.
-- Run without --force and with no caller transaction:
--   01_schema.sql -> 06_seed.sql -> 03_views.sql -> 04_triggers.sql
--   -> 05_procedures.sql -> 08_tests.sql
-- This file creates/drops temporary helper routines (DDL implicitly commits)
-- and calls P01/P02, which own and commit transactions. Test fixtures can
-- therefore persist until explicit teardown. Never run on a shared database.
-- Any failed assertion SIGNALs SQLSTATE 45000; run the mysql client in batch
-- mode so a real failure terminates the script with nonzero status.
-- =============================================================================
DELIMITER $$
DROP PROCEDURE IF EXISTS test_assert$$
CREATE PROCEDURE test_assert(IN p_ok BOOLEAN, IN p_id VARCHAR(8), IN p_detail VARCHAR(255))
BEGIN
 IF p_ok IS NULL OR p_ok=0 THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT=p_detail;
 END IF;
 SELECT CONCAT(p_id,' PASS — ',p_detail) AS test_result;
END$$

DROP PROCEDURE IF EXISTS test_expect_errno$$
CREATE PROCEDURE test_expect_errno(IN p_id VARCHAR(8), IN p_errno INT, IN p_sqlstate CHAR(5),
                                   IN p_operation INT)
BEGIN
 DECLARE v_errno INT DEFAULT NULL;
 DECLARE v_state CHAR(5) DEFAULT NULL;
 BEGIN
   DECLARE CONTINUE HANDLER FOR 1062 SET v_errno=1062,v_state='23000';
   DECLARE CONTINUE HANDLER FOR 1451 SET v_errno=1451,v_state='23000';
   DECLARE CONTINUE HANDLER FOR 1452 SET v_errno=1452,v_state='23000';
   DECLARE CONTINUE HANDLER FOR 1644 SET v_errno=1644,v_state='45000';
   DECLARE CONTINUE HANDLER FOR 3819 SET v_errno=3819,v_state='HY000';
   IF p_operation=1 THEN
     INSERT INTO artworks(moma_object_id,accession_number,title,department_id,classification_id,source_kind)
       VALUES(990000001,'TC01-ACCESSION','TC01 duplicate ObjectID',1,1,'MOMA');
   ELSEIF p_operation=2 THEN
     INSERT INTO artwork_artists(artwork_id,artist_id,author_order) VALUES(1,1,1);
   ELSEIF p_operation=3 THEN
     INSERT INTO artworks(accession_number,title,department_id,classification_id,source_kind)
       VALUES('EDU-TC03-NO-DEPT','TC03 absent department',999999,1,'SYNTHETIC');
   ELSEIF p_operation=4 THEN
     UPDATE tickets SET status='USED',used_at=CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York')
       WHERE ticket_id=6;
   ELSEIF p_operation=7 THEN
     INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id)
       VALUES('TC07 invalid dates',CURRENT_DATE+INTERVAL 2 DAY,CURRENT_DATE,'DRAFT',2);
   ELSEIF p_operation=8 THEN
     INSERT INTO exhibition_artworks(exhibition_id,artwork_id,location_id) VALUES(6,7,2);
   ELSEIF p_operation=10 THEN
     INSERT INTO restoration_works(artwork_id,conservator_id,based_on_report_id,work_type,description,
       planned_start,planned_end,status)
       VALUES(7,5,1,'TC10','wrong artwork report',CURRENT_DATE,CURRENT_DATE,'PLANNED');
   ELSEIF p_operation=11 THEN
     INSERT INTO restoration_works(artwork_id,conservator_id,work_type,description,planned_start,planned_end,
       started_at,finished_at,status,result_notes)
       VALUES(7,5,'TC11','missing result',CURRENT_DATE,CURRENT_DATE,NOW(),NOW(),'COMPLETED',' ');
   ELSEIF p_operation=16 THEN
     INSERT INTO tickets(ticket_number,order_id,tariff_id,visit_date,session_id,paid_price_usd,status)
       VALUES('TC16-invalid',1,5,'2026-12-18',1,0,'ISSUED');
   END IF;
 END;
 IF v_errno IS NULL OR v_errno<>p_errno OR v_state IS NULL OR v_state<>p_sqlstate THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: operation returned no error or unexpected SQLSTATE/errno';
 END IF;
 SELECT CONCAT(p_id,' PASS — SQLSTATE ',v_state,' / errno ',v_errno) AS test_result;
END$$
DELIMITER ;

-- TC01 inserts the two legal duplicate accession records, rejects a repeated
-- ObjectID with 1062, then removes only these test rows.
INSERT INTO artworks(moma_object_id,accession_number,title,department_id,classification_id,source_kind)
 VALUES(990000001,'TC01-DUP-ACC','TC01 first',1,1,'MOMA'),
       (990000002,'TC01-DUP-ACC','TC01 second',1,1,'MOMA');
CALL test_assert((SELECT COUNT(*)=2 FROM artworks
  WHERE moma_object_id IN (990000001,990000002) AND accession_number='TC01-DUP-ACC'),
 'TC01A','two distinct ObjectIDs with repeated accession were inserted');
CALL test_expect_errno('TC01B',1062,'23000',1);
DELETE FROM artworks WHERE moma_object_id IN (990000001,990000002);

CALL test_assert((SELECT COUNT(*)=2 FROM artwork_artists WHERE artist_id=1)
  AND (SELECT COUNT(*)=2 FROM artwork_artists WHERE artwork_id=5),
 'TC02A','seed has one author on several works and several authors on one work');
CALL test_expect_errno('TC02B',1062,'23000',2);
CALL test_expect_errno('TC03',1452,'23000',3);

CALL test_assert((SELECT COUNT(*)=1 FROM artworks WHERE artwork_id=7 AND creation_date_text IS NULL),
 'TC04','NULL creation-date text is accepted');
CALL test_assert((SELECT COUNT(*)=1 FROM v_artwork_current_location
  WHERE artwork_id=7 AND current_location_id IS NULL),
 'TC05','view reports unknown location when no movement exists');

-- TC06 P02 fixture has no restoration or exhibition relationships. P02 commits
-- each move itself; verify two successive movements, then reject a same-place
-- retry without altering either history row.
INSERT INTO artworks(accession_number,title,department_id,classification_id,source_kind)
 VALUES('EDU-TC06-ART','TC06 isolated artwork',1,1,'SYNTHETIC');
SET @tc06_art=LAST_INSERT_ID();
CALL sp_move_artwork(@tc06_art,5,1,'TC06 first move');
CALL sp_move_artwork(@tc06_art,6,1,'TC06 second move');
CALL test_assert((SELECT COUNT(*)=2 FROM artwork_movements WHERE artwork_id=@tc06_art)
 AND (SELECT COUNT(*)=1 FROM artwork_movements
      WHERE artwork_id=@tc06_art AND from_location_id IS NULL AND to_location_id=5)
 AND (SELECT COUNT(*)=1 FROM artwork_movements
      WHERE artwork_id=@tc06_art AND from_location_id=5 AND to_location_id=6),
 'TC06A','P02 recorded NULL-to-first and first-to-second movement');
CALL test_assert((SELECT COUNT(*)=1 FROM v_artwork_current_location
  WHERE artwork_id=@tc06_art AND current_location_id=6),
 'TC06B','latest-location view reflects second move');
DELIMITER $$
DROP PROCEDURE IF EXISTS test_tc06_repeat$$
CREATE PROCEDURE test_tc06_repeat(IN p_art BIGINT UNSIGNED)
BEGIN
 DECLARE v_errno INT DEFAULT NULL;
 DECLARE v_msg VARCHAR(128) DEFAULT NULL;
 BEGIN
  DECLARE CONTINUE HANDLER FOR 1644
   GET DIAGNOSTICS CONDITION 1 v_msg=MESSAGE_TEXT,v_errno=MYSQL_ERRNO;
  CALL sp_move_artwork(p_art,6,1,'TC06 repeated destination');
 END;
 IF v_errno IS NULL OR v_errno<>1644 OR v_msg IS NULL
    OR BINARY v_msg<>BINARY 'Artwork is already at destination'
    OR (SELECT COUNT(*) FROM artwork_movements WHERE artwork_id=p_art)<>2
    OR (SELECT COUNT(*)=2 FROM artwork_movements
        WHERE artwork_id=p_art AND ((from_location_id IS NULL AND to_location_id=5)
          OR (from_location_id=5 AND to_location_id=6)))=0
    OR (SELECT COUNT(*) FROM v_artwork_current_location
        WHERE artwork_id=p_art AND current_location_id=6)<>1 THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: P02 accepted repeated destination or changed history';
 END IF;
 SELECT CONCAT('TC06C PASS — P02 rejected repeated second destination: ',v_msg) AS test_result;
END$$
DELIMITER ;
CALL test_tc06_repeat(@tc06_art);
DROP PROCEDURE test_tc06_repeat;
DELETE FROM artwork_movements WHERE artwork_id=@tc06_art;
DELETE FROM artworks WHERE artwork_id=@tc06_art;

CALL test_expect_errno('TC07',3819,'HY000',7);
CALL test_expect_errno('TC08',1452,'23000',8);
-- TC09/TC12 use isolated synthetic fixtures and call the real controlled
-- procedures. Procedure errors are captured only to assert SQLSTATE/message;
-- each failure must leave fixture state unchanged.
INSERT INTO artworks(accession_number,title,department_id,classification_id,source_kind)
 VALUES('EDU-TC09-ART','TC09 overlap artwork',1,1,'SYNTHETIC'),
       ('EDU-TC12-ART','TC12 restoration artwork',1,1,'SYNTHETIC');
SET @tc09_art=LAST_INSERT_ID();
SET @tc12_art=@tc09_art+1;
SET @tc_future=DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York'))+INTERVAL 40 DAY;
INSERT INTO locations(code,name,location_type) VALUES
 ('TC09-GALLERY','TC09 test gallery','GALLERY'),
 ('TC09-STORE','TC09 test non-gallery','STORAGE');
SET @tc_gallery=LAST_INSERT_ID();
SET @tc_store=@tc_gallery+1;
INSERT INTO locations(code,name,location_type)
 VALUES('TC09-EMPTY-HALL','TC09 gallery without assigned artwork','GALLERY');
SET @tc_empty_hall=LAST_INSERT_ID();
INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id) VALUES
 ('TC09 first',@tc_future,@tc_future+INTERVAL 2 DAY,'DRAFT',2),
 ('TC09 boundary',@tc_future+INTERVAL 2 DAY,@tc_future+INTERVAL 3 DAY,'DRAFT',2),
 ('TC09 adjacent',@tc_future+INTERVAL 3 DAY,@tc_future+INTERVAL 4 DAY,'DRAFT',2),
 ('TC09 cancelled',@tc_future,@tc_future+INTERVAL 2 DAY,'CANCELLED',2),
 ('TC09 ignores cancelled',@tc_future+INTERVAL 10 DAY,@tc_future+INTERVAL 12 DAY,'DRAFT',2),
 ('TC09 empty',@tc_future,@tc_future,'DRAFT',2),
 ('TC09 non-gallery',@tc_future,@tc_future,'DRAFT',2);
SET @tc09_first=LAST_INSERT_ID();
SET @tc09_boundary=@tc09_first+1;
SET @tc09_adjacent=@tc09_first+2;
SET @tc09_cancelled=@tc09_first+3;
SET @tc09_ignore_cancelled=@tc09_first+4;
SET @tc09_empty=@tc09_first+5;
SET @tc09_non_gallery=@tc09_first+6;
INSERT INTO exhibition_locations(exhibition_id,location_id)
 SELECT exhibition_id,@tc_gallery FROM exhibitions
  WHERE exhibition_id IN (@tc09_first,@tc09_boundary,@tc09_adjacent,@tc09_cancelled,
                          @tc09_ignore_cancelled,@tc09_non_gallery);
INSERT INTO exhibition_locations VALUES(@tc09_first,@tc_empty_hall);
INSERT INTO exhibition_locations VALUES(@tc09_non_gallery,@tc_store);
INSERT INTO exhibition_artworks VALUES
 (@tc09_first,@tc09_art,@tc_gallery),
 (@tc09_boundary,@tc09_art,@tc_gallery),
 (@tc09_adjacent,@tc09_art,@tc_gallery),
 (@tc09_cancelled,@tc09_art,@tc_gallery),
 (@tc09_ignore_cancelled,@tc09_art,@tc_gallery),
 (@tc09_non_gallery,@tc09_art,@tc_store);
UPDATE exhibitions SET status='CONFIRMED' WHERE exhibition_id=@tc09_first;

DELIMITER $$
DROP PROCEDURE IF EXISTS test_expect_procedure_error$$
CREATE PROCEDURE test_expect_procedure_error(IN p_id VARCHAR(8),IN p_which INT,IN p_key BIGINT UNSIGNED,
                                             IN p_expected VARCHAR(128))
BEGIN
 DECLARE v_msg VARCHAR(128) DEFAULT NULL;
 BEGIN
  DECLARE CONTINUE HANDLER FOR 1644 GET DIAGNOSTICS CONDITION 1 v_msg=MESSAGE_TEXT;
  IF p_which=1 THEN CALL sp_confirm_exhibition(p_key);
  ELSE CALL sp_start_restoration(p_key);
  END IF;
 END;
 IF v_msg IS NULL OR BINARY v_msg<>BINARY p_expected THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: controlled procedure returned an unexpected result';
 END IF;
 SELECT CONCAT(p_id,' PASS — SQLSTATE 45000 / ',v_msg) AS test_result;
END$$
DELIMITER ;
CALL sp_confirm_exhibition(@tc09_adjacent);
CALL test_expect_procedure_error('TC09A',1,@tc09_boundary,
 'Artwork overlaps another confirmed or completed exhibition');
CALL test_assert((SELECT status='DRAFT' FROM exhibitions WHERE exhibition_id=@tc09_boundary),
 'TC09B','inclusive boundary conflict rolled back without changing DRAFT');
CALL sp_confirm_exhibition(@tc09_ignore_cancelled);
CALL test_assert((SELECT status='CONFIRMED' FROM exhibitions WHERE exhibition_id=@tc09_ignore_cancelled),
 'TC09C','CANCELLED overlapping exhibition does not block confirmation');
CALL test_expect_procedure_error('TC09D',1,@tc09_empty,'Exhibition requires at least one hall');
CALL test_expect_procedure_error('TC09E',1,@tc09_non_gallery,'Exhibition halls must all be GALLERY locations');
CALL test_assert((SELECT status='DRAFT' FROM exhibitions WHERE exhibition_id=@tc09_non_gallery),
 'TC09F','non-GALLERY failure left exhibition DRAFT');

-- TC12: conflict refusal, successful start, open-ended restoration blocks even
-- after planned_end, and duplicate start / second active restoration refuse.
INSERT INTO restoration_works(artwork_id,conservator_id,work_type,description,planned_start,planned_end,status)
 VALUES(@tc12_art,5,'TC12','conflict case',@tc_future,@tc_future+INTERVAL 1 DAY,'PLANNED'),
       (@tc12_art,5,'TC12','success case',@tc_future,@tc_future,'PLANNED'),
       (@tc12_art,5,'TC12','second active case',@tc_future,@tc_future,'PLANNED');
SET @tc12_conflict=LAST_INSERT_ID();
SET @tc12_start=@tc12_conflict+1;
SET @tc12_second=@tc12_conflict+2;
INSERT INTO exhibitions(title,starts_on,ends_on,status,curator_id)
 VALUES('TC12 active conflict',@tc_future,@tc_future+INTERVAL 2 DAY,'CONFIRMED',2);
SET @tc12_show=LAST_INSERT_ID();
INSERT INTO exhibition_locations VALUES(@tc12_show,@tc_gallery);
INSERT INTO exhibition_artworks VALUES(@tc12_show,@tc12_art,@tc_gallery);
CALL test_expect_procedure_error('TC12A',2,@tc12_conflict,
 'Artwork has a future or active confirmed exhibition');
CALL test_assert((SELECT status='PLANNED' AND started_at IS NULL
                   FROM restoration_works WHERE restoration_id=@tc12_conflict),
 'TC12B','rejected start rolled back status and timestamp');
UPDATE exhibitions SET status='CANCELLED' WHERE exhibition_id=@tc12_show;
CALL sp_start_restoration(@tc12_start);
CALL test_assert((SELECT status='IN_PROGRESS' AND started_at IS NOT NULL AND finished_at IS NULL
                   FROM restoration_works WHERE restoration_id=@tc12_start),
 'TC12C','non-conflicting start records open actual interval');
UPDATE exhibitions SET status='DRAFT',starts_on=@tc_future+INTERVAL 2 DAY,
 ends_on=@tc_future+INTERVAL 3 DAY WHERE exhibition_id=@tc12_show;
CALL test_expect_procedure_error('TC12D',1,@tc12_show,
 'Artwork has an in-progress restoration overlapping exhibition');
CALL test_assert((SELECT status='DRAFT' FROM exhibitions WHERE exhibition_id=@tc12_show)
 AND (SELECT status='IN_PROGRESS' AND started_at IS NOT NULL AND finished_at IS NULL
      FROM restoration_works WHERE restoration_id=@tc12_start),
 'TC12D1','rejected future confirmation changed neither exhibition nor open restoration');
CALL test_expect_procedure_error('TC12E',2,@tc12_start,
 'Only PLANNED restorations can be started');
CALL test_assert((SELECT status='IN_PROGRESS' AND started_at IS NOT NULL AND finished_at IS NULL
                   FROM restoration_works WHERE restoration_id=@tc12_start),
 'TC12E1','repeated start left the existing restoration unchanged');
CALL test_expect_procedure_error('TC12F',2,@tc12_second,
 'Artwork already has an in-progress restoration');
CALL test_assert((SELECT status='PLANNED' AND started_at IS NULL AND finished_at IS NULL
                   FROM restoration_works WHERE restoration_id=@tc12_second),
 'TC12F1','second-restoration refusal left the new work PLANNED');

DROP PROCEDURE test_expect_procedure_error;
DELETE FROM exhibition_artworks WHERE exhibition_id IN
 (@tc09_first,@tc09_boundary,@tc09_adjacent,@tc09_cancelled,@tc09_ignore_cancelled,
  @tc09_empty,@tc09_non_gallery,@tc12_show);
DELETE FROM exhibition_locations WHERE exhibition_id IN
 (@tc09_first,@tc09_boundary,@tc09_adjacent,@tc09_cancelled,@tc09_ignore_cancelled,
  @tc09_empty,@tc09_non_gallery,@tc12_show);
DELETE FROM exhibitions WHERE exhibition_id IN
 (@tc09_first,@tc09_boundary,@tc09_adjacent,@tc09_cancelled,@tc09_ignore_cancelled,
  @tc09_empty,@tc09_non_gallery,@tc12_show);
DELETE FROM restoration_works WHERE restoration_id IN (@tc12_conflict,@tc12_start,@tc12_second);
DELETE FROM locations WHERE location_id IN (@tc_gallery,@tc_store,@tc_empty_hall);
DELETE FROM artworks WHERE artwork_id IN (@tc09_art,@tc12_art);
CALL test_expect_errno('TC10',1452,'23000',10);
CALL test_expect_errno('TC11',3819,'HY000',11);
-- TC13 uses the controlled creation API, not direct DML for SCHEDULED rows.
-- Creation is protected; raw UPDATE/reschedule DML is explicitly outside scope.
SET @tc13_day=DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York'))+INTERVAL 40 DAY;
INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note)
 VALUES(@tc13_day,1,'10:00:00','18:00:00','TC13 isolated schedule day');
CALL sp_schedule_tour_session(1,3,@tc13_day,'10:00:00','11:00:00','en','REGULAR',4);
SET @tc13_first=(SELECT MAX(session_id) FROM tour_sessions);

DELIMITER $$
DROP PROCEDURE IF EXISTS test_tc13_overlap$$
CREATE PROCEDURE test_tc13_overlap()
BEGIN
 DECLARE v_msg VARCHAR(128) DEFAULT NULL;
 DECLARE v_state CHAR(5) DEFAULT NULL;
 DECLARE v_sessions BIGINT;
 DECLARE v_first_status VARCHAR(20);
 DECLARE v_first_start TIME;
 DECLARE v_first_end TIME;
 SET v_sessions=(SELECT COUNT(*) FROM tour_sessions);
 SET v_first_status=(SELECT status FROM tour_sessions WHERE session_id=@tc13_first);
 SET v_first_start=(SELECT starts_at FROM tour_sessions WHERE session_id=@tc13_first);
 SET v_first_end=(SELECT ends_at FROM tour_sessions WHERE session_id=@tc13_first);
 BEGIN
  DECLARE CONTINUE HANDLER FOR 1644
   GET DIAGNOSTICS CONDITION 1 v_msg=MESSAGE_TEXT,v_state=RETURNED_SQLSTATE;
  CALL sp_schedule_tour_session(1,3,@tc13_day,'10:30:00','11:30:00','en','REGULAR',4);
 END;
 IF v_msg IS NULL OR BINARY v_msg<>BINARY 'Guide already has an overlapping session'
    OR v_state<>'45000' THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC13 overlap did not return exact SQLSTATE/message';
 END IF;
 IF (SELECT COUNT(*) FROM tour_sessions)<>v_sessions
    OR (SELECT status FROM tour_sessions WHERE session_id=@tc13_first)<>v_first_status
    OR (SELECT starts_at FROM tour_sessions WHERE session_id=@tc13_first)<>v_first_start
    OR (SELECT ends_at FROM tour_sessions WHERE session_id=@tc13_first)<>v_first_end THEN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC13 rejected overlap changed session state';
 END IF;
 SELECT CONCAT('TC13B PASS — SQLSTATE ',v_state,' / ',v_msg,'; state unchanged') AS test_result;
END$$
DELIMITER ;
CALL test_tc13_overlap();
DROP PROCEDURE test_tc13_overlap;
CALL sp_schedule_tour_session(1,3,@tc13_day,'11:00:00','12:00:00','en','REGULAR',4);
SET @tc13_adjacent=(SELECT MAX(session_id) FROM tour_sessions);
CALL test_assert((SELECT COUNT(*)=1 FROM tour_sessions
 WHERE session_id=@tc13_adjacent AND status='SCHEDULED'
   AND starts_at='11:00:00' AND ends_at='12:00:00'),
 'TC13C','adjacent half-open session for the same GUIDE is accepted');
UPDATE tour_sessions SET status='CANCELLED' WHERE session_id=@tc13_first;
CALL sp_schedule_tour_session(1,3,@tc13_day,'10:00:00','11:00:00','en','REGULAR',4);
SET @tc13_cancelled_overlap=(SELECT MAX(session_id) FROM tour_sessions);
CALL test_assert((SELECT COUNT(*)=1 FROM tour_sessions
 WHERE session_id=@tc13_cancelled_overlap AND status='SCHEDULED'),
 'TC13D','CANCELLED session does not block an overlapping session');
CALL sp_schedule_tour_session(1,4,@tc13_day,'10:30:00','11:30:00','en','REGULAR',4);
SET @tc13_other_guide=(SELECT MAX(session_id) FROM tour_sessions);
CALL test_assert((SELECT COUNT(*)=1 FROM tour_sessions
 WHERE session_id=@tc13_other_guide AND guide_id=4 AND status='SCHEDULED'),
 'TC13E','same interval is accepted for a different GUIDE');
DELETE FROM tour_sessions WHERE session_id IN
 (@tc13_first,@tc13_adjacent,@tc13_cancelled_overlap,@tc13_other_guide);
DELETE FROM museum_schedule WHERE visit_date=@tc13_day;

-- Shared future open day and isolated sessions support TC14/17/18. The date is
-- computed once in New York time and avoids seed dates and midnight races.
SET @tc_day=DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York'))+INTERVAL 15 DAY;
INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note)
 VALUES(@tc_day,1,'10:00:00','18:00:00','TC14/17/18 isolated test day');
INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,language_code,
                          access_mode,capacity,status)
 VALUES(1,3,@tc_day,'10:30:00','11:30:00','en','REGULAR',2,'CANCELLED'),
       (1,4,@tc_day,'12:00:00','13:00:00','en','REGULAR',1,'SCHEDULED');
SET @tc_cancel_session=(SELECT MAX(session_id)-1 FROM tour_sessions);
SET @tc_full_session=(SELECT MAX(session_id) FROM tour_sessions);
SET @tc_order_floor=(SELECT COALESCE(MAX(order_id),0) FROM orders);
CALL sp_sell_tickets(@tc_day,@tc_full_session,'ONLINE',NULL,
  JSON_ARRAY(JSON_OBJECT('tariff_id',5,'quantity',1)));
SET @tc_fill_order=(SELECT MAX(order_id) FROM orders);
CALL test_assert((SELECT COUNT(*)=1 FROM tickets WHERE order_id=@tc_fill_order
  AND session_id=@tc_full_session AND status='ISSUED'),'TC14A','fixture session is full');

-- Catch exact P01 message text, and require no side effects for both refusals.
DELIMITER $$
DROP PROCEDURE IF EXISTS test_tc14$$
CREATE PROCEDURE test_tc14()
BEGIN
 DECLARE v_msg VARCHAR(128) DEFAULT NULL;
 DECLARE v_expected VARCHAR(128);
 DECLARE v_orders BIGINT;
 DECLARE v_tickets BIGINT;
 DECLARE v_i INT DEFAULT 1;
 SET v_orders=(SELECT COUNT(*) FROM orders);
 SET v_tickets=(SELECT COUNT(*) FROM tickets);
 WHILE v_i<=2 DO
   SET v_msg=NULL;
   SET v_expected=IF(v_i=1,'Session is missing, inactive, not scheduled, or not in the future',
                      'Insufficient session capacity');
   BEGIN
     DECLARE CONTINUE HANDLER FOR 1644
       GET DIAGNOSTICS CONDITION 1 v_msg=MESSAGE_TEXT;
     CALL sp_sell_tickets(@tc_day,IF(v_i=1,@tc_cancel_session,@tc_full_session),'ONLINE',NULL,
       JSON_ARRAY(JSON_OBJECT('tariff_id',5,'quantity',1)));
   END;
   IF v_msg IS NULL OR BINARY v_msg<>BINARY v_expected THEN
     SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC14 P01 rejection message did not match';
   END IF;
   IF (SELECT COUNT(*) FROM orders)<>v_orders OR (SELECT COUNT(*) FROM tickets)<>v_tickets THEN
     SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: rejected TC14 P01 call persisted order/ticket';
   END IF;
   SELECT CONCAT('TC14',IF(v_i=1,'B','C'),' PASS — P01 rejected with exact message: ',v_msg) AS test_result;
   SET v_i=v_i+1;
 END WHILE;
END$$
DELIMITER ;
CALL test_tc14();
DROP PROCEDURE test_tc14;
-- Remove only the successful capacity fixture and its order, then both sessions.
DELETE FROM tickets WHERE order_id=@tc_fill_order;
DELETE FROM orders WHERE order_id=@tc_fill_order;
DELETE FROM tour_sessions WHERE session_id IN (@tc_cancel_session,@tc_full_session);

-- TC15 is NOT RUN by this single-connection SQL file. Reproducible runtime test
-- on a clean disposable DB after 01/06/03/04/05:
--   SET @d=DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York'))+INTERVAL 10 DAY;
--   INSERT INTO museum_schedule VALUES(@d,1,'10:00','18:00','TC15 fixture');
--   INSERT INTO tour_sessions(program_id,guide_id,visit_date,starts_at,ends_at,
--     language_code,access_mode,capacity,status)
--     VALUES(1,3,@d,'10:30','11:30','en','REGULAR',1,'SCHEDULED');
--   SELECT visit_date,session_id FROM tour_sessions WHERE visit_date=@d;
-- Commit setup. Copy returned date/session_id literals into BOTH independent
-- clients, then issue simultaneously in each:
--   CALL sp_sell_tickets('<date>',<session_id>,'ONLINE',NULL,
--     JSON_ARRAY(JSON_OBJECT('tariff_id',5,'quantity',1)));
-- Expected: exactly one client exits 0; the other exits nonzero with SQLSTATE
-- 45000 / "Insufficient session capacity". Assert:
--   SELECT COUNT(DISTINCT order_id),SUM(status IN ('ISSUED','USED'))
--   FROM tickets WHERE session_id=<session_id> AND visit_date='<date>';
-- Result must be 1,1. Runtime result is reported separately from this NOT RUN.
SELECT 'TC15 NOT RUN — two-client runtime protocol documented above' AS test_result;

-- TC16: mismatch between session's stored date and ticket visit date.
CALL test_expect_errno('TC16',1452,'23000',16);

-- TC17 exercises the actual zero-price ticket issue path through P01.
SET @tc_order_floor=(SELECT COALESCE(MAX(order_id),0) FROM orders);
CALL sp_sell_tickets(@tc_day,NULL,'ONLINE',NULL,
  JSON_ARRAY(JSON_OBJECT('tariff_id',3,'quantity',1)));
SET @tc_free_order=(SELECT MAX(order_id) FROM orders);
CALL test_assert((SELECT COUNT(*)=1 FROM tickets WHERE order_id=@tc_free_order
  AND tariff_id=3 AND paid_price_usd=0 AND status='ISSUED'),
 'TC17','P01 issued a free admission ticket at zero USD');
DELETE FROM tickets WHERE order_id=@tc_free_order;
DELETE FROM orders WHERE order_id=@tc_free_order;

-- TC18 sells under the original rate, creates a new tariff version, then sells
-- under that version and verifies the first ticket's stored amount is unchanged.
INSERT INTO ticket_tariffs(code,name,ticket_kind,visitor_category,price_usd,valid_from,is_active)
 VALUES('TC18-NEW-VERSION','TC18 new version','ADMISSION','ADULT',99.00,
        DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York')),1);
SET @tc_new_tariff=LAST_INSERT_ID();
SET @tc_order_floor=(SELECT COALESCE(MAX(order_id),0) FROM orders);
CALL sp_sell_tickets(@tc_day,NULL,'ONLINE',NULL,
  JSON_ARRAY(JSON_OBJECT('tariff_id',1,'quantity',1)));
SET @tc_old_order=(SELECT MAX(order_id) FROM orders);
SET @tc_old_ticket=(SELECT MAX(ticket_id) FROM tickets WHERE order_id=@tc_old_order);
CALL sp_sell_tickets(@tc_day,NULL,'ONLINE',NULL,
  JSON_ARRAY(JSON_OBJECT('tariff_id',@tc_new_tariff,'quantity',1)));
SET @tc_new_order=(SELECT MAX(order_id) FROM orders);
CALL test_assert((SELECT paid_price_usd=30.00 FROM tickets WHERE ticket_id=@tc_old_ticket)
 AND (SELECT COUNT(*)=1 FROM tickets WHERE order_id=@tc_new_order
      AND tariff_id=@tc_new_tariff AND paid_price_usd=99.00),
 'TC18','old sale retained old price; new version sale used its new price');
DELETE FROM tickets WHERE order_id IN (@tc_old_order,@tc_new_order);
DELETE FROM orders WHERE order_id IN (@tc_old_order,@tc_new_order);
DELETE FROM ticket_tariffs WHERE tariff_id=@tc_new_tariff;

-- TC19 terminal USED ticket cannot be used a second time.
CALL test_expect_errno('TC19',1644,'45000',4);

-- TC20 transition and release check uses transactional DML and rolls back.
START TRANSACTION;
SET @tc20_before=(SELECT occupied_count FROM v_tour_availability WHERE session_id=1);
UPDATE tickets SET status='CANCELLED',
 cancelled_at=GREATEST(NOW(6),(SELECT created_at FROM orders WHERE order_id=2))
 WHERE ticket_id=3;
CALL test_assert((SELECT status='CANCELLED' FROM tickets WHERE ticket_id=3),
 'TC20A','ISSUED tour ticket transitions to CANCELLED');
CALL test_assert((SELECT occupied_count=@tc20_before-1 FROM v_tour_availability WHERE session_id=1),
 'TC20B','cancelled ticket releases one seat');
ROLLBACK;
CALL test_assert((SELECT status='ISSUED' FROM tickets WHERE ticket_id=3),
 'TC20C','rollback restores original seed ticket');

-- TC21 runs P01 on an isolated closed date. Capture the precise signal text and
-- assert its absence of side effects; use one date value for fixture and call.
SET @tc_closed_day=DATE(CONVERT_TZ(UTC_TIMESTAMP(6),'+00:00','America/New_York'))+INTERVAL 30 DAY;
INSERT INTO museum_schedule(visit_date,is_open,opens_at,closes_at,note)
 VALUES(@tc_closed_day,0,NULL,NULL,'TC21 isolated closed date');
DELIMITER $$
DROP PROCEDURE IF EXISTS test_tc21$$
CREATE PROCEDURE test_tc21()
BEGIN
 DECLARE v_msg VARCHAR(128) DEFAULT NULL;
 DECLARE v_orders BIGINT;
 DECLARE v_tickets BIGINT;
 SET v_orders=(SELECT COUNT(*) FROM orders);
 SET v_tickets=(SELECT COUNT(*) FROM tickets);
 BEGIN
   DECLARE CONTINUE HANDLER FOR 1644 GET DIAGNOSTICS CONDITION 1 v_msg=MESSAGE_TEXT;
   CALL sp_sell_tickets(@tc_closed_day,NULL,'ONLINE',NULL,
      JSON_ARRAY(JSON_OBJECT('tariff_id',1,'quantity',1)));
 END;
 IF v_msg IS NULL OR BINARY v_msg<>BINARY 'Museum is closed or schedule date is missing' THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC21 expected exact closed-day message was not returned';
 END IF;
 IF (SELECT COUNT(*) FROM orders)<>v_orders OR (SELECT COUNT(*) FROM tickets)<>v_tickets THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: rejected closed-day P01 call persisted data';
 END IF;
 SELECT CONCAT('TC21 PASS — exact P01 message: ',v_msg,'; no order/ticket persisted') AS test_result;
END$$
DELIMITER ;
CALL test_tc21();
DROP PROCEDURE test_tc21;
DELETE FROM museum_schedule WHERE visit_date=@tc_closed_day;

-- TC22: each FK RESTRICT delete uses its own transaction and exact 1451/23000.
DELIMITER $$
DROP PROCEDURE IF EXISTS test_restrict$$
CREATE PROCEDURE test_restrict(IN p_id VARCHAR(8),IN p_table VARCHAR(20),IN p_key INT)
BEGIN
 DECLARE v_errno INT DEFAULT NULL;
 DECLARE v_state CHAR(5) DEFAULT NULL;
 START TRANSACTION;
 BEGIN
  DECLARE CONTINUE HANDLER FOR 1451 SET v_errno=1451,v_state='23000';
  IF p_table='artists' THEN DELETE FROM artists WHERE artist_id=p_key;
  ELSEIF p_table='departments' THEN DELETE FROM departments WHERE department_id=p_key;
  ELSE DELETE FROM ticket_tariffs WHERE tariff_id=p_key;
  END IF;
 END;
 ROLLBACK;
 IF v_errno IS NULL OR v_errno<>1451 OR v_state IS NULL OR v_state<>'23000' THEN
   SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC22 expected FK RESTRICT errno 1451 / SQLSTATE 23000';
 END IF;
 SELECT CONCAT(p_id,' PASS — SQLSTATE ',v_state,' / errno ',v_errno) AS test_result;
END$$
DELIMITER ;
CALL test_restrict('TC22A','artists',1);
CALL test_restrict('TC22B','departments',1);
CALL test_restrict('TC22C','tariffs',1);
DROP PROCEDURE test_restrict;

-- TC23 check seed cardinalities after teardown of all dynamic test data.
DELIMITER $$
DROP PROCEDURE IF EXISTS test_seed_counts$$
CREATE PROCEDURE test_seed_counts()
BEGIN
 DECLARE v_n INT DEFAULT 0;
 DECLARE v_table VARCHAR(64);
 DECLARE v_done BOOLEAN DEFAULT FALSE;
 DECLARE c CURSOR FOR SELECT table_name FROM information_schema.tables
   WHERE table_schema=DATABASE() AND table_type='BASE TABLE';
 DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done=TRUE;
 OPEN c;
 count_loop: LOOP
   FETCH c INTO v_table;
   IF v_done THEN LEAVE count_loop; END IF;
   SET @sql_text=CONCAT('SELECT COUNT(*) INTO @row_count FROM `',REPLACE(v_table,'`','``'),'`');
   PREPARE s FROM @sql_text; EXECUTE s; DEALLOCATE PREPARE s;
   IF @row_count<7 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC23 table below seven rows'; END IF;
   SET v_n=v_n+1;
 END LOOP;
 CLOSE c;
 IF v_n<>19 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='FAIL: TC23 expected 19 base tables'; END IF;
 SELECT 'TC23 PASS — all 19 base tables contain at least seven rows' AS test_result;
END$$
DELIMITER ;
CALL test_seed_counts();
DROP PROCEDURE test_seed_counts;

-- TC24 compare grouped row multiplicities in both directions and require data.
CREATE TEMPORARY TABLE tc24_q1 AS
 SELECT a.artist_id,w.title,w.accession_number,COUNT(*) AS multiplicity
 FROM artists a,artwork_artists aa,artworks w
 WHERE a.artist_id=aa.artist_id AND aa.artwork_id=w.artwork_id
   AND a.display_name='EDU Artist Ada North'
 GROUP BY a.artist_id,w.title,w.accession_number;
CREATE TEMPORARY TABLE tc24_q2 AS
 SELECT a.artist_id,w.title,w.accession_number,COUNT(*) AS multiplicity
 FROM artists a JOIN artwork_artists aa ON aa.artist_id=a.artist_id
 JOIN artworks w ON w.artwork_id=aa.artwork_id
 WHERE a.display_name='EDU Artist Ada North'
 GROUP BY a.artist_id,w.title,w.accession_number;
CREATE TEMPORARY TABLE tc24_diff AS
 SELECT q1.artist_id
 FROM tc24_q1 q1 LEFT JOIN tc24_q2 q2
   ON q1.artist_id=q2.artist_id AND q1.title<=>q2.title
    AND q1.accession_number<=>q2.accession_number
 WHERE q2.artist_id IS NULL OR q1.multiplicity<>q2.multiplicity;
INSERT INTO tc24_diff
 SELECT q2.artist_id
 FROM tc24_q2 q2 LEFT JOIN tc24_q1 q1
   ON q1.artist_id=q2.artist_id AND q1.title<=>q2.title
    AND q1.accession_number<=>q2.accession_number
 WHERE q1.artist_id IS NULL OR q1.multiplicity<>q2.multiplicity;
CALL test_assert((SELECT COUNT(*)>0 FROM tc24_q1)
 AND (SELECT COUNT(*)>0 FROM tc24_q2)
 AND (SELECT COUNT(*)=0 FROM tc24_diff),
 'TC24','Q01 and Q02 nonempty result multisets match including duplicate counts');
DROP TEMPORARY TABLE tc24_q1;
DROP TEMPORARY TABLE tc24_q2;
DROP TEMPORARY TABLE tc24_diff;
-- TC25 NOT RUN in this single-client SQL file; run the importer twice against
-- a clean disposable DB after schema/seed/views/triggers/procedures are installed:
--   python scripts/import_moma.py collection --report-dir <writable-report-dir>
--   python scripts/import_moma.py collection --report-dir <writable-report-dir>
-- Set MYSQL_HOST/PORT/USER/PASSWORD/DATABASE for the disposable DB (do not rely
-- on a local .env). After EACH run externally verify the
-- report and SQL counts: 16023 artists, 161042 MOMA artworks and 176884 links;
-- second-run counts must be unchanged, no rejects/unmatched IDs, and both
-- accession_number='MR4606.30' records (ObjectIDs 107303 and 460754) remain.
-- Do not change this marker to PASS automatically; record only the observed
-- external result. The manual TC25 was completed twice in a prior run.
SELECT 'TC25 NOT RUN — external double-import/count verification required (protocol above)' AS test_result;

DROP PROCEDURE test_assert;
DROP PROCEDURE test_expect_errno;
