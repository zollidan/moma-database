# Приложения

Файлы перечислены в порядке включения. Пути заданы относительно каталога `thesis/`. При итоговой сборке исходные SQL-файлы включаются целиком как листинги с подсветкой `sql`; Python, сценарии оболочек и текстовые протоколы включаются как отдельные листинги. В подразделах приведены выбранные команды, актуальным источником полного листинга остаётся файл проекта.

## Приложение А — DDL схемы и поисковые индексы {#приложение-а--ddl-схемы-и-поисковые-индексы}

- [sql/01_schema.sql](../sql/01_schema.sql) — все определения базовых таблиц и их ограничений.
- [sql/02_indexes.sql](../sql/02_indexes.sql) — дополнительные поисковые индексы.
- [compose.yaml](../compose.yaml), [deploy.sh](../deploy.sh), [deploy.ps1](../deploy.ps1) — конфигурация сервиса и фактический порядок установки.

## Приложение Б — Заполнение учебными данными {#приложение-б--заполнение-учебными-данными}

- [sql/06_seed.sql](../sql/06_seed.sql) — полное начальное заполнение.
- [scripts/import_moma.py](../scripts/import_moma.py) — импорт открытого каталога.
- [data/README.md](../data/README.md) — описание источников и порядок запуска импорта. CSV и локальные файлы с параметрами подключения в приложение не входят.

## Приложение В — Запросы и представления {#приложение-в--запросы-и-представления}

- [sql/03_views.sql](../sql/03_views.sql) — шесть представлений.
- [sql/07_queries.sql](../sql/07_queries.sql) — параметры и выборки Q01–Q07, P1–P6, включая P1b.

## Приложение Г — Триггеры {#приложение-г--триггеры}

- [sql/04_triggers.sql](../sql/04_triggers.sql) — полные определения T01 и T02.

## Приложение Д — Хранимые процедуры {#приложение-д--хранимые-процедуры}

- [sql/05_procedures.sql](../sql/05_procedures.sql) — пять полных определений, включая P01 и P02.

## Приложение Е — Проверка и аудит {#приложение-е--проверка-и-аудит}

- [sql/08_tests.sql](../sql/08_tests.sql) — функциональные сценарии и протоколы отдельных проверок TC15 и TC25.
- [sql/09_business_rules_tests.sql](../sql/09_business_rules_tests.sql) — фокусные проверки P09 на отдельной схеме.
- [docs/08_testing_report.md](../docs/08_testing_report.md), [docs/09_validation_summary.md](../docs/09_validation_summary.md), [docs/07_business_rules_audit.md](../docs/07_business_rules_audit.md) — метод, результаты и сопоставление с реестром правил.
- Фактические протоколы: [метаданные](../docs/evidence/baseline.txt), [функциональные проверки](../docs/evidence/functional.txt), [конкурентность](../docs/evidence/concurrency.txt), [повторный импорт](../docs/evidence/import.txt), [P09](../docs/evidence/extra-probes.txt), [прямой DML](../docs/evidence/direct-dml.txt), [домены](../docs/evidence/domains.txt), [история](../docs/evidence/history.txt), [аналитика](../docs/evidence/analytics.txt).
