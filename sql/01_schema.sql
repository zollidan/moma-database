-- =============================================================================
-- 01_schema.sql — создание структуры базы данных
-- Проект: MoMA Database (учебная БД, MySQL 8.4, InnoDB, utf8mb4)
-- Источники: docs/02 (типы и поля), docs/03 (связи и целостность),
--            docs/05 (порядок реализации), models/relational/MoMA_v0.2.dbml.
-- Этот скрипт создаёт только таблицы и ограничения; он не удаляет объекты,
-- не загружает данные и не создаёт обычные поисковые индексы/прочие объекты.
-- =============================================================================

CREATE TABLE departments (
    department_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор отдела',
    name VARCHAR(150) NOT NULL COMMENT 'Название отдела',
    description TEXT NULL COMMENT 'Описание отдела',
    PRIMARY KEY (department_id),
    CONSTRAINT uq_departments_name UNIQUE (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Музейные подразделения, отвечающие за фонд';

CREATE TABLE classifications (
    classification_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор категории',
    name VARCHAR(150) NOT NULL COMMENT 'Наименование категории',
    description TEXT NULL COMMENT 'Описание категории',
    PRIMARY KEY (classification_id),
    CONSTRAINT uq_classifications_name UNIQUE (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Категории произведений искусства';

CREATE TABLE artists (
    artist_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор автора',
    moma_constituent_id BIGINT UNSIGNED NULL COMMENT 'Идентификатор автора в MoMA',
    display_name VARCHAR(300) NOT NULL COMMENT 'Отображаемое имя автора',
    biography TEXT NULL COMMENT 'Биография',
    nationality VARCHAR(150) NULL COMMENT 'Национальность',
    begin_year SMALLINT NULL COMMENT 'Год рождения или основания; 0 означает неизвестное значение источника',
    end_year SMALLINT NULL COMMENT 'Год смерти или прекращения; 0 означает неизвестное значение источника',
    gender VARCHAR(100) NULL COMMENT 'Пол или значение источника',
    wikidata_id VARCHAR(40) NULL COMMENT 'Идентификатор Wikidata',
    ulan_id VARCHAR(40) NULL COMMENT 'Идентификатор Getty ULAN',
    PRIMARY KEY (artist_id),
    CONSTRAINT uq_artists_moma_constituent_id UNIQUE (moma_constituent_id),
    CONSTRAINT chk_artists_year_order CHECK (
        begin_year IS NULL OR end_year IS NULL OR begin_year = 0 OR end_year = 0 OR begin_year <= end_year
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Авторы: физические лица, коллективы и организации';

CREATE TABLE locations (
    location_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор помещения',
    code VARCHAR(50) NOT NULL COMMENT 'Уникальный код помещения',
    name VARCHAR(150) NOT NULL COMMENT 'Наименование помещения',
    location_type VARCHAR(20) NOT NULL COMMENT 'Тип помещения: GALLERY, STORAGE или WORKSHOP',
    floor_number SMALLINT NULL COMMENT 'Номер этажа',
    capacity INT UNSIGNED NULL COMMENT 'Вместимость посетителей, если задана',
    PRIMARY KEY (location_id),
    CONSTRAINT uq_locations_code UNIQUE (code),
    CONSTRAINT chk_locations_type CHECK (location_type IN ('GALLERY', 'STORAGE', 'WORKSHOP')),
    CONSTRAINT chk_locations_capacity CHECK (capacity IS NULL OR capacity > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Логические пространства музея без закрытых адресов хранения';

CREATE TABLE employees (
    employee_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор сотрудника',
    employee_code VARCHAR(50) NOT NULL COMMENT 'Уникальный табельный номер',
    full_name VARCHAR(250) NOT NULL COMMENT 'Полное имя сотрудника',
    job_role VARCHAR(20) NOT NULL COMMENT 'Роль: REGISTRAR, CURATOR, GUIDE, CONSERVATOR, CASHIER или COORDINATOR',
    department_id BIGINT UNSIGNED NULL COMMENT 'Отдел сотрудника',
    is_active BOOLEAN NOT NULL DEFAULT 1 COMMENT 'Активность сотрудника',
    PRIMARY KEY (employee_id),
    CONSTRAINT uq_employees_employee_code UNIQUE (employee_code),
    CONSTRAINT chk_employees_job_role CHECK (job_role IN ('REGISTRAR', 'CURATOR', 'GUIDE', 'CONSERVATOR', 'CASHIER', 'COORDINATOR')),
    CONSTRAINT chk_employees_is_active CHECK (is_active IN (0, 1)),
    CONSTRAINT fk_employees_department_id_departments FOREIGN KEY (department_id)
        REFERENCES departments (department_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Сотрудники музея; одинарная профессиональная роль';

CREATE TABLE artworks (
    artwork_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор произведения',
    moma_object_id BIGINT UNSIGNED NULL COMMENT 'Идентификатор объекта MoMA',
    accession_number VARCHAR(150) NOT NULL COMMENT 'Инвентарный номер; не уникален',
    title VARCHAR(1000) NULL COMMENT 'Название; может отсутствовать в каталоге MoMA',
    department_id BIGINT UNSIGNED NOT NULL COMMENT 'Ответственный отдел',
    classification_id BIGINT UNSIGNED NOT NULL COMMENT 'Категория произведения',
    creation_date_text VARCHAR(250) NULL COMMENT 'Дата или период создания в исходном текстовом виде',
    medium TEXT NULL COMMENT 'Материал и техника',
    dimensions TEXT NULL COMMENT 'Размеры в исходном виде',
    height_cm DECIMAL(22,16) NULL COMMENT 'Высота в сантиметрах',
    width_cm DECIMAL(22,16) NULL COMMENT 'Ширина в сантиметрах',
    depth_cm DECIMAL(22,16) NULL COMMENT 'Глубина в сантиметрах',
    acquired_on DATE NULL COMMENT 'Дата поступления',
    credit_line TEXT NULL COMMENT 'Сведения о приобретении',
    is_cataloged BOOLEAN NULL COMMENT 'Признак каталогизации',
    source_url VARCHAR(1000) NULL COMMENT 'Ссылка на запись каталога',
    source_on_view VARCHAR(150) NULL COMMENT 'Метка публичного места показа из снимка; не журнал движения',
    source_kind VARCHAR(12) NOT NULL COMMENT 'Происхождение записи: MOMA или SYNTHETIC',
    PRIMARY KEY (artwork_id),
    CONSTRAINT uq_artworks_moma_object_id UNIQUE (moma_object_id),
    CONSTRAINT chk_artworks_height CHECK (height_cm IS NULL OR height_cm >= 0),
    CONSTRAINT chk_artworks_width CHECK (width_cm IS NULL OR width_cm >= 0),
    CONSTRAINT chk_artworks_depth CHECK (depth_cm IS NULL OR depth_cm >= 0),
    CONSTRAINT chk_artworks_is_cataloged CHECK (is_cataloged IS NULL OR is_cataloged IN (0, 1)),
    CONSTRAINT chk_artworks_source_kind CHECK (source_kind IN ('MOMA', 'SYNTHETIC')),
    CONSTRAINT chk_artworks_source_identity CHECK (
        (source_kind = 'MOMA' AND moma_object_id IS NOT NULL)
        OR (source_kind = 'SYNTHETIC' AND moma_object_id IS NULL
            AND title IS NOT NULL AND accession_number LIKE 'EDU-%')
    ),
    CONSTRAINT fk_artworks_department_id_departments FOREIGN KEY (department_id)
        REFERENCES departments (department_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artworks_classification_id_classifications FOREIGN KEY (classification_id)
        REFERENCES classifications (classification_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Каталожные произведения и явно обозначенные синтетические записи';

CREATE TABLE exhibitions (
    exhibition_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор выставки',
    title VARCHAR(300) NOT NULL COMMENT 'Название выставки',
    description TEXT NULL COMMENT 'Описание выставки',
    starts_on DATE NOT NULL COMMENT 'Дата начала (включительно)',
    ends_on DATE NOT NULL COMMENT 'Дата окончания (включительно)',
    status VARCHAR(20) NOT NULL COMMENT 'Статус: DRAFT, CONFIRMED, COMPLETED или CANCELLED',
    curator_id BIGINT UNSIGNED NOT NULL COMMENT 'Сотрудник-куратор',
    source_url VARCHAR(1000) NULL COMMENT 'Ссылка на публичное описание',
    PRIMARY KEY (exhibition_id),
    CONSTRAINT chk_exhibitions_dates CHECK (ends_on >= starts_on),
    CONSTRAINT chk_exhibitions_status CHECK (status IN ('DRAFT', 'CONFIRMED', 'COMPLETED', 'CANCELLED')),
    CONSTRAINT fk_exhibitions_curator_id_employees FOREIGN KEY (curator_id)
        REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Выставки с включительными границами дат';

CREATE TABLE museum_schedule (
    visit_date DATE NOT NULL COMMENT 'Дата календаря работы музея',
    is_open BOOLEAN NOT NULL COMMENT 'Открыт ли музей для обычных посещений',
    opens_at TIME NULL COMMENT 'Время открытия',
    closes_at TIME NULL COMMENT 'Время закрытия',
    note VARCHAR(300) NULL COMMENT 'Примечание к расписанию',
    PRIMARY KEY (visit_date),
    CONSTRAINT chk_museum_schedule_is_open CHECK (is_open IN (0, 1)),
    CONSTRAINT chk_museum_schedule_hours CHECK (
        (is_open = 1 AND opens_at IS NOT NULL AND closes_at IS NOT NULL
            AND opens_at >= '00:00:00' AND opens_at < '24:00:00'
            AND closes_at >= '00:00:00' AND closes_at < '24:00:00'
            AND opens_at < closes_at)
        OR (is_open = 0 AND opens_at IS NULL AND closes_at IS NULL)
    )
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Календарь работы музея с исключениями по датам';

CREATE TABLE tour_programs (
    program_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор программы',
    title VARCHAR(250) NOT NULL COMMENT 'Название программы',
    description TEXT NULL COMMENT 'Тематика или описание',
    tour_type VARCHAR(20) NOT NULL COMMENT 'Тип: COLLECTION, EXHIBITION или ARCHITECTURE',
    duration_min SMALLINT UNSIGNED NOT NULL COMMENT 'Нормативная длительность в минутах',
    default_language VARCHAR(20) NOT NULL COMMENT 'Язык по умолчанию',
    is_active BOOLEAN NOT NULL DEFAULT 1 COMMENT 'Активность программы',
    PRIMARY KEY (program_id),
    CONSTRAINT chk_tour_programs_type CHECK (tour_type IN ('COLLECTION', 'EXHIBITION', 'ARCHITECTURE')),
    CONSTRAINT chk_tour_programs_duration CHECK (duration_min > 0),
    CONSTRAINT chk_tour_programs_is_active CHECK (is_active IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Экскурсионные программы';

CREATE TABLE ticket_tariffs (
    tariff_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор тарифа',
    code VARCHAR(60) NOT NULL COMMENT 'Уникальный код версии тарифа',
    name VARCHAR(150) NOT NULL COMMENT 'Наименование тарифа',
    ticket_kind VARCHAR(20) NOT NULL COMMENT 'Вид услуги: ADMISSION или TOUR',
    visitor_category VARCHAR(40) NOT NULL COMMENT 'Категория посетителя',
    price_usd DECIMAL(10,2) NOT NULL COMMENT 'Цена в долларах США',
    valid_from DATE NOT NULL COMMENT 'Начало действия тарифа',
    valid_to DATE NULL COMMENT 'Последний день действия; NULL означает без заданного конца',
    is_active BOOLEAN NOT NULL DEFAULT 1 COMMENT 'Активность тарифа',
    PRIMARY KEY (tariff_id),
    CONSTRAINT uq_ticket_tariffs_code UNIQUE (code),
    CONSTRAINT chk_ticket_tariffs_kind CHECK (ticket_kind IN ('ADMISSION', 'TOUR')),
    CONSTRAINT chk_ticket_tariffs_price CHECK (price_usd >= 0),
    CONSTRAINT chk_ticket_tariffs_validity CHECK (valid_to IS NULL OR valid_to >= valid_from),
    CONSTRAINT chk_ticket_tariffs_is_active CHECK (is_active IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Версионируемые тарифы; историческая цена билета хранится отдельно';

CREATE TABLE orders (
    order_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор заказа',
    order_number VARCHAR(64) NOT NULL COMMENT 'Уникальный номер заказа',
    created_at DATETIME(6) NOT NULL COMMENT 'Дата и время оформления (местное время Нью-Йорка)',
    sales_channel VARCHAR(15) NOT NULL COMMENT 'Канал продажи: ONLINE или BOX_OFFICE',
    buyer_email VARCHAR(254) NULL COMMENT 'Электронная почта покупателя',
    PRIMARY KEY (order_id),
    CONSTRAINT uq_orders_order_number UNIQUE (order_number),
    CONSTRAINT chk_orders_sales_channel CHECK (sales_channel IN ('ONLINE', 'BOX_OFFICE'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Заказы; заказ с билетами создаётся одной транзакцией';

CREATE TABLE artwork_artists (
    artwork_id BIGINT UNSIGNED NOT NULL COMMENT 'Произведение',
    artist_id BIGINT UNSIGNED NOT NULL COMMENT 'Автор',
    author_order SMALLINT UNSIGNED NOT NULL COMMENT 'Позиция автора в записи',
    PRIMARY KEY (artwork_id, artist_id),
    CONSTRAINT uq_artwork_artists_artwork_id_author_order UNIQUE (artwork_id, author_order),
    CONSTRAINT chk_artwork_artists_author_order CHECK (author_order > 0),
    CONSTRAINT fk_artwork_artists_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artwork_artists_artist_id_artists FOREIGN KEY (artist_id)
        REFERENCES artists (artist_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Связь произведений с авторами и порядок авторства';

CREATE TABLE artwork_movements (
    movement_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор перемещения',
    artwork_id BIGINT UNSIGNED NOT NULL COMMENT 'Перемещаемое произведение',
    from_location_id BIGINT UNSIGNED NULL COMMENT 'Исходное помещение; NULL для первого движения',
    to_location_id BIGINT UNSIGNED NOT NULL COMMENT 'Помещение назначения',
    moved_at DATETIME(6) NOT NULL COMMENT 'Дата и время фактического перемещения',
    employee_id BIGINT UNSIGNED NOT NULL COMMENT 'Ответственный сотрудник',
    reason VARCHAR(255) NOT NULL COMMENT 'Основание перемещения',
    PRIMARY KEY (movement_id),
    CONSTRAINT uq_artwork_movements_artwork_id_moved_at UNIQUE (artwork_id, moved_at),
    CONSTRAINT fk_artwork_movements_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artwork_movements_from_location_id_locations FOREIGN KEY (from_location_id)
        REFERENCES locations (location_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artwork_movements_to_location_id_locations FOREIGN KEY (to_location_id)
        REFERENCES locations (location_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artwork_movements_employee_id_employees FOREIGN KEY (employee_id)
        REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Журнал фактических движений; текущая локация вычисляется по последней записи';

CREATE TABLE exhibition_locations (
    exhibition_id BIGINT UNSIGNED NOT NULL COMMENT 'Выставка',
    location_id BIGINT UNSIGNED NOT NULL COMMENT 'Зал, занимаемый выставкой',
    PRIMARY KEY (exhibition_id, location_id),
    CONSTRAINT fk_exhibition_locations_exhibition_id_exhibitions FOREIGN KEY (exhibition_id)
        REFERENCES exhibitions (exhibition_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_exhibition_locations_location_id_locations FOREIGN KEY (location_id)
        REFERENCES locations (location_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Залы, назначенные выставкам; GALLERY контролируется рабочей операцией';

CREATE TABLE exhibition_artworks (
    exhibition_id BIGINT UNSIGNED NOT NULL COMMENT 'Выставка',
    artwork_id BIGINT UNSIGNED NOT NULL COMMENT 'Экспонируемое произведение',
    location_id BIGINT UNSIGNED NOT NULL COMMENT 'Зал экспонирования внутри выставки',
    PRIMARY KEY (exhibition_id, artwork_id),
    CONSTRAINT fk_exhibition_artworks_exhibition_id_exhibitions FOREIGN KEY (exhibition_id)
        REFERENCES exhibitions (exhibition_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_exhibition_artworks_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_exhibition_artworks_exhibition_location
        FOREIGN KEY (exhibition_id, location_id)
        REFERENCES exhibition_locations (exhibition_id, location_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Состав выставок с назначением каждого произведения в её зал';

CREATE TABLE tour_sessions (
    session_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор сеанса',
    program_id BIGINT UNSIGNED NOT NULL COMMENT 'Экскурсионная программа',
    guide_id BIGINT UNSIGNED NOT NULL COMMENT 'Экскурсовод',
    visit_date DATE NOT NULL COMMENT 'Дата сеанса из календаря музея',
    starts_at TIME NOT NULL COMMENT 'Время начала',
    ends_at TIME NOT NULL COMMENT 'Время окончания',
    language_code VARCHAR(20) NOT NULL COMMENT 'Язык сеанса',
    access_mode VARCHAR(20) NOT NULL COMMENT 'Режим: REGULAR или PRIVATE',
    capacity SMALLINT UNSIGNED NOT NULL COMMENT 'Вместимость сеанса',
    status VARCHAR(20) NOT NULL COMMENT 'Статус: SCHEDULED, COMPLETED или CANCELLED',
    PRIMARY KEY (session_id),
    CONSTRAINT uq_tour_sessions_session_id_visit_date UNIQUE (session_id, visit_date),
    CONSTRAINT chk_tour_sessions_times CHECK (
        starts_at >= '00:00:00' AND starts_at < '24:00:00'
        AND ends_at >= '00:00:00' AND ends_at < '24:00:00'
        AND starts_at < ends_at
    ),
    CONSTRAINT chk_tour_sessions_access_mode CHECK (access_mode IN ('REGULAR', 'PRIVATE')),
    CONSTRAINT chk_tour_sessions_capacity CHECK (capacity > 0),
    CONSTRAINT chk_tour_sessions_status CHECK (status IN ('SCHEDULED', 'COMPLETED', 'CANCELLED')),
    CONSTRAINT fk_tour_sessions_program_id_tour_programs FOREIGN KEY (program_id)
        REFERENCES tour_programs (program_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tour_sessions_guide_id_employees FOREIGN KEY (guide_id)
        REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tour_sessions_visit_date_museum_schedule FOREIGN KEY (visit_date)
        REFERENCES museum_schedule (visit_date) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Экскурсионные сеансы; межстрочные проверки расписания выполняются транзакционно';

CREATE TABLE condition_reports (
    report_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор осмотра',
    artwork_id BIGINT UNSIGNED NOT NULL COMMENT 'Осмотренное произведение',
    inspector_id BIGINT UNSIGNED NOT NULL COMMENT 'Сотрудник-инспектор',
    inspected_at DATETIME(6) NOT NULL COMMENT 'Дата и время осмотра',
    condition_grade VARCHAR(20) NOT NULL COMMENT 'Состояние: GOOD, FAIR, POOR или CRITICAL',
    findings TEXT NOT NULL COMMENT 'Выявленные обстоятельства',
    recommendations TEXT NULL COMMENT 'Рекомендации',
    PRIMARY KEY (report_id),
    CONSTRAINT uq_condition_reports_report_id_artwork_id UNIQUE (report_id, artwork_id),
    CONSTRAINT chk_condition_reports_grade CHECK (condition_grade IN ('GOOD', 'FAIR', 'POOR', 'CRITICAL')),
    CONSTRAINT fk_condition_reports_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_condition_reports_inspector_id_employees FOREIGN KEY (inspector_id)
        REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='История осмотров; последнее известное состояние вычисляется отдельно';

CREATE TABLE restoration_works (
    restoration_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор реставрационной работы',
    artwork_id BIGINT UNSIGNED NOT NULL COMMENT 'Реставрируемое произведение',
    conservator_id BIGINT UNSIGNED NOT NULL COMMENT 'Ответственный реставратор',
    based_on_report_id BIGINT UNSIGNED NULL COMMENT 'Осмотр-основание того же произведения',
    work_type VARCHAR(150) NOT NULL COMMENT 'Вид реставрационных работ',
    description TEXT NOT NULL COMMENT 'Описание задания',
    planned_start DATE NOT NULL COMMENT 'Плановая дата начала',
    planned_end DATE NOT NULL COMMENT 'Плановая дата окончания',
    started_at DATETIME(6) NULL COMMENT 'Фактическое начало',
    finished_at DATETIME(6) NULL COMMENT 'Фактическое завершение',
    status VARCHAR(20) NOT NULL COMMENT 'Статус: PLANNED, IN_PROGRESS, COMPLETED или CANCELLED',
    result_notes TEXT NULL COMMENT 'Результат выполненных работ',
    PRIMARY KEY (restoration_id),
    CONSTRAINT chk_restoration_works_planned_dates CHECK (planned_end >= planned_start),
    CONSTRAINT chk_restoration_works_status CHECK (status IN ('PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED')),
    CONSTRAINT chk_restoration_works_runtime CHECK (
        (status = 'IN_PROGRESS' AND started_at IS NOT NULL AND finished_at IS NULL)
        OR (status = 'COMPLETED' AND started_at IS NOT NULL AND finished_at IS NOT NULL
            AND finished_at >= started_at AND result_notes IS NOT NULL AND CHAR_LENGTH(TRIM(result_notes)) > 0)
        OR (status IN ('PLANNED', 'CANCELLED') AND started_at IS NULL AND finished_at IS NULL)
    ),
    CONSTRAINT fk_restoration_works_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_restoration_works_conservator_id_employees FOREIGN KEY (conservator_id)
        REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_restoration_works_report_artwork
        FOREIGN KEY (based_on_report_id, artwork_id)
        REFERENCES condition_reports (report_id, artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Реставрационные работы; правила конфликтов с показами требуют транзакций';

CREATE TABLE tickets (
    ticket_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор билета',
    ticket_number VARCHAR(64) NOT NULL COMMENT 'Уникальный номер билета',
    order_id BIGINT UNSIGNED NOT NULL COMMENT 'Заказ билета',
    tariff_id BIGINT UNSIGNED NOT NULL COMMENT 'Применённый тариф',
    visit_date DATE NOT NULL COMMENT 'Дата посещения',
    session_id BIGINT UNSIGNED NULL COMMENT 'Сеанс экскурсии; NULL для обычного входа',
    paid_price_usd DECIMAL(10,2) NOT NULL COMMENT 'Зафиксированная цена билета в USD',
    status VARCHAR(15) NOT NULL COMMENT 'Статус: ISSUED, USED или CANCELLED',
    used_at DATETIME(6) NULL COMMENT 'Дата и время использования',
    cancelled_at DATETIME(6) NULL COMMENT 'Дата и время отмены',
    PRIMARY KEY (ticket_id),
    CONSTRAINT uq_tickets_ticket_number UNIQUE (ticket_number),
    CONSTRAINT chk_tickets_paid_price CHECK (paid_price_usd >= 0),
    CONSTRAINT chk_tickets_status CHECK (status IN ('ISSUED', 'USED', 'CANCELLED')),
    CONSTRAINT chk_tickets_state_timestamps CHECK (
        (status = 'ISSUED' AND used_at IS NULL AND cancelled_at IS NULL)
        OR (status = 'USED' AND used_at IS NOT NULL AND DATE(used_at) = visit_date AND cancelled_at IS NULL)
        OR (status = 'CANCELLED' AND used_at IS NULL AND cancelled_at IS NOT NULL)
    ),
    CONSTRAINT fk_tickets_order_id_orders FOREIGN KEY (order_id)
        REFERENCES orders (order_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tickets_tariff_id_ticket_tariffs FOREIGN KEY (tariff_id)
        REFERENCES ticket_tariffs (tariff_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tickets_visit_date_museum_schedule FOREIGN KEY (visit_date)
        REFERENCES museum_schedule (visit_date) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tickets_session_id_visit_date_tour_sessions FOREIGN KEY (session_id, visit_date)
        REFERENCES tour_sessions (session_id, visit_date) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Билеты с зафиксированной стоимостью и проверкой даты сеанса составным FK';
