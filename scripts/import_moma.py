"""Загрузчик открытого каталога MoMA (Artists.csv, Artworks.csv) в MySQL.

Статус: ЗАГЛУШКА — не реализовано.

Требования и mapping: docs/04_MoMA_Источники_и_подготовка_данных.md,
профиль данных: docs/06_MoMA_Профилирование_датасета.md,
структура БД: docs/02, sql/01_schema.sql.

Целевые таблицы каталога: departments, classifications, artists, artworks,
artwork_artists.

Планируемое поведение:
  * чтение CSV через модуль csv (кавычки, запятые, многострочные значения);
  * LFS-указатели вместо CSV должны обнаруживаться и отклоняться;
  * нормализация справочников, загрузка в порядке FK;
  * повторный запуск идемпотентен по внешним ID (moma_object_id,
    moma_constituent_id);
  * отчёт: source_rows, imported_rows, rejected_rows, warnings,
    distinct_authors, linked_artworks, unmatched_constituent_ids;
  * запись manifest.json (commit SHA, дата, размер, SHA-256, число строк)
    и rejects/ для отклонённых строк;
  * параметры подключения — из переменных окружения (.env.example).
"""

from __future__ import annotations


def main() -> int:
    raise SystemExit(
        "import_moma.py: загрузчик ещё не реализован. "
        "См. docs/04_MoMA_Источники_и_подготовка_данных.md"
    )


if __name__ == "__main__":
    raise SystemExit(main())
