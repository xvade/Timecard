#!/usr/bin/env python3
"""Merge the converted Toggl history into the live Timecard JSON backup.

`convert.py` produces `Timecard-Import.csv` (the Feb-Jun Toggl history in
Timecard's row shape). This script folds those runs into a copy of the app's
live `Timecard-Backup.json` (the Jun-Aug current state), producing a single
restorable `Timecard-Restore.json` that spans the whole timeline.

Why merge rather than emit a fresh backup: the app's "Restore From Backup"
*replaces all data*, and the two datasets are complementary halves. Restoring a
Toggl-only backup would wipe the current history; merging preserves both — plus
the live backup's timer colors, folder ordering, and ids.

Reconciliation is by timer **id** (not name): a converted run whose id already
exists in the live backup attaches to that timer (its snapshot name is kept as
recorded); ids with no live timer get a new definition, colored by their
top-level group.
"""
from __future__ import annotations

import csv
import importlib.util
import json
import os
import uuid
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
LIVE_JSON = os.path.join(HERE, "Timecard-Backup.json")
IMPORT_CSV = os.path.join(HERE, "Timecard-Import.csv")
OUT_JSON = os.path.join(HERE, "Timecard-Restore.json")

# Cocoa reference date (2001-01-01 UTC) as a Unix timestamp. Timecard encodes
# Date as secondsSinceReferenceDate (default JSONEncoder), so that's what the
# backup's numeric timestamps mean.
REFERENCE_EPOCH = 978307200

# Color for the "misc" top-level group, which the live backup has no entry for
# (gray preset from TimerColor.presets — a fitting neutral for a catch-all).
MISC_COLOR = {"red": 0.56, "green": 0.56, "blue": 0.58}


def seconds_since_reference(iso: str) -> int:
    """ISO 8601 (with offset) -> secondsSinceReferenceDate, matching the app."""
    return round(datetime.fromisoformat(iso).timestamp() - REFERENCE_EPOCH)


def load_convert():
    spec = importlib.util.spec_from_file_location("convert", os.path.join(HERE, "convert.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def top_level_key(name: str) -> str:
    return name.split("/", 1)[0]


def main():
    with open(LIVE_JSON, encoding="utf-8") as f:
        live = json.load(f)

    live_ids = {t["id"] for t in live["timers"]}
    top_colors = dict(live.get("topLevelColors", {}))
    top_colors.setdefault("misc", MISC_COLOR)

    with open(IMPORT_CSV, encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))

    # Build the Toggl entries and, along the way, collect the timers that don't
    # yet exist in the live backup.
    toggl_entries = []
    new_timers: dict[str, dict] = {}  # id -> definition
    for r in rows:
        tid, name = r["timer_id"], r["timer_name"]
        started = seconds_since_reference(r["started_at"])
        stopped = seconds_since_reference(r["stopped_at"])
        toggl_entries.append(
            {
                "id": str(uuid.uuid4()).upper(),
                "timerID": tid,
                "timerName": name,
                "startedAt": started,
                "stoppedAt": stopped,
            }
        )
        if tid not in live_ids:
            key = top_level_key(name)
            defn = new_timers.get(tid)
            if defn is None:
                new_timers[tid] = {
                    "id": tid,
                    "name": name,
                    "color": top_colors.get(key, MISC_COLOR),
                    "createdAt": started,  # first time this timer was used
                }
            else:
                defn["createdAt"] = min(defn["createdAt"], started)

    merged = {
        "schemaVersion": live.get("schemaVersion", 1),
        # Live timers first (preserves their folder ordering), then the new ones
        # by name so the result is deterministic; reorder in-app as desired.
        "timers": live["timers"] + [new_timers[i] for i in sorted(new_timers, key=lambda i: new_timers[i]["name"])],
        # Merge histories and keep them chronological.
        "entries": sorted(live["entries"] + toggl_entries, key=lambda e: e["startedAt"]),
        "topLevelColors": top_colors,
    }

    with open(OUT_JSON, "w", encoding="utf-8") as f:
        json.dump(merged, f, indent=2, sort_keys=True)
        f.write("\n")

    print(f"Wrote {OUT_JSON}")
    print(f"  timers:  {len(live['timers'])} live + {len(new_timers)} new = {len(merged['timers'])}")
    print(f"  entries: {len(live['entries'])} live + {len(toggl_entries)} Toggl = {len(merged['entries'])}")
    span = merged["entries"]
    lo = datetime.fromtimestamp(span[0]["startedAt"] + REFERENCE_EPOCH, timezone.utc).date()
    hi = datetime.fromtimestamp(span[-1]["startedAt"] + REFERENCE_EPOCH, timezone.utc).date()
    print(f"  span (UTC dates): {lo} -> {hi}")


if __name__ == "__main__":
    main()
