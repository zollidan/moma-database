# Приложение Е. Импорт открытых данных MoMA {#appendix-e .appendix .unnumbered}

## Исходные данные и преобразования {.unlisted .unnumbered}

Для импорта использован снимок открытого каталога MoMA от 16 декабря 2026 г. `Artists.csv` содержит 16 023 строки данных и 9 столбцов, `Artworks.csv` — 161 042 строки и 30 столбцов. Исходные файлы представлены в UTF-8 и опубликованы на условиях CC0 1.0 [@moma_collection; @cc_zero]. Заголовки и контрольные суммы снимка зафиксированы в манифесте импорта. CSV и изображения в приложение не включены.

В таблице 53 приведено соответствие полей актуальному загрузчику. Если для необязательного текстового атрибута в источнике нет значения, в базе сохраняется `NULL`.

Table: Таблица 53 — Преобразование полей CSV при импорте каталога

| Файл и исходные поля | Целевые атрибуты | Преобразование |
|---|---|---|
| `Artists.csv`: `ConstituentID` | `artists.moma_constituent_id` | Положительный внешний идентификатор. При повторе исключаются все строки с этим идентификатором. |
| `DisplayName`, `ArtistBio`, `Nationality`, `Gender` | `artists.display_name`, `biography`, `nationality`, `gender` | Имя обязательно; остальные поля переносятся при наличии. |
| `BeginDate`, `EndDate` | `artists.begin_year`, `end_year` | Приведение к году; нулевые значения считаются неизвестными, при обратном порядке оба года сбрасываются. |
| `Wiki QID`, `ULAN` | `artists.wikidata_id`, `ulan_id` | Строковые идентификаторы. |
| `Artworks.csv`: `ObjectID`, `AccessionNumber` | `artworks.moma_object_id`, `accession_number` | Внешний идентификатор проверяется на положительность и уникальность. Совпадающие инвентарные номера сохраняются у разных карточек. |
| `Title`, `Date`, `Medium`, `Dimensions`, `CreditLine` | `artworks.title`, `creation_date_text`, `medium`, `dimensions`, `credit_line` | Текстовые сведения; датировка создания сохраняется в исходной текстовой форме. |
| `Department`, `Classification` | `departments.name`, `classifications.name`; ссылки `artworks.department_id`, `classification_id` | Нормализация пробелов, поиск или добавление справочного значения; пропуск заменяется служебным значением. |
| `Height (cm)`, `Width (cm)`, `Depth (cm)` | `artworks.height_cm`, `width_cm`, `depth_cm` | Приведение числовых значений к `DECIMAL(22,16)`. |
| `DateAcquired`, `Cataloged` | `artworks.acquired_on`, `is_cataloged` | Дата поступления приводится к `DATE`; `Y/N` отображаются в `1/0`. |
| `URL`, `OnView` | `artworks.source_url`, `source_on_view` | Ссылка и отметка снимка. `OnView` не создаёт события перемещения. |
| `ConstituentID` в `Artworks.csv` | `artwork_artists.artwork_id`, `artist_id`, `author_order` | Список разбивается на отдельные идентификаторы; поддерживается исходный порядок сопоставленных авторов, повторы пропускаются. |
| `Artist`, `ArtistBio`, `Nationality`, `BeginDate`, `EndDate`, `Gender` в `Artworks.csv` | — | Не дублируются: сведения об авторах берутся из `Artists.csv`. |
| `ImageURL`, `Circumference (cm)`, `Diameter (cm)`, `Length (cm)`, `Weight (kg)`, `Seat Height (cm)`, `Duration (sec.)` | — | Не отображаются в атрибуты схемы. |
| Поле отсутствует в CSV | `artworks.source_kind` | Импортированным карточкам присваивается `MOMA`. |

## Фрагменты загрузчика {.unlisted .unnumbered}

Листинг Е.1 — Проверка внешних идентификаторов и полей, обязательных при загрузке

```python
    valid_artists = resolve_rows(
        artists, "Artists.csv", "ConstituentID", {"DisplayName": 300})
    valid_works = resolve_rows(
        artworks, "Artworks.csv", "ObjectID", {"AccessionNumber": 150})
```

Авторы записываются с обновлением по уникальному внешнему идентификатору. Локальный ключ остаётся прежним и используется при формировании авторства. Для произведений применяется тот же принцип сопоставления по внешнему идентификатору.

Листинг Е.2 — Пакетное обновление карточек авторов и получение локальных ключей

```python
        artist_sql = """INSERT INTO artists (moma_constituent_id,display_name,biography,nationality,begin_year,end_year,gender,wikidata_id,ulan_id)
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s) ON DUPLICATE KEY UPDATE
        display_name=VALUES(display_name),biography=VALUES(biography),nationality=VALUES(nationality),
        begin_year=VALUES(begin_year),end_year=VALUES(end_year),gender=VALUES(gender),wikidata_id=VALUES(wikidata_id),ulan_id=VALUES(ulan_id)"""
```

```python
        for i in range(0, len(artist_values), BATCH):
            cur.executemany(artist_sql, artist_values[i:i+BATCH])
        cur.execute("SELECT moma_constituent_id,artist_id FROM artists WHERE moma_constituent_id IS NOT NULL")
        artist_pk = dict(cur.fetchall())
```

Связи авторства обновляются только для публичных произведений из загружаемого снимка. Позиции присваиваются с единицы после исключения повторов и несопоставленных авторов.

Листинг Е.3 — Пересоздание связей авторства и фиксация транзакции

```python
        for i in range(0, len(work_ids), BATCH):
            ids = [oid for oid, _ in work_ids[i:i+BATCH]]
            marks = ",".join(["%s"] * len(ids))
            cur.execute(f"DELETE aa FROM artwork_artists aa JOIN artworks a ON a.artwork_id=aa.artwork_id WHERE a.moma_object_id IN ({marks}) AND a.source_kind='MOMA'", ids)
        link_values = [(object_pk[oid], artist_pk[aid], order) for oid, aids in links_by_object.items()
                       for order, aid in enumerate(aids, 1) if oid in object_pk and aid in artist_pk]
        for i in range(0, len(link_values), BATCH):
            cur.executemany("INSERT INTO artwork_artists (artwork_id,artist_id,author_order) VALUES (%s,%s,%s)", link_values[i:i+BATCH])
        conn.commit()
```

## Итоги импорта {.unlisted .unnumbered}

В таблице 54 приведены показатели открытой части, без начальных учебных записей. Результаты подтверждены повторной загрузкой того же снимка в TC25 ([приложение Ж](#appendix-zh); [@moma_project]).

Table: Таблица 54 — Контрольные показатели открытого каталога после загрузки

| Показатель | Результат |
|---|---:|
| Импортированные авторы | 16 023 |
| Импортированные произведения | 161 042 |
| Произведения со сведениями об авторстве | 159 785 |
| Связи авторства | 176 884 |
| Отклонённые строки | 0 |
| Несопоставленные идентификаторы авторов | 0 |
| Предупреждения | 5 |

Четыре предупреждения относятся к пропущенной классификации. Одно предупреждение фиксирует две самостоятельные карточки с одинаковым инвентарным номером; обе сохранены. Для каждого CSV число исходных строк равно сумме принятых и отклонённых.
