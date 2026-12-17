# Данные проекта

Сырые выгрузки в Git не коммитятся (см. `.gitignore`). Здесь хранятся только описание происхождения и манифест.

## Источники

| Код | Файл | Источник | Лицензия |
|---|---|---|---|
| S1 | `Artists.csv` | https://github.com/MuseumofModernArt/collection (Git LFS, raw-файл) | CC0 1.0 |
| S1 | `Artworks.csv` | https://github.com/MuseumofModernArt/collection (Git LFS, raw-файл) | CC0 1.0 |

Снимок датасета: 16.12.2026. Профиль и контрольные показатели — `docs/06_MoMA_Профилирование_датасета.md`.
Правила mapping и загрузки — `docs/04_MoMA_Источники_и_подготовка_данных.md`.

## Локальное размещение

```text
data/
├── README.md        # этот файл
├── manifest.json    # создаётся загрузчиком: commit SHA, дата, размер, SHA-256, число строк
├── rejects/         # отклонённые строки с причинами (не коммитится)
└── raw/
    ├── Artists.csv
    └── Artworks.csv
```

## Импорт в MySQL 8.4

Требуется Python 3.10+ и `mysql-connector-python` (`python -m pip install mysql-connector-python`).
Задайте `MYSQL_HOST`, `MYSQL_PORT`, `MYSQL_DATABASE`, `MYSQL_USER`,
`MYSQL_PASSWORD`, `MYSQL_CHARSET` в среде или локальном `.env` (переменные
среды имеют приоритет; пароль не передавайте аргументом командной строки).
Скрипт загружает локальный `.env`, не выводит пароль и не сохраняет его в отчёты.

```powershell
python scripts/import_moma.py collection
# либо: python scripts/import_moma.py data/raw
```

Без аргумента используется `data/raw`. До соединения с БД проверяются
UTF-8 CSV, точные заголовки и LFS pointer. Импорт пяти таблиц каталога
транзакционный; при ошибке все изменения откатываются. Отчёт и
`manifest.json`/`rejects/` создаются в `data/` (переопределить:
`--report-dir PATH`). Manifest фиксирует фактический commit Git, содержащий
файл, либо `unknown` при отсутствии доказательства, размер, SHA-256,
заголовок, строки и CC0 1.0. Отчёты и исходные выгрузки не коммитить.

## Ожидаемые объёмы (по профилю, не факт импорта)

- `Artists.csv`: 16 023 записи, 9 колонок.
- `Artworks.csv`: 161 042 записи, 30 колонок.
- Валидных связей авторства: 176 884.
- Целевые таблицы каталога: `departments`, `classifications`, `artists`, `artworks`, `artwork_artists`.

Изображения из коллекции не скачиваются и не хранятся: только текстовые метаданные и URL карточки.
Синтетические записи каталога получают `source_kind = 'SYNTHETIC'`, открытые работы MoMA — `'MOMA'`.
