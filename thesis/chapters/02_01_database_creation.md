# Глава 2. Реализация базы данных

## 2.1. Создание объектов базы данных

### Среда и порядок развёртывания

Схема `moma` развёрнута на MySQL Community 8.4.13 (InnoDB, `utf8mb4`); сценарии исполнены клиентом `mysql` [@mysql_acid, разд. 6.5.1; @docker_compose]. `compose.yaml` задаёт образ `mysql:8.4`, локальный порт на `127.0.0.1` и постоянный том MySQL. База и рабочая учётная запись создаются при инициализации контейнера из его параметров.

`deploy.sh` и `deploy.ps1` принимают каталог CSV либо ищут файлы в `collection/` и `data/raw/`. Перед запуском проверяются заголовки, корректность CSV в UTF-8 и отсутствие указателей Git LFS; при отсутствии `.env` создаётся конфигурация со случайными паролями. После проверки подключения пустая схема заполняется в порядке `01_schema → 06_seed → 03_views → 04_triggers → 05_procedures → 02_indexes`; затем в отдельном контейнере запускается импортёр. При повторном развёртывании скрипты сверяют имена таблиц, контрольные учебные записи и наличие ожидаемых объектов; на распознанной схеме повторяется импорт, а при неполной структуре работа останавливается. Миграция схемы не предусмотрена [@moma_project].

В таблице 47 файлы расположены по зависимостям. `06_seed.sql` выполняется до установки T01, поскольку триггер отклонил бы исторические использованные и отменённые билеты. Пакеты выборок и проверок не входят в штатное развёртывание.

Table: Таблица 47 — Назначение SQL-сценариев

| SQL-файл | Назначение | Создаваемые объекты |
|---|---|---|
| `01_schema.sql` | Установка физической схемы | 19 таблиц, первичные и внешние ключи, ограничения `UNIQUE` и `CHECK` |
| `06_seed.sql` | Начальное заполнение учебного стенда | Учебные строки в 19 таблицах |
| `03_views.sql` | Единое описание производных результатов | 6 представлений |
| `04_triggers.sql` | Контроль выдачи и обновления билетов | 2 триггера |
| `05_procedures.sql` | Выполнение связанных операций | 5 хранимых процедур |
| `02_indexes.sql` | Поддержка точечного поиска | 2 неуникальных поисковых индекса |
| `07_queries.sql` | Параметры, демонстрационные и аналитические выборки | Постоянные объекты не создаются |
| `08_tests.sql` | Функциональные и граничные проверки | Служебные процедуры и испытательные записи |
| `09_business_rules_tests.sql` | Проверка действия правил при прямой записи | Временные для прогона служебные процедуры и данные на стенде `moma_audit` |

### Реализация таблиц

В `departments` первичный ключ идентифицирует запись, а уникальность названия позволяет импортёру однозначно сопоставлять подразделения по имени.

```sql
CREATE TABLE departments (
    department_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'Идентификатор отдела',
    name VARCHAR(150) NOT NULL COMMENT 'Название отдела',
    description TEXT NULL COMMENT 'Описание отдела',
    PRIMARY KEY (department_id),
    CONSTRAINT uq_departments_name UNIQUE (name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
  COMMENT='Музейные подразделения, отвечающие за фонд';
```

На рисунке 3 предусмотрено подтверждение создания справочника.

::: {#fig-ddl-departments}
Место вставки: `../assets/screenshots/03-ddl-departments.png`.

Рисунок 3 — Создание справочника подразделений
:::

В `artworks` ограничение `CHECK` требует идентификатор MoMA у импортированной карточки и учебный префикс `EDU-` у синтетической. `UNIQUE` задано для идентификатора MoMA. Внешние ключи с `RESTRICT` защищают используемые значения справочников от удаления или изменения ключа [@mysql_acid, раздел «CREATE TABLE Statement»].

```sql
    CONSTRAINT uq_artworks_moma_object_id UNIQUE (moma_object_id),
```

```sql
    CONSTRAINT chk_artworks_source_identity CHECK (
        (source_kind = 'MOMA' AND moma_object_id IS NOT NULL)
        OR (source_kind = 'SYNTHETIC' AND moma_object_id IS NULL
            AND title IS NOT NULL AND accession_number LIKE 'EDU-%')
    ),
    CONSTRAINT fk_artworks_department_id_departments FOREIGN KEY (department_id)
        REFERENCES departments (department_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artworks_classification_id_classifications FOREIGN KEY (classification_id)
        REFERENCES classifications (classification_id) ON DELETE RESTRICT ON UPDATE RESTRICT
```

На рисунке 4 предусматривается создание таблицы карточек с проверкой источника записи.

::: {#fig-ddl-artworks}
Место вставки: `../assets/screenshots/04-ddl-artworks.png`.

Рисунок 4 — Создание таблицы произведений и проверка происхождения карточки
:::

В `artwork_artists` первичный ключ запрещает повтор пары «произведение — автор», а другой составной ключ уникальности запрещает назначение одной позиции двум авторам одной работы. Внешние ключи не допускают строку авторства без существующего автора или работы. Структурный результат предусмотрен на рисунке 5.

```sql
    PRIMARY KEY (artwork_id, artist_id),
    CONSTRAINT uq_artwork_artists_artwork_id_author_order UNIQUE (artwork_id, author_order),
    CONSTRAINT chk_artwork_artists_author_order CHECK (author_order > 0),
    CONSTRAINT fk_artwork_artists_artwork_id_artworks FOREIGN KEY (artwork_id)
        REFERENCES artworks (artwork_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_artwork_artists_artist_id_artists FOREIGN KEY (artist_id)
        REFERENCES artists (artist_id) ON DELETE RESTRICT ON UPDATE RESTRICT
```

::: {#fig-ddl-artwork-artists}
Место вставки: `../assets/screenshots/05-ddl-artwork-artists.png`.

Рисунок 5 — Создание ассоциативной таблицы авторства
:::

В `tickets` обязательная дата посещения дополнительно участвует в составной ссылке: билет с указанным сеансом не может иметь отличную от него дату. Для билета без сеанса работает прямая ссылка на календарь. Проверка состояния регулирует сочетание полей одной записи, а допустимость перехода решает триггер при обновлении. На рисунке 6 предусмотрена демонстрация соответствующего DDL.

```sql
    CONSTRAINT chk_tickets_state_timestamps CHECK (
        (status = 'ISSUED' AND used_at IS NULL AND cancelled_at IS NULL)
        OR (status = 'USED' AND used_at IS NOT NULL AND DATE(used_at) = visit_date AND cancelled_at IS NULL)
        OR (status = 'CANCELLED' AND used_at IS NULL AND cancelled_at IS NOT NULL)
    ),
```

```sql
    CONSTRAINT fk_tickets_visit_date_museum_schedule FOREIGN KEY (visit_date)
        REFERENCES museum_schedule (visit_date) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_tickets_session_id_visit_date_tour_sessions FOREIGN KEY (session_id, visit_date)
        REFERENCES tour_sessions (session_id, visit_date) ON DELETE RESTRICT ON UPDATE RESTRICT
```

::: {#fig-ddl-tickets}
Место вставки: `../assets/screenshots/06-ddl-tickets.png`.

Рисунок 6 — Создание таблицы билетов с составной ссылкой на сеанс
:::

На рисунках 4–6 выделяются фрагменты соответствующих команд `CREATE TABLE`. Домены реализованы типами столбцов, обязательностью значений и ограничениями `CHECK`; отдельных объектов `CREATE DOMAIN` в схеме нет. Полные исполняемые определения относятся к [приложению А](#appendix-a).

### Индексы и планы выполнения

Индекс предоставляет оптимизатору дополнительный способ доступа к строкам. Выбор способа доступа зависит от оценок селективности и стоимости операций [@silberschatz_2019, гл. 14–16].

`ix_artists_display_name` поддерживает поиск по имени автора в Q01 и Q02, `ix_artworks_accession_number` — по инвентарному номеру. Оба индекса неуникальны. InnoDB обслуживает внешний ключ индексом с нужными ведущими столбцами [@mysql_acid, раздел «FOREIGN KEY Constraints»]. Поиск связей от автора использует `fk_artwork_artists_artist_id_artists`: в первичном ключе `(artwork_id, artist_id)` автор стоит вторым.

Фактические планы `EXPLAIN` на рабочей базе приведены в таблице 48. Для сравнения выполнены версии тех же запросов с `IGNORE INDEX` для соответствующего поискового индекса. Это сравнение планов на одном срезе, без изменения схемы. Поле `rows` — оценка оптимизатора, а не число возвращённых строк или измеренное время выполнения [@mysql_acid, разд. 10.8.2].

Table: Таблица 48 — Сравнение планов доступа при наличии и исключении поискового индекса

| Выборка и таблица плана | С выбранным поисковым индексом | С `IGNORE INDEX` |
|---|---|---|
| Q02, имя `EDU Artist Ada North`, `artists` | `ref`, `ix_artists_display_name`, `rows = 1` | `ALL`, без ключа, `rows = 15726` |
| Поиск `accession_number = '472.1941'`, `artworks` | `ref`, `ix_artworks_accession_number`, `rows = 1` | `ALL`, без ключа, `rows = 164788` |

В Q02 для ассоциативной таблицы остался доступ `ref` по идентификатору автора, для `artworks` — `eq_ref` по первичному ключу. Сортировка результата по `artwork_id` не исчезла. Поэтому наблюдение подтверждает изменение способа поиска, но не даёт количественной оценки ускорения.

### Права доступа и инвентаризация схемы

На стенде `CURRENT_ROLE()` вернула `NONE`, а `SHOW GRANTS` подтвердил `ALL PRIVILEGES` для `moma@%` в пределах `moma.*`. Процедуры используют `SQL SECURITY DEFINER`; прямой DML рабочей учётной записи остаётся доступен. Раздельные роли администратора, загрузчика, оператора и аналитика пока предложены только в аудите.

Запросы к `information_schema` подтвердили 19 базовых таблиц, 134 столбца без учёта представлений, 19 PK, 27 FK, 13 `UNIQUE`, 35 `CHECK`, 6 представлений, 2 триггера и 5 процедур. Метаданные получены запросами чтения к рабочей базе, а демонстрации записи проведены на отдельных стендах.
