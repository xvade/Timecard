#!/usr/bin/env python3
"""Convert a Toggl Track "Detailed report" CSV into a Timecard import CSV.

Timecard's export/import format is:

    timer_id,timer_name,started_at,stopped_at,duration_seconds

This script maps each Toggl row to that shape:

  * timer_name is derived from the Toggl Project + Tags (see `timer_name()`).
  * started_at / stopped_at are the Toggl local wall-clock times, stamped with
    the correct America/Los_Angeles offset for that instant (so entries before
    the 2026-03-08 DST change carry -08:00 and later ones carry -07:00).
  * duration_seconds is computed from the two timestamps.
  * timer_id reuses the id of an existing Timecard timer when the derived name
    matches one exactly (so re-importing lands on the same timer); otherwise a
    stable uuid5 is minted from the name.

Usage:
    python3 convert.py [toggl_report.csv] [-o out.csv] [--existing timecard.csv]

With no arguments it converts the report in this folder and writes
`Timecard-Import.csv` beside it, reusing ids from ../Data/Timecard-*.csv.
"""
from __future__ import annotations

import argparse
import csv
import glob
import os
import sys
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

PACIFIC = ZoneInfo("America/Los_Angeles")

# Fixed namespace so a given timer name always mints the same id across runs.
NAMESPACE = uuid.UUID("6f1c0a2e-0b3d-4a5e-9c7f-1a2b3c4d5e6f")

# Toggl activity tags under the "school" project that name a *course* rather
# than an activity. They are detected structurally (a course code contains an
# underscore, e.g. EE_598C / CSE_312 / MATH_335) so new courses need no edit.

# Timecard uses spaces (never underscores) in timer names, so every derived
# suffix is normalized `_` -> ` ` (e.g. CSE_351 -> "CSE 351", time_in_lab ->
# "time in lab"). That alone re-merges course codes with the app's convention.

# A generated name that means the same thing as an existing app timer but reads
# differently: rewrite it to the app's canonical name so it reuses that timer.
RENAME = {
    "research/time in lab": "research/in lab",
    "social": "social/friends",  # bare social is the app's social/friends timer
}

# Where the *existing* app name is misspelled, we keep the correct spelling in
# the output but still merge onto the existing timer by borrowing its id.
ID_ALIAS = {
    "maintain/hygiene": "maintain/hygene",  # existing app timer is misspelled
}


def split_tags(raw: str) -> list[str]:
    """Toggl stores tags as a comma-separated string; '-' means none."""
    if not raw or raw.strip() == "-":
        return []
    return [t.strip() for t in raw.split(",") if t.strip()]


def project_suffixes(project: str, tags: list[str]) -> list[str]:
    """Tags belonging to this project, with the `<project>-` prefix stripped.

    "Convert as if the only tags were the ones corresponding to their project":
    a tag belongs to the project when its first `-`-segment equals the project
    name (`sleep-night` -> project `sleep`, suffix `night`).
    """
    out = []
    for tag in tags:
        prefix, sep, suffix = tag.partition("-")
        if sep and prefix == project and suffix:
            out.append(suffix)
    return out


def timer_name(project: str, tags: list[str]) -> str:
    """Map a Toggl (project, tags) pair to a Timecard timer path."""
    # A row explicitly tagged aikido always books to hobby/aikido, regardless of
    # whatever else it is tagged with.
    if "maintain-exercise-aikido" in tags:
        return "hobby/aikido"

    # Rows with no project are rare manual adjustments; park them under misc.
    if not project or project == "-":
        return "misc"

    suffixes = project_suffixes(project, tags)
    if not suffixes:
        # No project-matching tag -> the bare project name.
        return project

    if project == "school":
        # school/<activity>/<course>, e.g. school-EE_598C, school-lecture ->
        # school/lecture/EE_598C. Course codes contain an underscore; activities
        # (lecture/homework/study/exam/admin) do not. Order-independent.
        courses = [s for s in suffixes if "_" in s]
        activities = [s for s in suffixes if "_" not in s]
        parts = ["school"]
        if activities:
            parts.append(activities[0])
        if courses:
            parts.append(courses[0])
        return "/".join(parts)

    # General rule: project + the first project-matching tag's suffix.
    return f"{project}/{suffixes[0]}"


def canonical_name(name: str) -> str:
    """Normalize a derived name to Timecard's convention and merge aliases."""
    name = name.replace("_", " ")            # app uses spaces, not underscores
    return RENAME.get(name, name)            # merge onto an existing app timer


def to_iso(date_str: str, time_str: str) -> tuple[str, datetime]:
    """Combine a Toggl date + time into a Pacific-stamped ISO 8601 string."""
    naive = datetime.strptime(f"{date_str} {time_str}", "%Y-%m-%d %H:%M:%S")
    aware = naive.replace(tzinfo=PACIFIC)
    return aware.isoformat(), aware


def load_existing_ids(path: str | None) -> dict[str, str]:
    """Map existing Timecard timer_name -> timer_id, for id reuse.

    Accepts either a Timecard CSV export or a JSON backup. The JSON backup is
    the authoritative current state (a CSV export can be staler), so prefer it.
    """
    ids: dict[str, str] = {}
    if not path or not os.path.exists(path):
        return ids
    if path.lower().endswith(".json"):
        import json
        with open(path, encoding="utf-8") as f:
            for timer in json.load(f).get("timers", []):
                name, tid = timer.get("name"), timer.get("id")
                if name and tid:
                    ids.setdefault(name, tid)
        return ids
    with open(path, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            name, tid = row.get("timer_name"), row.get("timer_id")
            if name and tid:
                ids.setdefault(name, tid)
    return ids


def id_for(name: str, existing: dict[str, str]) -> str:
    """Reuse an existing timer id for this name, else mint a stable one.

    Merge order: an exact name match reuses that timer's id; otherwise a known
    misspelled counterpart (``ID_ALIAS``) lends its id so the run still merges;
    otherwise a stable uuid5 is minted from the name.
    """
    if name in existing:
        return existing[name]
    alias = ID_ALIAS.get(name)
    if alias and alias in existing:
        return existing[alias]
    return str(uuid.uuid5(NAMESPACE, name)).upper()


def convert(toggl_path: str, existing_path: str | None):
    existing = load_existing_ids(existing_path)
    records = []
    with open(toggl_path, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            name = canonical_name(timer_name(row["Project"], split_tags(row["Tags"])))
            started, start_dt = to_iso(row["Start date"], row["Start time"])
            stopped, stop_dt = to_iso(row["Stop date"], row["Stop time"])
            duration = int((stop_dt - start_dt).total_seconds())
            records.append(
                {
                    "timer_id": id_for(name, existing),
                    "timer_name": name,
                    "started_at": started,
                    "stopped_at": stopped,
                    "duration_seconds": duration,
                    "_start": start_dt,
                }
            )
    # Timecard exports run oldest-first; Toggl is newest-first, so sort.
    records.sort(key=lambda r: r["_start"])
    return records


def write_csv(records, out_path: str):
    fields = ["timer_id", "timer_name", "started_at", "stopped_at", "duration_seconds"]
    with open(out_path, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        for r in records:
            w.writerow({k: r[k] for k in fields})


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    default_toggl = next(iter(sorted(glob.glob(os.path.join(here, "TogglTrack_*.csv")))), None)
    # Prefer the live JSON backup (authoritative current state) for id reuse;
    # fall back to a CSV export if no backup is alongside this script.
    default_existing = next(
        iter(sorted(glob.glob(os.path.join(here, "Timecard-Backup.json")))
             + sorted(glob.glob(os.path.join(here, "..", "Data", "Timecard-*.csv")))),
        None,
    )

    p = argparse.ArgumentParser(description="Convert a Toggl report to a Timecard import CSV.")
    p.add_argument("toggl", nargs="?", default=default_toggl, help="Toggl detailed report CSV")
    p.add_argument("-o", "--out", default=os.path.join(here, "Timecard-Import.csv"),
                   help="output CSV path")
    p.add_argument("--existing", default=default_existing,
                   help="existing Timecard export CSV to reuse timer ids from")
    args = p.parse_args(argv)

    if not args.toggl or not os.path.exists(args.toggl):
        p.error("no Toggl report found; pass one explicitly")

    records = convert(args.toggl, args.existing)
    write_csv(records, args.out)
    existing_ids = set(load_existing_ids(args.existing).values())
    reused = sum(1 for r in records if r["timer_id"] in existing_ids)
    names = sorted({r["timer_name"] for r in records})
    print(f"Converted {len(records)} rows -> {args.out}")
    print(f"{len(names)} distinct timers ({reused} rows reuse existing timer ids)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
