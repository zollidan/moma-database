# Словарь данных — проект v0.2 (по результатам профилирования 16.12.2026)
19 таблиц: 16 сущностей + 3 таблицы разрешения M:N. Имена сущностей и атрибутов логической модели — русские; имена в реляционной модели — приведённые английские. Типы — предложения для MySQL InnoDB. NN = обязательно, NULL = необязательно, PK = первичный ключ, FK = внешний ключ, UQ = уникальность, AI = автоинкремент. BIGINT UNSIGNED для ID. Все FK имеют тип соответствующего PK. Даты/время операционные — местное время Нью-Йорка. BOOLEAN — логический домен 0/1 (CHECK). Статусы — VARCHAR + CHECK, не ENUM для переносимости. Технические строки кодов сравнивать с учётом регистра или нормализовать при импорте.

## 1. Музейный отдел — departments
Справочник подразделений, отвечающих за фонд.
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор отдела | department_id | BIGINT UNSIGNED | PK, AI |
| Название | name | VARCHAR(150) | NN, UQ |
| Описание | description | TEXT | NULL |

## 2. Автор — artists
Автор может быть физическим лицом, коллективом или организацией; имя не уникально.
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор автора | artist_id | BIGINT UNSIGNED | PK, AI |
| Идентификатор MoMA | moma_constituent_id | BIGINT UNSIGNED | NULL, UQ |
| Отображаемое имя | display_name | VARCHAR(300) | NN |
| Биография | biography | TEXT | NULL |
| Национальность | nationality | VARCHAR(150) | NULL |
| Год рождения/основания | begin_year | SMALLINT | NULL |
| Год смерти/прекращения | end_year | SMALLINT | NULL |
| Пол (как в источнике) | gender | VARCHAR(100) | NULL |
| Wikidata ID | wikidata_id | VARCHAR(40) | NULL |
| Getty ULAN ID | ulan_id | VARCHAR(40) | NULL |

Годы могут быть неизвестны; по профилю 0 является служебным значением отсутствующей даты (в том числе неизвестная дата окончания). Переводить 0 в NULL, не считать автоматически автора живым. Известные годы упорядочены begin_year <= end_year; для ненулевых пар CHECK. Сомнительные несовместимые значения не исправлять автоматически; журналировать.

## 3. Категория произведения — classifications
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор категории | classification_id | BIGINT UNSIGNED | PK, AI |
| Наименование | name | VARCHAR(150) | NN, UQ |
| Описание | description | TEXT | NULL |

## 4. Произведение искусства — artworks
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор произведения | artwork_id | BIGINT UNSIGNED | PK, AI |
| Идентификатор MoMA | moma_object_id | BIGINT UNSIGNED | NULL, UQ |
| Инвентарный номер | accession_number | VARCHAR(150) | NN, обычный индекс; НЕ UQ |
| Название | title | VARCHAR(1000) | NULL для MoMA, NN для SYNTHETIC |
| Отдел | department_id | BIGINT UNSIGNED | NN, FK departments |
| Категория | classification_id | BIGINT UNSIGNED | NN, FK classifications |
| Дата/период создания как текст | creation_date_text | VARCHAR(250) | NULL |
| Материал и техника | medium | TEXT | NULL |
| Размеры в исходном виде | dimensions | TEXT | NULL |
| Высота (см) | height_cm | DECIMAL(22,16) | NULL, >=0 |
| Ширина (см) | width_cm | DECIMAL(22,16) | NULL, >=0 |
| Глубина (см) | depth_cm | DECIMAL(22,16) | NULL, >=0 |
| Дата поступления | acquired_on | DATE | NULL |
| Сведения о приобретении | credit_line | TEXT | NULL |
| Каталогизировано | is_cataloged | BOOLEAN | NULL |
| Ссылка на каталог | source_url | VARCHAR(1000) | NULL |
| Публичное место показа из снимка | source_on_view | VARCHAR(150) | NULL; только справочная строка, не фактическое движение |
| Происхождение записи | source_kind | VARCHAR(12) | NN, MOMA/SYNTHETIC |
У MoMA запись о годе создания может содержать диапазон/текст. Не приводить её принудительно к DATE. Профиль CSV выявил 39 пустых названий, 4 названия длиннее 500 символов и один повтор инвентарного номера MR4606.30 у ObjectID 107303 и 460754. Сохранять обе записи без слияния, логировать повтор номера, уникальность обеспечивать по moma_object_id. Пустое название → NULL; отображаемое название «Без названия» формировать в запросе, не придумывать факт. Пустой регистрационный номер или некорректный ObjectID — reject, но в текущем снимке не обнаружены. Поле source_on_view содержит публичную метку показа именно на момент снимка, включая возможную PS1; не использовать его для автоматического построения исторического журнала. Отсутствующий отдел или класс допустимо нормализовать в явную справочную категорию «Unknown (source missing)» (не фактический отдел). MOMA требует moma_object_id; SYNTHETIC — без внешнего ID, синтетические инвентарные номера с префиксом EDU-.

## 5. Помещение — locations
Логические пространства; зал, хранилище, реставрационная мастерская. Не предоставляем реальные закрытые адреса хранения.
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | location_id | BIGINT UNSIGNED | PK, AI |
| Код помещения | code | VARCHAR(50) | NN, UQ |
| Наименование | name | VARCHAR(150) | NN |
| Тип | location_type | VARCHAR(20) | NN: GALLERY/STORAGE/WORKSHOP |
| Этаж | floor_number | SMALLINT | NULL |
| Вместимость посетителей | capacity | INT UNSIGNED | NULL, >0 если задана |

## 6. Сотрудник — employees
Тестовые сотрудники вымышлены. Упрощение: одна профессиональная роль.
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | employee_id | BIGINT UNSIGNED | PK, AI |
| Табельный номер | employee_code | VARCHAR(50) | NN, UQ |
| Имя | full_name | VARCHAR(250) | NN |
| Роль | job_role | VARCHAR(20) | NN: REGISTRAR/CURATOR/GUIDE/CONSERVATOR/CASHIER/COORDINATOR |
| Отдел | department_id | BIGINT UNSIGNED | NULL, FK departments |
| Активность | is_active | BOOLEAN | NN, default 1 |

## 7. Перемещение произведения — artwork_movements
Журнал только фактических движений. Текущее место = место назначения последней записи по moved_at, movement_id. Без движения место неизвестно. История не редактируется/не удаляется при обычном использовании.
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор перемещения | movement_id | BIGINT UNSIGNED | PK, AI |
| Произведение | artwork_id | BIGINT UNSIGNED | NN, FK artworks |
| Откуда | from_location_id | BIGINT UNSIGNED | NULL, FK locations |
| Куда | to_location_id | BIGINT UNSIGNED | NN, FK locations |
| Время | moved_at | DATETIME(6) | NN |
| Ответственный | employee_id | BIGINT UNSIGNED | NN, FK employees |
| Основание | reason | VARCHAR(255) | NN |
UQ(artwork_id,moved_at); from допускается NULL только для первого движения; иначе совпадает с текущим местом и отличается от назначения.

## 8. Выставка — exhibitions
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | exhibition_id | BIGINT UNSIGNED | PK, AI |
| Название | title | VARCHAR(300) | NN |
| Описание | description | TEXT | NULL |
| Начало | starts_on | DATE | NN |
| Окончание | ends_on | DATE | NN |
| Статус | status | VARCHAR(20) | NN: DRAFT/CONFIRMED/COMPLETED/CANCELLED |
| Куратор | curator_id | BIGINT UNSIGNED | NN, FK employees |
| Ссылка на публичное описание | source_url | VARCHAR(1000) | NULL |
Обе границы даты включительны; статус отражает этап жизненного цикла, «идёт сегодня» выводится по датам и статусу. Состав и даты утверждённой/завершённой выставки замораживаются, изменения требуют возврата в черновик до начала.

## 9. Экскурсионная программа — tour_programs
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | program_id | BIGINT UNSIGNED | PK, AI |
| Название | title | VARCHAR(250) | NN |
| Тематика/описание | description | TEXT | NULL |
| Тип программы | tour_type | VARCHAR(20) | NN: COLLECTION/EXHIBITION/ARCHITECTURE |
| Нормативная длительность (мин) | duration_min | SMALLINT UNSIGNED | NN, >0 |
| Язык по умолчанию | default_language | VARCHAR(20) | NN |
| Активность | is_active | BOOLEAN | NN, default 1 |

## 10. День работы музея — museum_schedule
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Дата | visit_date | DATE | PK |
| Открыт для обычных посещений | is_open | BOOLEAN | NN |
| Время открытия | opens_at | TIME | NULL |
| Время закрытия | closes_at | TIME | NULL |
| Примечание | note | VARCHAR(300) | NULL |
Если открыт — обе границы NN, opens_at < closes_at, в пределах суток. Если закрыт — обе NULL. Не используем только день недели: календарь фиксирует исключения.

## 11. Сеанс экскурсии — tour_sessions
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | session_id | BIGINT UNSIGNED | PK, AI |
| Программа | program_id | BIGINT UNSIGNED | NN, FK tour_programs |
| Экскурсовод | guide_id | BIGINT UNSIGNED | NN, FK employees |
| Дата сеанса | visit_date | DATE | NN, FK museum_schedule |
| Начало | starts_at | TIME | NN |
| Окончание | ends_at | TIME | NN |
| Язык | language_code | VARCHAR(20) | NN |
| Режим | access_mode | VARCHAR(20) | NN: REGULAR/PRIVATE |
| Вместимость | capacity | SMALLINT UNSIGNED | NN, >0 |
| Статус | status | VARCHAR(20) | NN: SCHEDULED/COMPLETED/CANCELLED |
starts_at < ends_at; интервалы [start,end), один день. UQ(session_id,visit_date) — для составного FK билета. REGULAR только внутри часов открытого музея; PRIVATE может быть вне обычных часов в открытый день (упрощение). Фактическую продолжительность определяет разность времён, а не дублирующая колонка.

## 12. Тариф — ticket_tariffs
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | tariff_id | BIGINT UNSIGNED | PK, AI |
| Код тарифа | code | VARCHAR(60) | NN, UQ |
| Наименование | name | VARCHAR(150) | NN |
| Вид услуги | ticket_kind | VARCHAR(20) | NN: ADMISSION/TOUR |
| Категория посетителя | visitor_category | VARCHAR(40) | NN |
| Цена USD | price_usd | DECIMAL(10,2) | NN, >=0 |
| Действует с даты | valid_from | DATE | NN |
| Действует до даты включительно | valid_to | DATE | NULL, >=valid_from |
| Активен | is_active | BOOLEAN | NN, default 1 |
Тарифы версионируются: новый код/запись при пересмотре цены. Срок проверяется на дату оформления заказа (по местному времени); цена уже оформленного билета хранится отдельно. Не моделируем подтверждение права на льготу.

## 13. Заказ — orders
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | order_id | BIGINT UNSIGNED | PK, AI |
| Номер заказа | order_number | VARCHAR(64) | NN, UQ |
| Оформлен | created_at | DATETIME(6) | NN |
| Канал продажи | sales_channel | VARCHAR(15) | NN: ONLINE/BOX_OFFICE |
| Электронная почта покупателя | buyer_email | VARCHAR(254) | NULL |
Первичный факт продажи фиксируется заказом, подтверждение оплаты вне scope. Сумма и статус заказа выводятся по билетам. Заказ и хотя бы один билет создаются в единой транзакции; пустой заказ не считается допустимым состоянием после commit.

## 14. Билет — tickets
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | ticket_id | BIGINT UNSIGNED | PK, AI |
| Номер билета | ticket_number | VARCHAR(64) | NN, UQ |
| Заказ | order_id | BIGINT UNSIGNED | NN, FK orders |
| Тариф | tariff_id | BIGINT UNSIGNED | NN, FK ticket_tariffs |
| Дата посещения | visit_date | DATE | NN, FK museum_schedule |
| Сеанс | session_id | BIGINT UNSIGNED | NULL |
| Фактическая цена USD | paid_price_usd | DECIMAL(10,2) | NN, >=0 |
| Статус | status | VARCHAR(15) | NN: ISSUED/USED/CANCELLED |
| Время использования | used_at | DATETIME(6) | NULL |
| Время отмены | cancelled_at | DATETIME(6) | NULL |
FK(session_id,visit_date) → tour_sessions(session_id,visit_date); для обычного билета session_id NULL. ADMISSION ↔ NULL; TOUR ↔ NN; тип выводится по тарифу. USED требует used_at и отсутствия cancelled_at; CANCELLED требует cancelled_at и отсутствия used_at; ISSUED — обе NULL. ISSUED/USED занимают место; CANCELLED освобождает. Стоимость отменённого билета сохраняется, в сумме выручки его исключаем (учебный полный возврат).

## 15. Осмотр произведения — condition_reports
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | report_id | BIGINT UNSIGNED | PK, AI |
| Произведение | artwork_id | BIGINT UNSIGNED | NN, FK artworks |
| Реставратор | inspector_id | BIGINT UNSIGNED | NN, FK employees |
| Дата и время осмотра | inspected_at | DATETIME(6) | NN |
| Состояние | condition_grade | VARCHAR(20) | NN: GOOD/FAIR/POOR/CRITICAL |
| Описание | findings | TEXT | NN |
| Рекомендации | recommendations | TEXT | NULL |
UQ(report_id,artwork_id) служит для составной ссылки из реставрации; состояние произведения выводится по последнему осмотру.

## 16. Реставрационная работа — restoration_works
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Идентификатор | restoration_id | BIGINT UNSIGNED | PK, AI |
| Произведение | artwork_id | BIGINT UNSIGNED | NN, FK artworks |
| Ответственный | conservator_id | BIGINT UNSIGNED | NN, FK employees |
| Исходный осмотр | based_on_report_id | BIGINT UNSIGNED | NULL |
| Вид работ | work_type | VARCHAR(150) | NN |
| Описание задания | description | TEXT | NN |
| Плановая дата начала | planned_start | DATE | NN |
| Плановая дата окончания | planned_end | DATE | NN, >= planned_start |
| Фактическое начало | started_at | DATETIME(6) | NULL |
| Фактическое завершение | finished_at | DATETIME(6) | NULL |
| Статус | status | VARCHAR(20) | NN: PLANNED/IN_PROGRESS/COMPLETED/CANCELLED |
| Результат | result_notes | TEXT | NULL |
FK(based_on_report_id,artwork_id) → condition_reports(report_id,artwork_id). IN_PROGRESS требует started_at и NULL finished_at; COMPLETED требует оба времени, finished_at >= started_at, непустой результат; PLANNED/CANCELLED не имеют фактических времён в учебной модели. Отмена допустима лишь до начала; это осознанное упрощение.

## 17. Авторство — artwork_artists
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Произведение | artwork_id | BIGINT UNSIGNED | PK(1), FK artworks |
| Автор | artist_id | BIGINT UNSIGNED | PK(2), FK artists |
| Позиция автора в записи | author_order | SMALLINT UNSIGNED | NN, >0 |
UQ(artwork_id,author_order). Нулевая связность допустима при неизвестном авторстве; не создаём вымышленных авторов. Порядок задаётся при импорте.

## 18. Размещение выставки — exhibition_locations
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Выставка | exhibition_id | BIGINT UNSIGNED | PK(1), FK exhibitions |
| Зал | location_id | BIGINT UNSIGNED | PK(2), FK locations |
Только тип GALLERY. В этом учебном варианте допускается совместное использование зала разными выставками, если они не используют одно произведение одновременно. Не моделируем план зала и его отдельные зоны.

## 19. Состав выставки — exhibition_artworks
| Логическое имя | Столбец | Тип | Ограничения |
|---|---|---|---|
| Выставка | exhibition_id | BIGINT UNSIGNED | PK(1), FK exhibitions |
| Произведение | artwork_id | BIGINT UNSIGNED | PK(2), FK artworks |
| Зал экспонирования | location_id | BIGINT UNSIGNED | NN |
FK(exhibition_id,location_id) → exhibition_locations(exhibition_id,location_id). Один объект появляется один раз в конкретной выставке, в выбранном зале.

## Производные данные (не дополнительные таблицы)
- v_artwork_current_location: последнее движение (ROW_NUMBER по artwork_id и moved_at DESC), LEFT JOIN к artworks.
- v_artwork_latest_condition: последний осмотр (аналогично).
- v_tour_availability: capacity минус число ISSUED/USED билетов.
- v_order_summary: число билетов, сумма неотменённых, статус из совокупности билетов.
Имена представлений предварительные; для зачёта достаточно минимум одного VIEW, дополнительные по потребности.
