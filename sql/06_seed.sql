-- =============================================================================
-- 06_seed.sql — учебные синтетические данные для MySQL 8.4
-- Требует только что созданную пустую схему из sql/01_schema.sql.
-- Не является импортом MoMA; внешние CSV загружаются отдельно.
--
-- Установка: выполнить после 01_schema.sql и до 04_triggers.sql/05_procedures.sql.
-- В частности, T01 требует начальное состояние ISSUED и может отвергать
-- исторические USED/CANCELLED строки ниже. Seed хранит их как историю только
-- до установки T01; не запускать повторно поверх заполненной базы.
-- Все даты здесь фиксированы для воспроизводимой выборки; демонстрации,
-- зависящие от CURRENT_DATE/CURRENT_TIMESTAMP, создают свежие записи отдельно.
-- Запускать mysql в batch-режиме без --force, например:
--   mysql --batch --database=moma < sql/06_seed.sql
-- Заказы, билеты, контакты, сотрудники, движения, осмотры, реставрации,
-- выставки и расписание полностью синтетические. Контакты вымышленные *.test.
-- Минимум 7 строк во всех 19 таблицах; все записи синтетические (включая
-- справочники и работы). Изменения атомарны; ошибки SQL должны прерывать запуск.
-- =============================================================================

START TRANSACTION;

INSERT INTO departments (department_id, name, description) VALUES
(1,'EDU-Paintings','Учебный отдел живописи'),
(2,'EDU-Sculpture','Учебный отдел скульптуры'),
(3,'EDU-Photography','Учебный отдел фотографии'),
(4,'EDU-Design','Учебный отдел дизайна'),
(5,'EDU-Prints','Учебный отдел графики'),
(6,'EDU-Media','Учебный отдел медиаискусства'),
(7,'EDU-Textiles','Учебный отдел текстиля');

INSERT INTO classifications (classification_id, name, description) VALUES
(1,'EDU-Painting','Синтетическая классификация: живопись'),
(2,'EDU-Sculpture','Синтетическая классификация: скульптура'),
(3,'EDU-Photograph','Синтетическая классификация: фотография'),
(4,'EDU-Design object','Синтетическая классификация: дизайн'),
(5,'EDU-Print','Синтетическая классификация: графика'),
(6,'EDU-Video','Синтетическая классификация: видео'),
(7,'EDU-Textile','Синтетическая классификация: текстиль');

INSERT INTO artists (artist_id, display_name, biography, nationality, begin_year, end_year, gender) VALUES
(1,'EDU Artist Ada North','Вымышленная авторка; учебная биография.','Synthetic',1978,NULL,'Female'),
(2,'EDU Artist Bram Vale','Вымышленный автор; учебная биография.','Synthetic',1981,NULL,'Male'),
(3,'EDU Artist Cy Rowan','Вымышленный автор; учебная биография.','Synthetic',1972,NULL,'Non-binary'),
(4,'EDU Collective Delta','Вымышленный коллектив.','Synthetic',2001,NULL,NULL),
(5,'EDU Artist Eli Moss','Вымышленный автор; учебная биография.','Synthetic',1968,NULL,'Male'),
(6,'EDU Artist Faye Lin','Вымышленная авторка; учебная биография.','Synthetic',1990,NULL,'Female'),
(7,'EDU Artist Gale Reed','Вымышленный автор без связанных произведений.','Synthetic',1988,NULL,NULL);

INSERT INTO locations (location_id, code, name, location_type, floor_number, capacity) VALUES
(1,'EDU-GAL-01','EDU Gallery North','GALLERY',1,80),
(2,'EDU-GAL-02','EDU Gallery South','GALLERY',2,60),
(3,'EDU-GAL-03','EDU Gallery East','GALLERY',3,45),
(4,'EDU-STO-01','EDU Study Storage A','STORAGE',-1,NULL),
(5,'EDU-STO-02','EDU Study Storage B','STORAGE',-1,NULL),
(6,'EDU-WRK-01','EDU Conservation Studio A','WORKSHOP',-1,NULL),
(7,'EDU-WRK-02','EDU Conservation Studio B','WORKSHOP',-1,NULL);

INSERT INTO employees (employee_id, employee_code, full_name, job_role, department_id, is_active) VALUES
(1,'EDU-EMP-REG-01','Alex Example','REGISTRAR',1,1),
(2,'EDU-EMP-CUR-01','Casey Example','CURATOR',1,1),
(3,'EDU-EMP-GUIDE-01','Jordan Example','GUIDE',3,1),
(4,'EDU-EMP-GUIDE-02','Morgan Example','GUIDE',4,1),
(5,'EDU-EMP-CONS-01','Riley Example','CONSERVATOR',2,1),
(6,'EDU-EMP-CASH-01','Taylor Example','CASHIER',NULL,1),
(7,'EDU-EMP-COORD-01','Avery Example','COORDINATOR',NULL,1);

INSERT INTO artworks
(artwork_id, moma_object_id, accession_number, title, department_id, classification_id, creation_date_text, medium, dimensions, height_cm, width_cm, depth_cm, acquired_on, credit_line, is_cataloged, source_kind)
VALUES
(1,NULL,'EDU-ART-001','EDU: Tidal Geometry',1,1,'2020','Synthetic oil on canvas','40 × 50 cm',40,50,NULL,'2022-03-01','Synthetic teaching record',1,'SYNTHETIC'),
-- Повтор accession намеренный: разные локальные объекты могут делить номер (TC01).
(2,NULL,'EDU-ART-001','EDU: Quiet Circuit',1,1,'2021','Synthetic acrylic on canvas','30 × 40 cm',30,40,NULL,'2022-04-01','Synthetic teaching record',1,'SYNTHETIC'),
(3,NULL,'EDU-ART-003','EDU: Folded Current',2,2,'2019','Synthetic cast resin','25 × 18 × 12 cm',25,18,12,'2021-06-15','Synthetic teaching record',1,'SYNTHETIC'),
(4,NULL,'EDU-ART-004','EDU: Window Study',3,3,'2022','Synthetic archival print','20 × 25 cm',20,25,NULL,'2023-02-10','Synthetic teaching record',1,'SYNTHETIC'),
(5,NULL,'EDU-ART-005','EDU: Shared Horizon',4,4,'2023','Synthetic wood and aluminum','60 × 20 × 20 cm',60,20,20,'2023-09-01','Synthetic teaching record',1,'SYNTHETIC'),
(6,NULL,'EDU-ART-006','EDU: Blue Interval',5,5,'2024','Synthetic screenprint','28 × 22 cm',28,22,NULL,'2024-01-20','Synthetic teaching record',1,'SYNTHETIC'),
(7,NULL,'EDU-ART-007','EDU: Unplaced Signal',6,6,NULL,'Synthetic digital video',NULL,NULL,NULL,NULL,NULL,'Synthetic teaching record',0,'SYNTHETIC');

INSERT INTO exhibitions (exhibition_id, title, description, starts_on, ends_on, status, curator_id) VALUES
(1,'EDU: Tidal Forms','Учебный показ работ 1 и 2.','2026-12-01','2026-12-05','CONFIRMED',2),
(2,'EDU: Material Dialogues','Учебный показ скульптуры и дизайна.','2026-12-06','2026-12-10','CONFIRMED',2),
(3,'EDU: Light Studies','Учебный показ фотографии.','2026-12-11','2026-12-15','CONFIRMED',2),
(4,'EDU: Print Room','Учебный показ графики.','2026-12-16','2026-12-20','CONFIRMED',2),
(5,'EDU: Moving Image','Учебный показ медиаискусства.','2026-12-21','2026-12-25','CONFIRMED',2),
(6,'EDU: Future Proposal','Черновик без произведений; зал назначен для учебной демонстрации.','2027-02-01','2027-02-28','DRAFT',2),
(7,'EDU: Closed Chapter','Завершённый учебный показ.','2026-11-01','2026-11-30','COMPLETED',2);

INSERT INTO museum_schedule (visit_date, is_open, opens_at, closes_at, note) VALUES
('2026-12-17',1,'10:30','17:30','EDU open day'),
('2026-12-18',1,'10:30','17:30','EDU open day'),
('2026-12-19',1,'10:30','19:00','EDU late open day'),
('2026-12-20',1,'10:30','17:30','EDU open day'),
('2026-12-21',0,NULL,NULL,'EDU closed day'),
('2026-12-22',1,'10:30','17:30','EDU open day'),
('2026-12-23',0,NULL,NULL,'EDU closed day');

INSERT INTO tour_programs (program_id, title, description, tour_type, duration_min, default_language, is_active) VALUES
(1,'EDU Collection Highlights','Учебная обзорная экскурсия.','COLLECTION',60,'en',1),
(2,'EDU Exhibition Walk','Учебная прогулка по выставке.','EXHIBITION',45,'en',1),
(3,'EDU Architecture Loop','Учебный архитектурный маршрут.','ARCHITECTURE',50,'en',1),
(4,'EDU Collection Español','Учебная обзорная экскурсия на испанском.','COLLECTION',60,'es',1),
(5,'EDU Design Focus','Учебная экскурсия по дизайну.','COLLECTION',40,'en',1),
(6,'EDU Private Preview','Учебная частная экскурсия.','EXHIBITION',75,'en',1),
(7,'EDU Retired Route','Неактивная программа для проверки доступности.','ARCHITECTURE',30,'en',0);

INSERT INTO ticket_tariffs (tariff_id, code, name, ticket_kind, visitor_category, price_usd, valid_from, valid_to, is_active) VALUES
(1,'EDU-ADM-ADULT-2026','EDU Adult Admission','ADMISSION','ADULT',30.00,'2026-01-01',NULL,1),
(2,'EDU-ADM-STUDENT-2026','EDU Student Admission','ADMISSION','STUDENT',17.00,'2026-01-01',NULL,1),
(3,'EDU-ADM-FREE-2026','EDU Free Admission','ADMISSION','CHILD',0.00,'2026-01-01',NULL,1),
(4,'EDU-ADM-SENIOR-OLD','EDU Senior old version','ADMISSION','SENIOR',20.00,'2025-01-01','2025-12-31',0),
(5,'EDU-TOUR-ADULT-2026','EDU Adult Tour','TOUR','ADULT',12.00,'2026-01-01',NULL,1),
(6,'EDU-TOUR-STUDENT-2026','EDU Student Tour','TOUR','STUDENT',7.00,'2026-01-01',NULL,1),
(7,'EDU-TOUR-FREE-2026','EDU Complimentary Tour','TOUR','GUEST',0.00,'2026-01-01',NULL,1);

INSERT INTO orders (order_id, order_number, created_at, sales_channel, buyer_email) VALUES
(1,'EDU-ORD-001','2026-12-10 09:00:00','ONLINE','buyer001@example.test'),
(2,'EDU-ORD-002','2026-12-10 10:00:00','BOX_OFFICE',NULL),
(3,'EDU-ORD-003','2026-12-11 11:00:00','ONLINE','buyer003@example.test'),
(4,'EDU-ORD-004','2026-12-11 12:00:00','ONLINE','buyer004@example.test'),
(5,'EDU-ORD-005','2026-12-12 13:00:00','BOX_OFFICE',NULL),
(6,'EDU-ORD-006','2026-12-12 14:00:00','ONLINE','buyer006@example.test'),
(7,'EDU-ORD-007','2026-12-13 15:00:00','ONLINE','buyer007@example.test');

INSERT INTO artwork_artists (artwork_id, artist_id, author_order) VALUES
(1,1,1),(2,1,1),(3,2,1),(4,3,1),(5,4,1),(5,5,2),(6,6,1);

INSERT INTO artwork_movements (movement_id, artwork_id, from_location_id, to_location_id, moved_at, employee_id, reason) VALUES
(1,1,NULL,4,'2026-10-01 09:00:00',1,'EDU initial registration'),
(2,1,4,1,'2026-11-01 09:00:00',1,'EDU exhibition installation'),
(3,2,NULL,4,'2026-10-02 09:00:00',1,'EDU initial registration'),
(4,2,4,1,'2026-11-02 09:00:00',1,'EDU exhibition installation'),
(5,3,NULL,5,'2026-10-03 09:00:00',1,'EDU initial registration'),
(6,3,5,2,'2026-11-03 09:00:00',1,'EDU exhibition installation'),
(7,5,NULL,4,'2026-10-05 09:00:00',1,'EDU initial registration'),
(8,4,NULL,5,'2026-10-04 09:00:00',1,'EDU initial registration'),
(9,4,5,3,'2026-11-01 08:00:00',1,'EDU installation for completed exhibition 7');

INSERT INTO exhibition_locations (exhibition_id, location_id) VALUES
(1,1),(2,2),(3,3),(4,1),(5,2),(7,3),(6,1);

INSERT INTO exhibition_artworks (exhibition_id, artwork_id, location_id) VALUES
(1,1,1),(1,2,1),(2,3,2),(2,5,2),(3,4,3),(4,6,1),(5,7,2),(7,4,3);

INSERT INTO tour_sessions (session_id, program_id, guide_id, visit_date, starts_at, ends_at, language_code, access_mode, capacity, status) VALUES
(1,1,3,'2026-12-17','11:00','12:00','en','REGULAR',4,'SCHEDULED'),
(2,2,4,'2026-12-17','13:00','13:45','en','REGULAR',8,'SCHEDULED'),
(3,3,3,'2026-12-18','11:00','11:50','en','REGULAR',10,'SCHEDULED'),
(4,4,4,'2026-12-18','14:00','15:00','es','REGULAR',6,'SCHEDULED'),
(5,5,3,'2026-12-19','11:00','11:40','en','REGULAR',12,'SCHEDULED'),
(6,6,4,'2026-12-20','09:00','10:15','en','PRIVATE',5,'SCHEDULED'),
(7,7,3,'2026-12-22','15:00','15:30','en','REGULAR',4,'CANCELLED');

INSERT INTO condition_reports (report_id, artwork_id, inspector_id, inspected_at, condition_grade, findings, recommendations) VALUES
(1,1,5,'2026-09-01 10:00:00','GOOD','EDU visual inspection; no observed change.','Continue routine monitoring.'),
(2,1,5,'2026-11-01 10:00:00','FAIR','EDU synthetic scenario: small surface abrasion noted.','Schedule controlled conservation review.'),
(3,2,5,'2026-09-02 10:00:00','GOOD','EDU visual inspection; stable surface.','Routine monitoring.'),
(4,3,5,'2026-09-03 10:00:00','POOR','EDU synthetic scenario: join requires stabilization.','Stabilize join in workshop.'),
(5,4,5,'2026-09-04 10:00:00','GOOD','EDU visual inspection; print stable.','Review at next rotation.'),
(6,5,5,'2026-09-05 10:00:00','FAIR','EDU synthetic scenario: fastener shows wear.','Inspect mounting hardware.'),
(7,6,5,'2026-09-06 10:00:00','GOOD','EDU visual inspection; no observed change.','Routine monitoring.');

INSERT INTO restoration_works
(restoration_id, artwork_id, conservator_id, based_on_report_id, work_type, description, planned_start, planned_end, started_at, finished_at, status, result_notes)
VALUES
(1,1,5,2,'EDU surface consolidation','Synthetic treatment scenario; not a claim about a real object.','2026-11-10','2026-11-12','2026-11-10 09:00:00','2026-11-12 16:00:00','COMPLETED','EDU mock result: surface secured; documented for teaching.'),
(2,2,5,3,'EDU preventive review','Synthetic routine review scenario.','2026-12-01','2026-12-02',NULL,NULL,'PLANNED',NULL),
(3,3,5,4,'EDU join stabilization','Synthetic conservation scenario; exhibition 2 ended before treatment began.','2026-12-11','2026-12-20','2026-12-11 09:00:00',NULL,'IN_PROGRESS',NULL),
(4,4,5,5,'EDU mount review','Synthetic preventive check scenario.','2026-12-01','2026-12-03',NULL,NULL,'CANCELLED',NULL),
(5,5,5,6,'EDU hardware conservation','Synthetic conservation scenario; not a claim about a real object.','2026-11-20','2026-11-22','2026-11-20 09:00:00','2026-11-22 16:00:00','COMPLETED','EDU mock result: fastener replaced with inert teaching material.'),
(6,6,5,7,'EDU condition check','Synthetic preventive check scenario.','2026-12-10','2026-12-11',NULL,NULL,'PLANNED',NULL),
(7,7,5,NULL,'EDU media migration assessment','Synthetic media preservation planning scenario.','2027-01-10','2027-01-15',NULL,NULL,'PLANNED',NULL);

INSERT INTO tickets
(ticket_id, ticket_number, order_id, tariff_id, visit_date, session_id, paid_price_usd, status, used_at, cancelled_at)
VALUES
(1,'EDU-TKT-001',1,1,'2026-12-17',NULL,30.00,'ISSUED',NULL,NULL),
(2,'EDU-TKT-002',1,2,'2026-12-17',NULL,17.00,'ISSUED',NULL,NULL),
(3,'EDU-TKT-003',2,5,'2026-12-17',1,12.00,'ISSUED',NULL,NULL),
(4,'EDU-TKT-004',3,3,'2026-12-18',NULL,0.00,'ISSUED',NULL,NULL),
(5,'EDU-TKT-005',4,6,'2026-12-18',4,7.00,'ISSUED',NULL,NULL),
(6,'EDU-TKT-006',6,1,'2026-12-19',NULL,30.00,'USED','2026-12-19 12:00:00',NULL),
(7,'EDU-TKT-007',7,5,'2026-12-17',1,12.00,'CANCELLED',NULL,'2026-12-14 10:00:00'),
(8,'EDU-TKT-008',5,3,'2026-12-17',NULL,0.00,'ISSUED',NULL,NULL);

COMMIT;
