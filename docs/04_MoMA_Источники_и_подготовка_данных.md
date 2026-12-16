# Источники и план подготовки данных
Дата обращения: 16.12.2026. Ссылки проверены по открытым материалам; текущие цены и часы могут меняться. Версия 0.2: файлы скачаны и профилированы; фактические показатели и SHA-256 в отчёте 06. Импорт в MySQL ещё не выполнялся.

## 1. Первичные источники
| Код | Источник | URL | Для чего |
|---|---|---|---|
| S1 | MoMA Collection Data (README, Artists.csv, Artworks.csv, CC0) | https://github.com/MuseumofModernArt/collection | Атрибуты фонда, авторы, зарубежные ID, лицензия |
| S2 | MoMA Collections Management Policy, 04.06.2024, 12 стр. | https://www.moma.org/momaorg/shared/pdfs/docs/about/Collections-Management-2024-Policy-06-04-2024.pdf | Регистрация поступления, идентификация, движение, состояние, консервация, история |
| S3 | Locations and hours / Visitor FAQ | https://www.moma.org/visit/ ; https://www.moma.org/visit/tips | Тарифы, календарь, правила обычного входа и бесплатных билетов |
| S4 | Book a tour, Adult group reservation | https://www.moma.org/visit/tours/ ; https://www.moma.org/visit/tours/adultform | Типы экскурсий, разные языки, групповые заявки, специальные часы |
| S5 | Galleries and exhibitions / Press kits | https://www.moma.org/calendar/exhibitions ; https://press.moma.org/exhibitions/ | Даты и названия выставок |
| S6 | Билетный интерфейс MoMA | https://visit.moma.org/select | Выбор даты и количества билетов разных тарифов |
| S7 | Карточка The Starry Night | https://www.moma.org/collection/works/79802 | Контрольное сопоставление образца с открытым каталогом |
| S8 | MoMA Conservation | https://www.moma.org/research/conservation/ | Функции реставрационного подразделения |
| S9 | Лицензия CC0 1.0 | https://creativecommons.org/publicdomain/zero/1.0/ | Правила использования опубликованных метаданных |
| S10 | Методические рекомендации РЭУ им. Г. В. Плеханова по дисциплине «Современные технологии разработки баз данных», 2025 | БД_Метод_указ_по_курсовой_работе_СТРБД.docx (разделы 7.1–7.4, 9, 11) | Обязательные этапы/структура работы |

Отдельные URL в одной строке — отдельные источники при оформлении библиографии. Использовать факты из публичных материалов в пересказе со ссылками. Политика S2, разделы «Acquisitions», «Care of the Collections», «Records»: регистрационный номер, описание и место, история движения/выставок, фиксация осмотров и реставрации. Не утверждать, что из S2 известна физическая структура внутренней базы.

Для теоретической главы добавить и проверить перед сдачей (кандидаты, не все проверены в текущем сеансе): официальное руководство MySQL (https://dev.mysql.com/doc/), Oracle SQL Developer Data Modeler (https://www.oracle.com/database/sqldeveloper/technologies/sql-data-modeler/), DBeaver (https://dbeaver.com/docs/dbeaver/), Docker Compose (https://docs.docker.com/compose/), Codd E. F. A Relational Model of Data for Large Shared Data Banks (1970, DOI 10.1145/362384.362685), Chen P. P. The Entity-Relationship Model—Toward a Unified View of Data (1976, DOI 10.1145/320434.320440), учебные пособия по реляционным БД из списка методички. В финальном списке — не менее 15 релевантных источников с проверенными реквизитами, датой обращения/страницами и ссылками в тексте.

## 2. Что скачивать в будущем проекте
- Artists.csv: https://github.com/MuseumofModernArt/collection/blob/main/Artists.csv
- Artworks.csv: https://github.com/MuseumofModernArt/collection/blob/main/Artworks.csv
- Репозиторий использует Git LFS: после клонирования требуется получить фактические LFS-объекты, не указатели (либо скачать raw-данные).
- Зафиксировать commit SHA, дату, размер, SHA-256, число строк, заголовки и лицензию в манифесте. Если структура изменилась, актуализировать mapping до загрузки.
- Фактические размеры снимка от 16.12.2026: 161 042 work records (30 колонок), 16 023 artist records (9 колонок). Получено 176 884 валидных связей авторства из CSV. Физический импорт ещё не выполнен.
- Изображения не входят в лицензию набора. Храним текст и URL карточки, не копируем файлы изображений.

## 3. Предварительный mapping
Заголовки подтверждены фактически. Идентификаторы соавторов — список десятичных ID через запятую, без скобок, допускаем пробелы. Не соединять по имени.
| CSV | Поле источника | Целевое поле/отношение | Преобразование |
|---|---|---|---|
| Artists | ConstituentID | artists.moma_constituent_id | положительный ID, проверка уникальности |
| Artists | DisplayName | artists.display_name | trim, UTF-8 |
| Artists | ArtistBio | artists.biography | целиком; проверить точное имя |
| Artists | Nationality | artists.nationality | пустое→NULL |
| Artists | BeginDate, EndDate | begin_year, end_year | корректный год, неизвестное→NULL; спорные значения логировать |
| Artists | Gender | artists.gender | исходное значение, не угадывать |
| Artists | Wiki QID, ULAN | wikidata_id / ulan_id | идентификаторы как строка, проверить заголовки |
| Artworks | ObjectID | artworks.moma_object_id | уникальный внешний ID |
| Artworks | AccessionNumber | accession_number | исходный номер строкой, не число; повтор не означает дубль объекта |
| Artworks | Title | title | сохранить многоязычность; пустые названия → NULL; до 1000 символов |
| Artworks | ConstituentID | artwork_artists | разобрать список идентификаторов, lookup artists, сохранить порядок, убрать повтор одного ID с логированием |
| Artworks | Artist, ArtistBio | не переносить повторно | источник истины — Artists; использовать лишь для сверки |
| Artworks | Department | departments.name → department_id | уникальный справочник, нормализовать пробелы |
| Artworks | Classification | classifications.name → classification_id | аналогично |
| Artworks | Date | creation_date_text | сохранять строку, не парсить как строго DATE |
| Artworks | Medium | medium | пустое→NULL |
| Artworks | Dimensions | dimensions | сохранить исходный текст |
| Artworks | Height (cm), Width (cm), Depth (cm) | height_cm, width_cm, depth_cm | DECIMAL(22,16), неотрицательное, пустое→NULL |
| Artworks | DateAcquired | acquired_on | parse проверенного формата; непарсируемое в журнал |
| Artworks | CreditLine | credit_line | текст |
| Artworks | Cataloged | is_cataloged | Y/N→1/0; неизвестное→NULL |
| Artworks | URL | source_url | URL каталога; пустое→NULL |
| Artworks | OnView | source_on_view | справочный текст снимка, пустое→NULL; не создавать факты перемещений |
| Artworks | ImageURL, остальные размеры | не включать в v0.2 | зафиксировать осознанное исключение |
Синтетические записи каталога получают source_kind=SYNTHETIC; открытые работы MoMA — MOMA.

## 4. План загрузки и контроля
1. Сначала получить данные, прочитать заголовки и профиль (пропуски, уникальность ключей, распределение категорий, типы дат, наличие нескольких авторов). Хранить неизменный снимок вне БД и вне Git (если большой).
2. Импорт через отдельный Python-скрипт/CSV staging во временную/служебную область; парсер CSV должен поддерживать кавычки, запятые в тексте, многострочные значения. Не разбивать строки CSV вручную.
3. Нормализовать справочники, загрузить авторов, работы, авторство в порядке FK. При ошибках вместо придумывания значений записывать причины, ObjectID/ConstituentID в reject CSV. Для отсутствующего автора оставить произведение без связи, зарегистрировать несопоставленные ID.
4. Размеры не превращать в 0 при пропуске. При ошибках поля даты/размеров — сохранять NULL и предупреждение, исходная строка остаётся в raw-файле.
5. Если поле обязательное и невалидно — исключить строку из строгой таблицы или явно согласовать изменение модели. При повторе инвентарного номера с разными ObjectID сохранять обе записи и логировать; при конфликте ObjectID не перезаписывать без проверки.
6. Повторный запуск должен либо загружать чистую учебную БД, либо обновлять по внешнему ID идемпотентно; не дублировать данные. Не снимать FK для скрытия ошибок.
7. Отчёт загрузки: source_rows, imported_rows, rejected_rows, warnings, distinct_authors, linked_artworks, unmatched_constituent_ids, дата и checksum. Проверить raw=accepted+rejected и число связей с учётом множественного авторства.
8. Минимальная сдача возможна на выборке CSV; полный импорт после отладки. Контрольная выборка должна включать коллективное авторство, отсутствующего автора, неполные даты, разные категории и отделы.

## 5. Какие данные реальные, какие синтетические
| Таблица | Источник |
|---|---|
| departments, classifications | уникальные реальные значения CSV; Unknown и учебные дополнения маркируются в манифесте |
| artists, artworks, artwork_artists | MoMA CSV плюс отдельные синтетические фикстуры по необходимости |
| exhibitions | публичные названия/даты при однозначном подтверждении; тестовые выставки имеют название EDU-… |
| exhibition_artworks, exhibition_locations | синтетика, только при наличии подтверждения допустим реальный факт — не выдавать связи за реальные |
| locations, employees, artwork_movements | синтетические: обозначения EDU-…; не раскрывать реальные данные работников/закрытых помещений |
| museum_schedule | публичные часы и даты в выбранном периоде; прогнозы помечать синтетическими |
| ticket_tariffs | снимок публичных тарифов + отдельные учебные тарифы |
| tour_programs, tour_sessions | учебная модель по публичным типам экскурсий |
| orders, tickets, condition_reports, restoration_works | полностью синтетические, никогда не утверждать, что это продажи/работы MoMA |
Для смешанных справочников зафиксировать диапазон кодов/ID и происхождение в seed_manifest.md (формируется при реализации); название EDU-… или source_kind для работ. Не приписывать конкретному реальному произведению вымышленные повреждения как факт.

### Контрольная карточка реального объекта
The Starry Night — Van Gogh; MoMA ObjectID 79802, AccessionNumber 472.1941, ConstituentID 2206 (проверить по CSV), 1889; масло, холст; Painting; Painting & Sculpture. Источники: S7 и опубликованная таблица сравнения полей CSV (https://bielefeld-university-press.de/downloads/gasser-transformative-digital-collections-of-art-%28online%29.pdf, Table 10). Данные не считать фактической строкой локальной выгрузки до сверки.

### Пример публичных тарифов обычного входа (снимок на 16.12.2026, USD)
Adult 30, Senior (65+) 22, Visitor with disability 22, student 17, child ≤16 free, member free. Правила льгот могут требовать удостоверений и сопровождение; в учебной базе хранится категория, но проверка документов не реализуется. Цены не захардкоживать в процедуры; использовать строку справочника.
Для экскурсионных услуг можно взять учебные цены и явно маркировать их, так как реальные группы/тарифы содержат дополнительные правила минимального платежа.
