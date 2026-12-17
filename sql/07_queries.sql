-- =============================================================================
-- Обязательные выборки Q01–Q07 и дополнительные P1–P6.
-- Параметры SET в начале блока можно заменить; текущие значения дают строки
-- на учебном seed. Запускать после 01_schema.sql, 03_views.sql, 06_seed.sql.
-- =============================================================================

SET @artist_name = 'EDU Artist Ada North';
SET @department_count_threshold = 0;
SET @artwork_id = 1;
SET @session_id = 1;
SET @exhibition_date = DATE '2026-12-17';
SET @period_start = DATE '2026-12-01';
SET @period_end = DATE '2026-12-31';

-- Q01 — соединение по равенству через WHERE; ID, название и инвентарный номер
-- произведений указанного автора. На seed: две работы Ada North.
SELECT a.artist_id, w.title, w.accession_number
FROM artists AS a, artwork_artists AS aa, artworks AS w
WHERE a.artist_id = aa.artist_id AND aa.artwork_id = w.artwork_id
  AND a.display_name = @artist_name
ORDER BY w.artwork_id;

-- Q02 — INNER JOIN, семантически тот же набор, что Q01 (2 строки на seed).
SELECT a.artist_id, w.title, w.accession_number
FROM artists AS a
INNER JOIN artwork_artists AS aa ON aa.artist_id = a.artist_id
INNER JOIN artworks AS w ON w.artwork_id = aa.artwork_id
WHERE a.display_name = @artist_name
ORDER BY w.artwork_id;

-- Q03 — CASE категоризует билет по фактическому статусу; на seed категории
-- «ожидает», «использован» и «отменён» представлены.
SELECT t.ticket_id, t.ticket_number, t.status,
       CASE t.status WHEN 'USED' THEN 'использован'
                     WHEN 'CANCELLED' THEN 'отменён'
                     ELSE 'ожидает посещения' END AS ticket_category
FROM tickets AS t ORDER BY t.ticket_id;

-- Q04 — GROUP BY + COUNT + HAVING: отделы выше редактируемого порога;
-- при пороге 0 на seed возвращаются отделы, в которых есть произведения.
SELECT d.department_id, d.name, COUNT(w.artwork_id) AS artwork_count
FROM departments AS d
JOIN artworks AS w ON w.department_id = d.department_id
GROUP BY d.department_id, d.name
HAVING COUNT(w.artwork_id) > @department_count_threshold
ORDER BY d.department_id;

-- Q05 — LEFT JOIN сохраняет авторов с нулём работ; COUNT именно дочернего ID.
-- На seed включён Gale Reed с количеством 0.
SELECT a.artist_id, a.display_name, COUNT(aa.artwork_id) AS artwork_count
FROM artists AS a
LEFT JOIN artwork_artists AS aa ON aa.artist_id = a.artist_id
GROUP BY a.artist_id, a.display_name
ORDER BY a.artist_id;

-- Q06 — коррелированный NOT EXISTS: произведения без активной реставрации
-- (PLANNED/IN_PROGRESS); завершённые и отменённые работы активными не считаются.
SELECT w.artwork_id, w.title
FROM artworks AS w
WHERE NOT EXISTS (
    SELECT 1 FROM restoration_works AS rw
    WHERE rw.artwork_id = w.artwork_id AND rw.status IN ('PLANNED', 'IN_PROGRESS')
)
ORDER BY w.artwork_id;

-- Q07 — чтение представления Q05; 7 авторов, включая автора с нулём работ.
SELECT artist_id, display_name, artwork_count
FROM v_artist_artwork_counts
ORDER BY artist_id;

-- P1 — финансовый отчёт по дате оформления заказа, не по дате визита;
-- сумма и число продаж исключают CANCELLED. Ожидаются строки за несколько дат.
SELECT order_date, ticket_kind, tariff_code, SUM(sold_ticket_count) AS sold_ticket_count,
       SUM(revenue_usd) AS revenue_usd
FROM v_ticket_daily_metrics
GROUP BY order_date, ticket_kind, tariff_code
ORDER BY order_date, ticket_kind, tariff_code;

-- P1b — фактические посещения по visit_date, виду услуги и тарифу; только
-- группы с USED-билетами, поэтому нулевые посещения не показываются.
SELECT visit_date, ticket_kind, tariff_code, SUM(attendance_count) AS attendance_count
FROM v_ticket_daily_metrics
GROUP BY visit_date, ticket_kind, tariff_code
HAVING SUM(attendance_count) > 0
ORDER BY visit_date, ticket_kind, tariff_code;

-- P2 — остаток = вместимость минус занятые места (ISSUED+USED, с нижней
-- границей 0); отдельно sale_available. CANCELLED места освобождает.
SELECT * FROM v_tour_availability WHERE session_id = @session_id;

-- P3 — последнее фактическое местонахождение; произведения без движения
-- остаются в выборке с неизвестным местом (NULL).
SELECT artwork_id, title, current_location_id, current_location_code, moved_at
FROM v_artwork_current_location ORDER BY artwork_id;

-- P4 — последнее зафиксированное состояние; работы без осмотра сохранены
-- с NULL-состоянием. При одинаковом времени побеждает больший report_id.
SELECT artwork_id, title, report_id, inspected_at, condition_grade
FROM v_artwork_latest_condition ORDER BY artwork_id;

-- P5 — подтверждённые/завершённые выставки, действующие на включительную дату.
-- Обычный admission-билет не связывается с выставкой.
SELECT exhibition_id, title, starts_on, ends_on, status
FROM exhibitions
WHERE status IN ('CONFIRMED', 'COMPLETED')
  AND starts_on <= @exhibition_date AND ends_on >= @exhibition_date
ORDER BY exhibition_id;

-- P6 — работы, чей плановый (а не фактический) интервал пересекает период.
-- Выбран planned_start/planned_end, потому что период может быть известен до
-- фактического старта; факт выполнения отражён отдельно статусом и timestamps.
SELECT restoration_id, artwork_id, work_type, planned_start, planned_end, status
FROM restoration_works
WHERE planned_start <= @period_end AND planned_end >= @period_start
  AND status <> 'CANCELLED'
ORDER BY planned_start, restoration_id;
