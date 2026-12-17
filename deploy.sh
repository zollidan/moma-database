#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
fail() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker CLI не найден."
docker compose version >/dev/null 2>&1 || fail "Docker Compose недоступен."
docker_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

if (($# > 1)); then fail "Использование: ./deploy.sh [путь-к-каталогу-CSV]"; fi
if (($# == 1)); then CSV_DIR="$1"; [[ "$CSV_DIR" = /* ]] || CSV_DIR="$ROOT/$CSV_DIR"
elif [[ -f "$ROOT/collection/Artists.csv" && -f "$ROOT/collection/Artworks.csv" ]]; then CSV_DIR="$ROOT/collection"
else CSV_DIR="$ROOT/data/raw"; fi
[[ -f "$CSV_DIR/Artists.csv" && -f "$CSV_DIR/Artworks.csv" ]] || fail "Не найдены оба CSV в '$CSV_DIR'. База не изменена."
for f in Artists.csv Artworks.csv; do
  [[ "$(head -c 45 "$CSV_DIR/$f")" != "version https://git-lfs.github.com/spec/v1"* ]] || fail "$f является LFS pointer, а не CSV."
done
PREFLIGHT='import csv,pathlib,sys
p=pathlib.Path(sys.argv[1])
expected={"Artists.csv":["ConstituentID","DisplayName","ArtistBio","Nationality","Gender","BeginDate","EndDate","Wiki QID","ULAN"],"Artworks.csv":["Title","Artist","ConstituentID","ArtistBio","Nationality","BeginDate","EndDate","Gender","Date","Medium","Dimensions","CreditLine","AccessionNumber","Classification","Department","DateAcquired","Cataloged","ObjectID","URL","ImageURL","OnView","Circumference (cm)","Depth (cm)","Diameter (cm)","Height (cm)","Length (cm)","Weight (kg)","Width (cm)","Seat Height (cm)","Duration (sec.)"]}
for name,header in expected.items():
 f=p/name
 if f.read_bytes().startswith(b"version https://git-lfs.github.com/spec/v1"): raise SystemExit(name+" is an LFS pointer")
 with f.open(encoding="utf-8-sig",newline="") as stream:
  reader=csv.reader(stream,strict=True)
  if next(reader,None)!=header: raise SystemExit(name+" header mismatch")
  for _ in reader: pass'
MSYS_NO_PATHCONV=1 docker run --rm -v "$(docker_path "$CSV_DIR"):/csv:ro" python:3.12-slim python -c "$PREFLIGHT" /csv || fail "CSV preflight не прошёл (кодировка, заголовок или структура CSV). База не изменена."

if [[ ! -e "$ROOT/.env" ]]; then
  umask 077
  rootpw="$(openssl rand -hex 32)" || fail "Нужен openssl для генерации .env."
  userpw="$(openssl rand -hex 32)" || fail "Нужен openssl для генерации .env."
  tmp="$(mktemp "$ROOT/.env.XXXXXX")"
  trap 'rm -f -- "${tmp:-}"' EXIT
  cat >"$tmp" <<EOF
MYSQL_ROOT_PASSWORD=$rootpw
MYSQL_DATABASE=moma
MYSQL_USER=moma
MYSQL_PASSWORD=$userpw
MYSQL_PORT=3306
MYSQL_HOST=127.0.0.1
MYSQL_CHARSET=utf8mb4
EOF
  (set -o noclobber; cat "$tmp" > "$ROOT/.env") || fail ".env появился параллельно; существующий файл не изменён."
  rm -f -- "$tmp"; trap - EXIT
fi

docker compose up -d --wait --wait-timeout 180 || fail "MySQL не готов за 180 секунд."
CID="$(docker compose ps -q mysql)"
[[ -n "$CID" ]] || fail "Compose не вернул контейнер MySQL."
docker exec "$CID" sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" -Nse "SELECT DATABASE()"' >/dev/null || fail "Нет реального соединения с целевой БД."

SQL() {
  docker cp "$ROOT/sql/$1" "$CID:/tmp/moma-deploy.sql" >/dev/null
  docker exec "$CID" sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" --default-character-set=utf8mb4 < /tmp/moma-deploy.sql' || fail "Ошибка выполнения sql/$1. Схема оставлена без удаления; проверьте состояние."
}
query() { docker exec "$CID" sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" -Nse "$1"' sh "$1"; }

TABLES="$(query "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_type='BASE TABLE'")"
if [[ "$TABLES" == 0 ]]; then
  SQL 01_schema.sql
  SQL 06_seed.sql
  SQL 03_views.sql
  SQL 04_triggers.sql
  SQL 05_procedures.sql
  SQL 02_indexes.sql
elif [[ "$TABLES" == 19 ]]; then
  EXPECTED_TABLES="$(query "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_type='BASE TABLE' AND table_name IN ('departments','classifications','artists','locations','employees','artworks','exhibitions','museum_schedule','tour_programs','ticket_tariffs','orders','artwork_artists','artwork_movements','exhibition_locations','exhibition_artworks','tour_sessions','condition_reports','restoration_works','tickets')")"
  [[ "$EXPECTED_TABLES" == 19 ]] || fail "19 таблиц есть, но набор ожидаемых таблиц схемы не совпадает; остановлено без изменений."
  MARKERS="$(query "SELECT (SELECT COUNT(*) FROM departments WHERE department_id=1 AND name='EDU-Paintings') + (SELECT COUNT(*) FROM artists WHERE artist_id=1 AND display_name='EDU Artist Ada North') + (SELECT COUNT(*) FROM artworks WHERE artwork_id=1 AND accession_number LIKE 'EDU-%')")"
  [[ "$MARKERS" == 3 ]] || fail "Схема содержит 19 таблиц, но seed-маркеры не совпадают; остановлено без изменений."
  EXTRA="$(query "SELECT CONCAT((SELECT COUNT(*) FROM information_schema.views WHERE table_schema=DATABASE() AND table_name IN ('v_artist_artwork_counts','v_artwork_current_location','v_artwork_latest_condition','v_tour_availability','v_ticket_daily_metrics','v_order_summary')),':',(SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema=DATABASE() AND trigger_name IN ('trg_tickets_before_insert','trg_tickets_before_update')),':',(SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema=DATABASE() AND routine_type='PROCEDURE' AND routine_name IN ('sp_sell_tickets','sp_move_artwork','sp_confirm_exhibition','sp_start_restoration','sp_schedule_tour_session')),':',(SELECT COUNT(DISTINCT index_name) FROM information_schema.statistics WHERE table_schema=DATABASE() AND index_name IN ('ix_artists_display_name','ix_artworks_accession_number')))")"
  [[ "$EXTRA" == "6:2:5:2" ]] || fail "Схема/установочные объекты неполные или неизвестны ($EXTRA); автоматическое восстановление небезопасно."
else
  fail "В БД найдено $TABLES таблиц; схема пустой или узнаваемой полной не является. Ничего не удалено."
fi

mkdir -p "$ROOT/logs/moma-import"
REPORT="$(cd "$ROOT" && pwd)/logs/moma-import"
CSV_DIR="$(cd "$CSV_DIR" && pwd)"
ENVFILE="$(mktemp)"
trap 'rm -f -- "$ENVFILE"' EXIT
docker inspect "$CID" --format '{{range .Config.Env}}{{println .}}{{end}}' |
  grep -E '^(MYSQL_DATABASE|MYSQL_USER|MYSQL_PASSWORD|MYSQL_PORT|MYSQL_CHARSET)=' > "$ENVFILE"
grep -q '^MYSQL_HOST=' "$ENVFILE" || printf 'MYSQL_HOST=127.0.0.1\n' >> "$ENVFILE"
grep -q '^MYSQL_PORT=' "$ENVFILE" || printf 'MYSQL_PORT=3306\n' >> "$ENVFILE"
grep -q '^MYSQL_CHARSET=' "$ENVFILE" || printf 'MYSQL_CHARSET=utf8mb4\n' >> "$ENVFILE"
MSYS_NO_PATHCONV=1 docker run --rm --network "container:$CID" --env-file "$(docker_path "$ENVFILE")" \
  -v "$(docker_path "$ROOT/scripts"):/project/scripts:ro" \
  -v "$(docker_path "$CSV_DIR"):/csv:ro" -v "$(docker_path "$REPORT"):/reports" python:3.12-slim sh -c \
  'pip -q install mysql-connector-python && python /project/scripts/import_moma.py /csv --report-dir /reports' || fail "Импорт завершился ошибкой; повторный запуск допустим после устранения причины."
printf 'Развёртывание завершено. Отчёт импорта: %s\n' "$REPORT"
