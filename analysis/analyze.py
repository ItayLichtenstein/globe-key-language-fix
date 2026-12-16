#!/usr/bin/env python3
"""Summarise GlobeMeter records: how often fn fails to switch, and why.

Usage: analyze.py [records.jsonl] [--since 2026-12-13T17:00:00Z]

--since keeps only presses that started at or after that time (e.g. after
FnFix was installed), to compare with and without it.
Standard library only.
"""

import json
import statistics
import sys
from collections import Counter
from datetime import datetime
from pathlib import Path

DEFAULT_PATH = (
    Path.home()
    / "Library/Containers/local.globe-key-language-fix.GlobeMeter"
    / "Data/Library/Application Support/GlobeMeter/records.jsonl"
)
# A manual mark refers to the last fn press within this many seconds before it.
MARK_WINDOW_S = 30
# Optional fields are omitted from the JSON when empty.
OPTIONAL = ("frontApp", "holdMs", "msSinceLastKey", "msSincePreviousFn", "firstKeyDuringFn",
            "msToFirstKeyDuringFn", "switchMsFromDown", "switchMsFromUp")
# A switch slower than this counts as "late".
LATE_MS = 150
LOAD_TEST_APP = "local.globe-key-language-fix.FnFixLoadTest"


def load(path):
    with open(path, encoding="utf-8") as f:
        records = [json.loads(line) for line in f if line.strip()]
    # Presses made by the load test are not real use.
    records = [r for r in records if r.get("frontApp") != LOAD_TEST_APP]
    for r in records:
        if r.get("type") == "fn":
            for key in OPTIONAL:
                r.setdefault(key, None)
        r["_t"] = datetime.fromisoformat((r.get("startedAt") or r["at"]).replace("Z", "+00:00"))
    return records


def pct(part, whole):
    return f"{part} ({100 * part / whole:.0f}%)" if whole else "0"


def percentiles(values):
    if not values:
        return "n/a"
    values = sorted(values)
    q = lambda p: values[min(len(values) - 1, int(p * len(values)))]
    return f"median {statistics.median(values):.0f} ms, p90 {q(0.9):.0f} ms, max {values[-1]:.0f} ms"


def attach_marks(presses, marks):
    for mark in marks:
        before = [p for p in presses if 0 <= (mark["_t"] - p["_t"]).total_seconds() <= MARK_WINDOW_S]
        if before:
            before[-1]["_marked"] = True


def report(records):
    presses = [r for r in records if r.get("type") == "fn"]
    marks = [r for r in records if r.get("type") == "mark"]
    attach_marks(presses, marks)
    n = len(presses)
    if not n:
        print("No fn presses recorded yet.")
        return

    missed = [p for p in presses if p["switchCount"] == 0]
    switched = [p for p in presses if p["switchCount"] > 0]
    late = [p for p in switched if p["switchMsFromUp"] is not None and p["switchMsFromUp"] > LATE_MS]
    with_key = [p for p in presses if p["keysDuringFn"] > 0]
    days = (presses[-1]["_t"] - presses[0]["_t"]).total_seconds() / 86400 or 1 / 24

    print(f"fn presses: {n} over {days:.1f} days")
    print(f"  no switch:            {pct(len(missed), n)}")
    print(f"  late switch (>{LATE_MS} ms): {pct(len(late), n)}")
    print(f"  key pressed during fn:{pct(len(with_key), n)}")

    print("\nCause of misses")
    miss_with_key = [p for p in missed if p["keysDuringFn"] > 0]
    held = lambda p: p.get("keysHeldAtFnDown", 0) > 0
    miss_held = [p for p in missed if p["keysDuringFn"] == 0 and held(p)]
    miss_with_mod = [p for p in missed if p["keysDuringFn"] == 0 and not held(p) and p["modifierDuringFn"]]
    print(f"  key during fn:        {pct(len(miss_with_key), len(missed))}")
    print(f"  key still held at fn: {pct(len(miss_held), len(missed))}")
    print(f"  modifier during fn:   {pct(len(miss_with_mod), len(missed))}")
    clean = len(missed) - len(miss_with_key) - len(miss_held) - len(miss_with_mod)
    print(f"  clean press, no switch: {pct(clean, len(missed))}")
    print(f"  switch rate when a key overlaps fn: "
          f"{pct(sum(p['switchCount'] > 0 for p in with_key), len(with_key))}")
    keys = Counter(p["firstKeyDuringFn"] for p in with_key)
    if keys:
        print("  first key during fn:", ", ".join(f"{k} {v}" for k, v in keys.most_common()))
    overlap = [p["msToFirstKeyDuringFn"] for p in with_key if p["msToFirstKeyDuringFn"] is not None]
    print(f"  fn down -> overlapping key: {percentiles(overlap)}")

    print("\nTiming")
    print(f"  hold:                 {percentiles([p['holdMs'] for p in presses if p['holdMs'] is not None])}")
    print(f"  release -> switch:    {percentiles([p['switchMsFromUp'] for p in switched if p['switchMsFromUp'] is not None])}")
    typing = [p for p in presses if p["msSinceLastKey"] is not None and p["msSinceLastKey"] < 1000]
    print(f"  pressed mid-typing (<1 s after a key): {pct(len(typing), n)}, "
          f"of those missed {pct(sum(p['switchCount'] == 0 for p in typing), len(typing))}")

    print("\nCost")
    wrong = sum(p["layoutKeysBeforeSwitch"] for p in presses if p["switchCount"] == 0 or p in late)
    per_day = f" ({wrong / days:.0f} per day)" if days >= 1 else ""
    print(f"  letters typed in the wrong language: {wrong}{per_day}")
    retries = [p for p in presses if p["msSincePreviousFn"] is not None and p["msSincePreviousFn"] < 3000]
    print(f"  presses that were a retry (<3 s after the previous): {pct(len(retries), n)}")
    print(f"  misses followed by backspace: {pct(sum(p['backspacesInWindow'] > 0 for p in missed), len(missed))}")
    print(f"  secure input active: {sum(p['secureInput'] for p in presses)}")

    print("\nManual marks")
    marked = [p for p in presses if p.get("_marked")]
    print(f"  marks: {len(marks)}, matched to a press: {len(marked)}, "
          f"of those detected as no/late switch: {sum(p in missed or p in late for p in marked)}")

    print("\nBy app (presses / misses)")
    apps = Counter(p["frontApp"] for p in presses)
    for app, count in apps.most_common(8):
        print(f"  {app}: {count} / {sum(p['frontApp'] == app for p in missed)}")

    print(f"\nTap resets: {sum(r.get('type') == 'tapDisabled' for r in records)}")


if __name__ == "__main__":
    args = sys.argv[1:]
    since = None
    if "--since" in args:
        i = args.index("--since")
        since = args[i + 1]
        del args[i:i + 2]
    records = load(args[0] if args else DEFAULT_PATH)
    if since:
        records = [r for r in records if r.get("startedAt", "") >= since]
        print(f"Presses since {since}")
    report(records)
