-- =============================================================================
-- Производные данные. Только вычисления над исходными фактами, без хранения
-- агрегатов. Последнее событие определяется временем, затем PK при равенстве.
-- =============================================================================

CREATE OR REPLACE VIEW v_artist_artwork_counts AS
SELECT a.artist_id, a.display_name, COUNT(aa.artwork_id) AS artwork_count
FROM artists AS a
LEFT JOIN artwork_artists AS aa ON aa.artist_id = a.artist_id
GROUP BY a.artist_id, a.display_name;

CREATE OR REPLACE VIEW v_artwork_current_location AS
SELECT a.artwork_id, a.title, latest.movement_id, latest.moved_at,
       latest.to_location_id AS current_location_id, l.code AS current_location_code,
       l.name AS current_location_name
FROM artworks AS a
LEFT JOIN (
    SELECT m.*, ROW_NUMBER() OVER (
        PARTITION BY m.artwork_id ORDER BY m.moved_at DESC, m.movement_id DESC
    ) AS rn
    FROM artwork_movements AS m
) AS latest ON latest.artwork_id = a.artwork_id AND latest.rn = 1
LEFT JOIN locations AS l ON l.location_id = latest.to_location_id;

CREATE OR REPLACE VIEW v_artwork_latest_condition AS
SELECT a.artwork_id, a.title, latest.report_id, latest.inspected_at,
       latest.condition_grade, latest.findings, latest.recommendations
FROM artworks AS a
LEFT JOIN (
    SELECT cr.*, ROW_NUMBER() OVER (
        PARTITION BY cr.artwork_id ORDER BY cr.inspected_at DESC, cr.report_id DESC
    ) AS rn
    FROM condition_reports AS cr
) AS latest ON latest.artwork_id = a.artwork_id AND latest.rn = 1;

-- Occupancy counts ISSUED and USED tickets. Sale availability additionally
-- requires a future session in America/New_York on an open day; REGULAR must
-- fit museum hours, while PRIVATE may run outside them. MySQL time zone tables
-- must be loaded for CONVERT_TZ(..., 'America/New_York') to return a value.
CREATE OR REPLACE VIEW v_tour_availability AS
SELECT s.session_id, s.visit_date, s.starts_at, s.ends_at, s.status,
       s.access_mode, s.capacity, COALESCE(occupied.occupied_count, 0) AS occupied_count,
       GREATEST(
           CAST(s.capacity AS SIGNED) - CAST(COALESCE(occupied.occupied_count, 0) AS SIGNED),
           0
       ) AS remaining_seats,
       CASE WHEN s.status = 'SCHEDULED' AND ms.is_open = 1
                      AND TIMESTAMP(s.visit_date, s.starts_at) >
                          CONVERT_TZ(UTC_TIMESTAMP(), '+00:00', 'America/New_York')
                      AND s.capacity > COALESCE(occupied.occupied_count, 0)
                      AND (
                          (s.access_mode = 'REGULAR'
                              AND s.starts_at >= ms.opens_at AND s.ends_at <= ms.closes_at)
                          OR s.access_mode = 'PRIVATE'
                      )
            THEN 1 ELSE 0 END AS sale_available
FROM tour_sessions AS s
JOIN museum_schedule AS ms ON ms.visit_date = s.visit_date
LEFT JOIN (
    SELECT session_id, visit_date, COUNT(*) AS occupied_count
    FROM tickets WHERE status IN ('ISSUED', 'USED')
    GROUP BY session_id, visit_date
) AS occupied ON occupied.session_id = s.session_id
             AND occupied.visit_date = s.visit_date;

-- Revenue belongs to order date; visit counts belong to visit date. Canceled
-- tickets are excluded from both financial revenue and attendance.
CREATE OR REPLACE VIEW v_ticket_daily_metrics AS
SELECT DATE(o.created_at) AS order_date, t.visit_date,
       tt.ticket_kind, tt.code AS tariff_code,
       COUNT(*) AS sold_ticket_count,
       SUM(t.paid_price_usd) AS revenue_usd,
       SUM(CASE WHEN t.status = 'USED' THEN 1 ELSE 0 END) AS attendance_count
FROM tickets AS t
JOIN orders AS o ON o.order_id = t.order_id
JOIN ticket_tariffs AS tt ON tt.tariff_id = t.tariff_id
WHERE t.status IN ('ISSUED', 'USED')
GROUP BY DATE(o.created_at), t.visit_date, tt.ticket_kind, tt.code;

CREATE OR REPLACE VIEW v_order_summary AS
SELECT o.order_id, o.order_number, o.created_at, COUNT(t.ticket_id) AS ticket_count,
       SUM(CASE WHEN t.status IN ('ISSUED', 'USED') THEN t.paid_price_usd ELSE 0 END) AS revenue_usd,
       SUM(CASE WHEN t.status = 'CANCELLED' THEN 1 ELSE 0 END) AS cancelled_ticket_count
FROM orders AS o
LEFT JOIN tickets AS t ON t.order_id = o.order_id
GROUP BY o.order_id, o.order_number, o.created_at;
