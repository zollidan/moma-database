$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
Set-Location $Root
function Fail([string]$Message) { throw "Ошибка: $Message" }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Fail 'Docker CLI не найден.' }
docker compose version *> $null
if ($LASTEXITCODE -ne 0) { Fail 'Docker Compose недоступен.' }
if ($args.Count -gt 1) { Fail 'Использование: .\deploy.ps1 [путь-к-каталогу-CSV]' }
if ($args.Count -eq 1) {
    if ([IO.Path]::IsPathRooted($args[0])) { $CsvDir = [IO.Path]::GetFullPath($args[0]) }
    else { $CsvDir = [IO.Path]::GetFullPath((Join-Path $Root $args[0])) }
} elseif ((Test-Path "$Root\collection\Artists.csv") -and (Test-Path "$Root\collection\Artworks.csv")) {
    $CsvDir = "$Root\collection"
} else { $CsvDir = "$Root\data\raw" }
foreach ($Name in @('Artists.csv','Artworks.csv')) {
    $Path = Join-Path $CsvDir $Name
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Fail "Не найден $Path. База не изменена." }
    $Prefix = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path)[0..([Math]::Min(44, (Get-Item $Path).Length - 1))])
    if ($Prefix.StartsWith('version https://git-lfs.github.com/spec/v1')) { Fail "$Name является LFS pointer, а не CSV." }
}
$PreflightCode = @'
import csv,pathlib,sys
p=pathlib.Path(sys.argv[1])
expected={"Artists.csv":["ConstituentID","DisplayName","ArtistBio","Nationality","Gender","BeginDate","EndDate","Wiki QID","ULAN"],"Artworks.csv":["Title","Artist","ConstituentID","ArtistBio","Nationality","BeginDate","EndDate","Gender","Date","Medium","Dimensions","CreditLine","AccessionNumber","Classification","Department","DateAcquired","Cataloged","ObjectID","URL","ImageURL","OnView","Circumference (cm)","Depth (cm)","Diameter (cm)","Height (cm)","Length (cm)","Weight (kg)","Width (cm)","Seat Height (cm)","Duration (sec.)"]}
for name,header in expected.items():
 f=p/name
 if f.read_bytes().startswith(b"version https://git-lfs.github.com/spec/v1"): raise SystemExit(name+" is an LFS pointer")
 with f.open(encoding="utf-8-sig",newline="") as stream:
  reader=csv.reader(stream,strict=True)
  if next(reader,None)!=header: raise SystemExit(name+" header mismatch")
  for _ in reader: pass
'@
docker run --rm -v "${CsvDir}:/csv:ro" python:3.12-slim python -c $PreflightCode /csv
if ($LASTEXITCODE -ne 0) { Fail 'CSV preflight не прошёл (кодировка, заголовок или структура CSV). База не изменена.' }

$EnvPath = Join-Path $Root '.env'
if (-not (Test-Path -LiteralPath $EnvPath)) {
    $RootPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $UserPassword = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $Content = "MYSQL_ROOT_PASSWORD=$RootPassword`nMYSQL_DATABASE=moma`nMYSQL_USER=moma`nMYSQL_PASSWORD=$UserPassword`nMYSQL_PORT=3306`nMYSQL_HOST=127.0.0.1`nMYSQL_CHARSET=utf8mb4`n"
    try {
        $EnvStream = [IO.File]::Open($EnvPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $EnvBytes = [Text.UTF8Encoding]::new($false).GetBytes($Content)
            $EnvStream.Write($EnvBytes, 0, $EnvBytes.Length)
        } finally { $EnvStream.Dispose() }
    } catch { if (-not (Test-Path -LiteralPath $EnvPath)) { throw } }
}

docker compose up -d --wait --wait-timeout 180
if ($LASTEXITCODE -ne 0) { Fail 'MySQL не готов за 180 секунд.' }
$Cid = (docker compose ps -q mysql).Trim()
if (-not $Cid) { Fail 'Compose не вернул контейнер MySQL.' }
docker exec $Cid sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" -Nse "SELECT DATABASE()"' *> $null
if ($LASTEXITCODE -ne 0) { Fail 'Нет реального соединения с целевой БД.' }

function Query([string]$Sql) {
    $Result = docker exec $Cid sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" -Nse "$1"' sh $Sql
    if ($LASTEXITCODE -ne 0) { Fail 'Не удалось прочитать состояние схемы.' }
    return ($Result -join '').Trim()
}
function Run-Sql([string]$Name) {
    docker cp (Join-Path $Root "sql\$Name") "${Cid}:/tmp/moma-deploy.sql" *> $null
    if ($LASTEXITCODE -ne 0) { Fail "Не удалось передать sql/$Name." }
    docker exec $Cid sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -h127.0.0.1 -u"$MYSQL_USER" "$MYSQL_DATABASE" --default-character-set=utf8mb4 < /tmp/moma-deploy.sql'
    if ($LASTEXITCODE -ne 0) { Fail "Ошибка выполнения sql/$Name. Схема оставлена без удаления; проверьте состояние." }
}

$Tables = Query "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_type='BASE TABLE'"
if ($Tables -eq '0') {
    foreach ($Name in @('01_schema.sql','06_seed.sql','03_views.sql','04_triggers.sql','05_procedures.sql','02_indexes.sql')) { Run-Sql $Name }
} elseif ($Tables -eq '19') {
    $ExpectedTables = Query "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_type='BASE TABLE' AND table_name IN ('departments','classifications','artists','locations','employees','artworks','exhibitions','museum_schedule','tour_programs','ticket_tariffs','orders','artwork_artists','artwork_movements','exhibition_locations','exhibition_artworks','tour_sessions','condition_reports','restoration_works','tickets')"
    if ($ExpectedTables -ne '19') { Fail '19 таблиц есть, но набор ожидаемых таблиц схемы не совпадает; остановлено без изменений.' }
    $Markers = Query "SELECT (SELECT COUNT(*) FROM departments WHERE department_id=1 AND name='EDU-Paintings') + (SELECT COUNT(*) FROM artists WHERE artist_id=1 AND display_name='EDU Artist Ada North') + (SELECT COUNT(*) FROM artworks WHERE artwork_id=1 AND accession_number LIKE 'EDU-%')"
    if ($Markers -ne '3') { Fail 'Схема содержит 19 таблиц, но seed-маркеры не совпадают; остановлено без изменений.' }
    $Extra = Query "SELECT CONCAT((SELECT COUNT(*) FROM information_schema.views WHERE table_schema=DATABASE() AND table_name IN ('v_artist_artwork_counts','v_artwork_current_location','v_artwork_latest_condition','v_tour_availability','v_ticket_daily_metrics','v_order_summary')),':',(SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema=DATABASE() AND trigger_name IN ('trg_tickets_before_insert','trg_tickets_before_update')),':',(SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema=DATABASE() AND routine_type='PROCEDURE' AND routine_name IN ('sp_sell_tickets','sp_move_artwork','sp_confirm_exhibition','sp_start_restoration','sp_schedule_tour_session')),':',(SELECT COUNT(DISTINCT index_name) FROM information_schema.statistics WHERE table_schema=DATABASE() AND index_name IN ('ix_artists_display_name','ix_artworks_accession_number')))"
    if ($Extra -ne '6:2:5:2') { Fail "Схема/установочные объекты неполные или неизвестны ($Extra); автоматическое восстановление небезопасно." }
} else { Fail "В БД найдено $Tables таблиц; схема пустой или узнаваемой полной не является. Ничего не удалено." }

$Report = Join-Path $Root 'logs\moma-import'
New-Item -ItemType Directory -Force -Path $Report | Out-Null
$EnvFile = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString() + '.env')
try {
    $ContainerEnv = docker inspect $Cid --format '{{range .Config.Env}}{{println .}}{{end}}'
    $Vars = @($ContainerEnv | Where-Object { $_ -match '^(MYSQL_DATABASE|MYSQL_USER|MYSQL_PASSWORD|MYSQL_PORT|MYSQL_CHARSET)=' })
    foreach ($Key in @('MYSQL_PORT=','MYSQL_CHARSET=','MYSQL_HOST=')) {
        if (-not ($Vars | Where-Object { $_.StartsWith($Key) })) {
            $Vars += switch ($Key) { 'MYSQL_PORT=' { 'MYSQL_PORT=3306' } 'MYSQL_CHARSET=' { 'MYSQL_CHARSET=utf8mb4' } 'MYSQL_HOST=' { 'MYSQL_HOST=127.0.0.1' } }
        }
    }
    [IO.File]::WriteAllLines($EnvFile, $Vars, [Text.UTF8Encoding]::new($false))
    docker run --rm --network "container:$Cid" --env-file $EnvFile `
        -v "${Root}\scripts:/project/scripts:ro" `
        -v "${CsvDir}:/csv:ro" -v "${Report}:/reports" python:3.12-slim `
        sh -c 'pip -q install mysql-connector-python && python /project/scripts/import_moma.py /csv --report-dir /reports'
    if ($LASTEXITCODE -ne 0) { Fail 'Импорт завершился ошибкой; повторный запуск допустим после устранения причины.' }
} finally { Remove-Item -LiteralPath $EnvFile -Force -ErrorAction SilentlyContinue }
Write-Output "Развёртывание завершено. Отчёт импорта: $Report"
