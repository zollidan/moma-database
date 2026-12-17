#!/usr/bin/env python3
"""Import the MoMA collection CSV snapshots into the five catalog tables."""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import date, datetime, timezone
from decimal import Decimal, InvalidOperation
from pathlib import Path

try:
    import mysql.connector
except ImportError:
    mysql = None
else:
    mysql = mysql.connector

ROOT = Path(__file__).resolve().parents[1]
EXPECTED = {
    "Artists.csv": ["ConstituentID", "DisplayName", "ArtistBio", "Nationality", "Gender", "BeginDate", "EndDate", "Wiki QID", "ULAN"],
    "Artworks.csv": ["Title", "Artist", "ConstituentID", "ArtistBio", "Nationality", "BeginDate", "EndDate", "Gender", "Date", "Medium", "Dimensions", "CreditLine", "AccessionNumber", "Classification", "Department", "DateAcquired", "Cataloged", "ObjectID", "URL", "ImageURL", "OnView", "Circumference (cm)", "Depth (cm)", "Diameter (cm)", "Height (cm)", "Length (cm)", "Weight (kg)", "Width (cm)", "Seat Height (cm)", "Duration (sec.)"],
}
BATCH = 1000


def load_env():
    # Minimal .env reader; real environment always wins.
    p = ROOT / ".env"
    if not p.exists():
        return
    for line in p.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        if k not in os.environ:
            os.environ[k] = v.strip().strip("\"'")


def inspect_file(path: Path, expected):
    if not path.is_file():
        raise ValueError(f"CSV file not found: {path}")
    with path.open("rb") as f:
        prefix = f.read(256)
    if prefix.startswith(b"version https://git-lfs.github.com/spec/v1"):
        raise ValueError(f"{path.name} is a Git LFS pointer, not CSV")
    digest, size = hashlib.sha256(), 0
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
            size += len(chunk)
    with path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f, strict=True)
        header = reader.fieldnames or []
        if header != expected:
            raise ValueError(f"{path.name} header mismatch: {header!r}")
        rows = []
        for row in reader:
            extra = row.pop(None, None)
            missing = [key for key, value in row.items() if value is None]
            row["__csv_error__"] = (
                "row has extra columns" if extra is not None else
                "row has missing columns: " + ", ".join(missing) if missing else None
            )
            rows.append(row)
    return rows, {"size_bytes": size, "sha256": digest.hexdigest(), "header": header,
                  "data_rows": len(rows)}


def clean(v):
    v = (v or "").strip()
    return v or None


def year(v, warnings, file, row, field):
    v = clean(v)
    if not v or v == "0":
        return None
    if not re.fullmatch(r"\d{1,4}", v) or not 1 <= int(v) <= 32767:
        warnings.append({"file": file, "row": row, "field": field, "value": v, "reason": "invalid year; stored NULL"})
        return None
    return int(v)


def decimal_value(v, warnings, row, field):
    v = clean(v)
    if not v:
        return None
    try:
        d = Decimal(v)
        # DECIMAL(22,16): at most six integer digits; no silent rounding.
        if not d.is_finite() or d < 0 or d.adjusted() > 5 or max(0, -d.as_tuple().exponent) > 16:
            raise InvalidOperation
        return d
    except (InvalidOperation, ValueError):
        warnings.append({"file": "Artworks.csv", "row": row, "field": field, "value": v, "reason": "invalid/out-of-range DECIMAL(22,16); stored NULL"})
        return None


def date_value(v, warnings, row):
    v = clean(v)
    if not v:
        return None
    try:
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
            raise ValueError("not ISO YYYY-MM-DD")
        parsed = date.fromisoformat(v)
        if parsed < date(1000, 1, 1):
            raise ValueError("before MySQL DATE lower bound")
        return parsed
    except ValueError:
        warnings.append({"file": "Artworks.csv", "row": row, "field": "DateAcquired", "value": v, "reason": "invalid ISO date; stored NULL"})
        return None


def positive_id(v):
    v = clean(v)
    if not v or not v.isascii() or not v.isdecimal():
        return None
    normalized = v.lstrip("0")
    if not normalized or len(normalized) > 20 or (len(normalized) == 20 and normalized > "18446744073709551615"):
        return None
    return int(normalized)


def git_provenance(path, info):
    try:
        path = path.resolve()
        root = Path(subprocess.check_output(
            ["git", "-C", str(path.parent), "rev-parse", "--show-toplevel"],
            stderr=subprocess.DEVNULL, text=True).strip()).resolve()
        rel = path.relative_to(root).as_posix()
        commit = subprocess.check_output(
            ["git", "-C", str(root), "rev-parse", "HEAD"],
            stderr=subprocess.DEVNULL, text=True).strip()
        tree_entry = subprocess.check_output(
            ["git", "-C", str(root), "ls-tree", "-z", "HEAD", "--", rel],
            stderr=subprocess.DEVNULL)
        if not tree_entry:
            return "unknown"
        metadata, tracked_path = tree_entry.rstrip(b"\0").split(b"\t", 1)
        mode, kind, oid = metadata.decode("ascii").split()
        if kind != "blob" or tracked_path.decode("utf-8", "surrogateescape") != rel:
            return "unknown"
        tracked_content = subprocess.check_output(
            ["git", "-C", str(root), "cat-file", "blob", oid],
            stderr=subprocess.DEVNULL)
        if tracked_content.startswith(b"version https://git-lfs.github.com/spec/v1\n"):
            pointer_oid = re.search(rb"(?m)^oid sha256:([0-9a-f]{64})$", tracked_content)
            pointer_size = re.search(rb"(?m)^size ([0-9]+)$", tracked_content)
            if not pointer_oid or not pointer_size:
                return "unknown"
            if (pointer_oid.group(1).decode() != info["sha256"]
                    or int(pointer_size.group(1)) != info["size_bytes"]):
                return "unknown"
        else:
            actual_oid = subprocess.check_output(
                ["git", "-C", str(root), "hash-object", "--no-filters", "--", str(path)],
                stderr=subprocess.DEVNULL, text=True).strip()
            if actual_oid != oid:
                return "unknown"
        return commit
    except (OSError, ValueError, subprocess.CalledProcessError):
        return "unknown"


def manifest_write(outdir, metadata, source_dir):
    files = {}
    for name, info in metadata.items():
        files[name] = {**info, "commit": git_provenance(source_dir / name, info),
                       "license": "CC0 1.0"}
    (outdir / "manifest.json").write_text(json.dumps({
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "source": "https://github.com/MuseumofModernArt/collection",
        "license": "CC0 1.0", "files": files,
    }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def reject_write(outdir, rejects):
    d = outdir / "rejects"
    d.mkdir(parents=True, exist_ok=True)
    for name, rows in rejects.items():
        with (d / name).open("w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=["source_row", "external_id", "reason"])
            w.writeheader()
            w.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv_dir", nargs="?", type=Path,
                        default=ROOT / "data" / "raw", help="folder containing Artists.csv and Artworks.csv (default: data/raw)")
    parser.add_argument("--report-dir", type=Path, default=ROOT / "data", help="manifest/rejects/report output folder")
    args = parser.parse_args()
    load_env()
    if mysql is None:
        print("Missing dependency: install mysql-connector-python", file=sys.stderr)
        return 2
    try:
        artists, am = inspect_file(args.csv_dir / "Artists.csv", EXPECTED["Artists.csv"])
        artworks, wm = inspect_file(args.csv_dir / "Artworks.csv", EXPECTED["Artworks.csv"])
    except (OSError, UnicodeError, csv.Error, ValueError) as e:
        print(f"Preflight failed: {e}", file=sys.stderr)
        return 2
    try:
        args.report_dir.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(prefix=".moma-write-test-", dir=args.report_dir, delete=True):
            pass
    except OSError as e:
        print(f"Report directory is not writable: {e}", file=sys.stderr)
        return 2
    metadata = {"Artists.csv": am, "Artworks.csv": wm}
    manifest_write(args.report_dir, metadata, args.csv_dir)
    warnings, rejects = [], {"Artists.csv": [], "Artworks.csv": []}

    def reject(file, row, ext, reason):
        rejects[file].append({"source_row": row, "external_id": ext or "", "reason": reason})

    def resolve_rows(rows, filename, id_field, required_limits):
        grouped = {}
        invalid_ids = []
        for n, row in enumerate(rows, 2):
            external = clean(row.get(id_field))
            key = positive_id(external)
            if key is None:
                invalid_ids.append((n, row, external))
            else:
                grouped.setdefault(key, []).append((n, row, external))
        accepted = []
        for n, row, external in invalid_ids:
            reject(filename, n, external, f"invalid {id_field}")
        for key, group in grouped.items():
            if len(group) > 1:
                for n, _, _ in group:
                    reject(filename, n, key, f"duplicate {id_field}; all rows for ID excluded")
                warnings.append({"file": filename, "external_id": key,
                                 "reason": f"duplicate {id_field}; all rows for ID excluded"})
                continue
            n, row, external = group[0]
            if row.get("__csv_error__"):
                reject(filename, n, external, row["__csv_error__"])
                continue
            bad = next(((field, limit) for field, limit in required_limits.items()
                        if not clean(row.get(field)) or len(clean(row[field])) > limit), None)
            if bad:
                field, limit = bad
                reason = "required field empty" if not clean(row.get(field)) else f"{field} exceeds VARCHAR({limit})"
                reject(filename, n, external, reason)
                continue
            accepted.append((n, row, key))
        return accepted

    valid_artists = resolve_rows(
        artists, "Artists.csv", "ConstituentID", {"DisplayName": 300})
    valid_works = resolve_rows(
        artworks, "Artworks.csv", "ObjectID", {"AccessionNumber": 150})

    # Nullable bounded strings that do not fit their SQL columns become NULL.
    def bounded(row, field, limit, filename, n):
        value = clean(row.get(field))
        if value is not None and len(value) > limit:
            warnings.append({"file": filename, "row": n, "field": field, "value_length": len(value),
                             "reason": f"exceeds VARCHAR({limit}); stored NULL"})
            return None
        return value

    for n, row, _ in valid_artists:
        for field, limit in (("Nationality", 150), ("Gender", 100), ("Wiki QID", 40), ("ULAN", 40)):
            row[field] = bounded(row, field, limit, "Artists.csv", n)
    for n, row, _ in valid_works:
        for field, limit in (("Title", 1000), ("Date", 250), ("URL", 1000), ("OnView", 150)):
            row[field] = bounded(row, field, limit, "Artworks.csv", n)
        if not clean(row.get("Department")):
            row["Department"] = "Unknown (source missing)"
            warnings.append({"file": "Artworks.csv", "row": n, "field": "Department",
                             "reason": "missing required reference; using Unknown (source missing)"})
        if not clean(row.get("Classification")):
            row["Classification"] = "Unknown (source missing)"
            warnings.append({"file": "Artworks.csv", "row": n, "field": "Classification",
                             "reason": "missing required reference; using Unknown (source missing)"})
        for field in ("Department", "Classification"):
            normalized = " ".join((clean(row.get(field)) or "").split())
            if len(normalized) > 150:
                reject("Artworks.csv", n, row.get("ObjectID"), f"{field} exceeds VARCHAR(150)")
                row["__reject__"] = True
            else:
                row[field] = normalized
    valid_works = [(n, row, key) for n, row, key in valid_works if not row.get("__reject__")]
    accession_rows = {}
    for n, r, _ in valid_works:
        accession_rows.setdefault(clean(r["AccessionNumber"]), []).append(n)
    for accession, rows in accession_rows.items():
        if len(rows) > 1:
            warnings.append({"file": "Artworks.csv", "rows": rows, "field": "AccessionNumber",
                             "value": accession, "reason": "duplicate accession retained as distinct ObjectIDs"})
    # Rebuild records only after ID conflict detection.
    artist_ids = {external_id for _, _, external_id in valid_artists}
    links_by_object = {}
    for n, r, oid in valid_works:
        linked, ids = [], set()
        raw_ids = clean(r["ConstituentID"])
        if raw_ids:
            for token in raw_ids.split(","):
                token = token.strip()
                aid = positive_id(token)
                if aid is None:
                    warnings.append({"file": "Artworks.csv", "row": n, "field": "ConstituentID", "value": token, "reason": "unparseable author ID"})
                elif aid in ids:
                    warnings.append({"file": "Artworks.csv", "row": n, "field": "ConstituentID", "value": aid, "reason": "repeated author ID; duplicate link omitted"})
                else:
                    ids.add(aid)
                    if aid in artist_ids:
                        linked.append(aid)
                    else:
                        warnings.append({"file": "Artworks.csv", "row": n, "field": "ConstituentID", "value": aid, "reason": "unmatched constituent ID; link omitted"})
        links_by_object[oid] = linked

    conn = None
    counts = {"source_rows": {"Artists.csv": len(artists), "Artworks.csv": len(artworks)},
              "accepted_rows": {"Artists.csv": len(valid_artists), "Artworks.csv": len(valid_works)},
              "rejected_rows": {"Artists.csv": len(rejects["Artists.csv"]), "Artworks.csv": len(rejects["Artworks.csv"])},
              "distinct_authors": len(valid_artists), "linked_artworks": sum(bool(x) for x in links_by_object.values()),
              "author_links": sum(map(len, links_by_object.values())),
              "unmatched_constituent_ids": sum(1 for w in warnings if w.get("reason") == "unmatched constituent ID; link omitted")}
    try:
        conn = mysql.connect(host=os.getenv("MYSQL_HOST", "127.0.0.1"), port=int(os.getenv("MYSQL_PORT", "3306")),
                             user=os.getenv("MYSQL_USER", "moma"), password=os.getenv("MYSQL_PASSWORD", ""),
                             database=os.getenv("MYSQL_DATABASE", "moma"), charset=os.getenv("MYSQL_CHARSET", "utf8mb4"))
        cur = conn.cursor()
        cur.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
        conn.start_transaction()
        # Note irregular singular key for classifications/departments.
        refs = {"departments": {}, "classifications": {}}
        def ref(table, idcol, name):
            cached = refs[table]
            if name in cached:
                return cached[name]
            cur.execute(f"SELECT {idcol}, name FROM {table} WHERE name=%s FOR UPDATE", (name,))
            row = cur.fetchone()
            if row:
                if row[1] != name:
                    raise ValueError(f"collation collision in {table}: {name!r} matches {row[1]!r}")
                cached[name] = row[0]
            else:
                cur.execute(f"INSERT INTO {table} (name) VALUES (%s)", (name,))
                cached[name] = cur.lastrowid
            return cached[name]

        artist_sql = """INSERT INTO artists (moma_constituent_id,display_name,biography,nationality,begin_year,end_year,gender,wikidata_id,ulan_id)
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s) ON DUPLICATE KEY UPDATE
        display_name=VALUES(display_name),biography=VALUES(biography),nationality=VALUES(nationality),
        begin_year=VALUES(begin_year),end_year=VALUES(end_year),gender=VALUES(gender),wikidata_id=VALUES(wikidata_id),ulan_id=VALUES(ulan_id)"""
        artist_values = []
        for n, r, ext in valid_artists:
            by, ey = year(r["BeginDate"], warnings, "Artists.csv", n, "BeginDate"), year(r["EndDate"], warnings, "Artists.csv", n, "EndDate")
            if by is not None and ey is not None and by > ey:
                warnings.append({"file": "Artists.csv", "row": n, "reason": "begin_year after end_year; both stored NULL"})
                by = ey = None
            artist_values.append((ext, clean(r["DisplayName"]), clean(r["ArtistBio"]), clean(r["Nationality"]), by, ey,
                                   clean(r["Gender"]), clean(r["Wiki QID"]), clean(r["ULAN"])))
        for i in range(0, len(artist_values), BATCH):
            cur.executemany(artist_sql, artist_values[i:i+BATCH])
        cur.execute("SELECT moma_constituent_id,artist_id FROM artists WHERE moma_constituent_id IS NOT NULL")
        artist_pk = dict(cur.fetchall())

        work_sql = """INSERT INTO artworks (moma_object_id,accession_number,title,department_id,classification_id,creation_date_text,medium,dimensions,height_cm,width_cm,depth_cm,acquired_on,credit_line,is_cataloged,source_url,source_on_view,source_kind)
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,'MOMA')
        ON DUPLICATE KEY UPDATE accession_number=VALUES(accession_number),title=VALUES(title),department_id=VALUES(department_id),
        classification_id=VALUES(classification_id),creation_date_text=VALUES(creation_date_text),medium=VALUES(medium),dimensions=VALUES(dimensions),
        height_cm=VALUES(height_cm),width_cm=VALUES(width_cm),depth_cm=VALUES(depth_cm),acquired_on=VALUES(acquired_on),credit_line=VALUES(credit_line),
        is_cataloged=VALUES(is_cataloged),source_url=VALUES(source_url),source_on_view=VALUES(source_on_view)"""
        work_ids = []
        for n, r, oid in valid_works:
            dept = r["Department"]
            clas = r["Classification"]
            did = ref("departments", "department_id", dept)
            cid = ref("classifications", "classification_id", clas)
            cat = {"Y": 1, "N": 0}.get((clean(r["Cataloged"]) or "").upper())
            if cat is None:
                warnings.append({"file": "Artworks.csv", "row": n, "field": "Cataloged", "value": clean(r["Cataloged"]), "reason": "unknown boolean; stored NULL"})
            values = (oid, clean(r["AccessionNumber"]), clean(r["Title"]), did, cid, clean(r["Date"]), clean(r["Medium"]), clean(r["Dimensions"]),
                      decimal_value(r["Height (cm)"], warnings, n, "Height (cm)"), decimal_value(r["Width (cm)"], warnings, n, "Width (cm)"),
                      decimal_value(r["Depth (cm)"], warnings, n, "Depth (cm)"), date_value(r["DateAcquired"], warnings, n),
                      clean(r["CreditLine"]), cat, bounded(r, "URL", 1000, "Artworks.csv", n),
                      bounded(r, "OnView", 150, "Artworks.csv", n))
            work_ids.append((oid, values))
        for i in range(0, len(work_ids), BATCH):
            cur.executemany(work_sql, [v for _, v in work_ids[i:i+BATCH]])
        cur.execute("SELECT moma_object_id,artwork_id FROM artworks WHERE moma_object_id IS NOT NULL")
        object_pk = dict(cur.fetchall())
        # Replace imported relationships, but leave every synthetic row/relationship alone.
        for i in range(0, len(work_ids), BATCH):
            ids = [oid for oid, _ in work_ids[i:i+BATCH]]
            marks = ",".join(["%s"] * len(ids))
            cur.execute(f"DELETE aa FROM artwork_artists aa JOIN artworks a ON a.artwork_id=aa.artwork_id WHERE a.moma_object_id IN ({marks}) AND a.source_kind='MOMA'", ids)
        link_values = [(object_pk[oid], artist_pk[aid], order) for oid, aids in links_by_object.items()
                       for order, aid in enumerate(aids, 1) if oid in object_pk and aid in artist_pk]
        for i in range(0, len(link_values), BATCH):
            cur.executemany("INSERT INTO artwork_artists (artwork_id,artist_id,author_order) VALUES (%s,%s,%s)", link_values[i:i+BATCH])
        conn.commit()
        cur.close()
    except Exception as e:
        rolled_back = False
        if conn:
            try:
                conn.rollback()
                rolled_back = True
            except Exception:
                pass
        outcome = "transaction rolled back" if rolled_back else "database transaction outcome unknown"
        print(f"Import failed ({outcome}): {type(e).__name__}: {e}", file=sys.stderr)
        return 1
    finally:
        if conn:
            conn.close()
    counts["imported_rows"] = dict(counts["accepted_rows"])
    counts["rejected_rows"] = {name: len(rejects[name]) for name in EXPECTED}
    counts["warnings"] = len(warnings)
    counts["rejected_rows_total"] = sum(counts["rejected_rows"].values())
    counts["raw_equals_accepted_plus_rejected"] = all(counts["source_rows"][f] == counts["accepted_rows"][f] + counts["rejected_rows"][f] for f in EXPECTED)
    counts["completed_at"] = datetime.now(timezone.utc).isoformat()
    try:
        reject_write(args.report_dir, rejects)
        (args.report_dir / "import_report.json").write_text(json.dumps(counts, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        (args.report_dir / "warnings.json").write_text(json.dumps(warnings, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    except OSError as e:
        print(f"Database transaction committed, but report writing failed: {e}", file=sys.stderr)
        return 1
    print(json.dumps(counts, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
