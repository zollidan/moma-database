-- =============================================================================
-- T01 BEFORE INSERT ON tickets
-- Run after schema and seed: seed intentionally contains historical terminal
-- tickets, while new rows must always start as clean ISSUED tickets.
-- =============================================================================
DELIMITER $$

CREATE TRIGGER trg_tickets_before_insert
BEFORE INSERT ON tickets
FOR EACH ROW
BEGIN
    DECLARE v_order_date DATE;
    DECLARE v_tariff_kind VARCHAR(20);
    DECLARE v_tariff_price DECIMAL(10,2);
    DECLARE v_tariff_from DATE;
    DECLARE v_tariff_to DATE;
    DECLARE v_tariff_active BOOLEAN;

    IF BINARY NEW.status <> BINARY 'ISSUED'
       OR NEW.used_at IS NOT NULL OR NEW.cancelled_at IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'New tickets must start as ISSUED without timestamps';
    END IF;

    -- One consistent read per referenced row; missing rows leave the selected
    -- NOT NULL value NULL, which is handled explicitly before use.
    SELECT DATE(created_at) INTO v_order_date
      FROM orders WHERE order_id = NEW.order_id;
    IF v_order_date IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket order does not exist';
    END IF;

    SELECT ticket_kind, price_usd, valid_from, valid_to, is_active
      INTO v_tariff_kind, v_tariff_price, v_tariff_from, v_tariff_to, v_tariff_active
      FROM ticket_tariffs WHERE tariff_id = NEW.tariff_id;
    IF v_tariff_price IS NULL OR v_tariff_from IS NULL OR v_tariff_active IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket tariff does not exist';
    END IF;
    SET v_tariff_kind = UPPER(v_tariff_kind);
    IF v_tariff_kind NOT IN ('ADMISSION', 'TOUR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unsupported ticket tariff kind';
    END IF;

    IF v_tariff_active <> 1
       OR v_order_date < v_tariff_from
       OR (v_tariff_to IS NOT NULL AND v_order_date > v_tariff_to) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ticket tariff is inactive or not valid on order date';
    END IF;

    IF (v_tariff_kind = 'ADMISSION' AND NEW.session_id IS NOT NULL)
       OR (v_tariff_kind = 'TOUR' AND NEW.session_id IS NULL) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'ADMISSION requires no session; TOUR requires a session';
    END IF;

    -- The composite session/date FK validates that a supplied session belongs
    -- to visit_date. Capacity and concurrent availability belong to P01.
    SET NEW.paid_price_usd = v_tariff_price;
END$$

-- T02 allows a genuine no-op on an ISSUED ticket; every other unchanged-state
-- update is rejected. Terminal rows are immutable, including no-op updates.
CREATE TRIGGER trg_tickets_before_update
BEFORE UPDATE ON tickets
FOR EACH ROW
BEGIN
    DECLARE v_order_created DATETIME(6);
    DECLARE v_local_now DATETIME(6);

    IF NOT (NEW.ticket_id <=> OLD.ticket_id)
       OR NOT (BINARY NEW.ticket_number <=> BINARY OLD.ticket_number)
       OR NOT (NEW.order_id <=> OLD.order_id)
       OR NOT (NEW.tariff_id <=> OLD.tariff_id)
       OR NOT (NEW.visit_date <=> OLD.visit_date)
       OR NOT (NEW.session_id <=> OLD.session_id)
       OR NOT (NEW.paid_price_usd <=> OLD.paid_price_usd) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ticket sale details are immutable';
    END IF;

    IF BINARY OLD.status <> BINARY 'ISSUED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Terminal tickets cannot be updated';
    END IF;

    IF BINARY NEW.status = BINARY OLD.status THEN
        IF NEW.used_at <=> OLD.used_at AND NEW.cancelled_at <=> OLD.cancelled_at THEN
            -- A true no-op is permitted for an ISSUED ticket.
            SET NEW.status = OLD.status;
        ELSE
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'ISSUED ticket timestamps cannot be edited';
        END IF;
    ELSEIF BINARY NEW.status = BINARY 'USED' THEN
        IF NEW.used_at IS NULL OR NEW.cancelled_at IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'USED requires used_at and forbids cancelled_at';
        END IF;
        SELECT created_at INTO v_order_created
          FROM orders WHERE order_id = OLD.order_id;
        IF NEW.used_at < v_order_created THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use cannot precede order creation';
        END IF;
        IF DATE(NEW.used_at) <> OLD.visit_date THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket may only be used on its visit date';
        END IF;
        SET v_local_now = CONVERT_TZ(UTC_TIMESTAMP(6), '+00:00', 'America/New_York');
        IF v_local_now IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'America/New_York time zone is unavailable';
        END IF;
        IF DATE(v_local_now) <> OLD.visit_date THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use operation is only allowed on its visit date';
        END IF;
        IF NEW.used_at > v_local_now THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket use time must not be in the future (New York time)';
        END IF;
    ELSEIF BINARY NEW.status = BINARY 'CANCELLED' THEN
        IF NEW.cancelled_at IS NULL OR NEW.used_at IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'CANCELLED requires cancelled_at and forbids used_at';
        END IF;
        SELECT created_at INTO v_order_created
          FROM orders WHERE order_id = OLD.order_id;
        IF NEW.cancelled_at < v_order_created THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ticket cancellation cannot precede order creation';
        END IF;
    ELSE
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Only ISSUED to USED or ISSUED to CANCELLED is allowed';
    END IF;
END$$

DELIMITER ;
