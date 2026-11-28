"""Collect only fixed native first-scene labels from a genuine simulator log.

This is a job-window observation, not evidence of a particular launch or a
GPU frame. Do not publish raw unified logs, metadata, or command errors.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
from collections import deque

SUBSYSTEM = "com.hephaestus.player"
CATEGORY = "first-scene"
PREFIX = "player first-scene trace: "
STAGES = frozenset((
    "prepared", "navigationStarted", "navigationFinished", "receiverAttached",
    "speculativeReceived", "speculativeAccepted", "speculativeRejected",
    "attachedReceived", "attachedBridgeAccepted", "attachedBridgeRejected",
    "metricAdmissionRejected", "reducerAccepted", "hostProjectionRejected",
    "sheetCallbackInvoked",
))
MAX_EVENTS = 256
MAX_LINE_BYTES = 64 * 1024
MAX_CAPTURE_BYTES = 4 * 1024 * 1024
UDID = re.compile(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}")
START = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}")


def report(status, events=()):
    return {"schema": 1, "capture_status": status,
            "scope": "simulator_job_window", "attempt_correlation": False,
            "stages": list(events)}


def parse_capture(raw):
    if len(raw) > MAX_CAPTURE_BYTES:
        return report("capture_limit")
    events = deque(maxlen=MAX_EVENTS)
    overflow = False
    malformed = False
    for line in raw.splitlines():
        if not line.strip():
            continue
        if len(line) > MAX_LINE_BYTES:
            malformed = True
            continue
        try:
            entry = json.loads(line)
        except (ValueError, UnicodeError, RecursionError):
            malformed = True
            continue
        if not isinstance(entry, dict):
            malformed = True
            continue
        if entry.get("subsystem") != SUBSYSTEM or entry.get("category") != CATEGORY:
            continue
        message = entry.get("eventMessage")
        if not isinstance(message, str) or not message.startswith(PREFIX):
            continue
        stage = message[len(PREFIX):]
        if stage not in STAGES:
            continue
        if len(events) == MAX_EVENTS:
            overflow = True
        events.append(stage)
    if overflow:
        return report("truncated", events)
    if malformed:
        return report("partial", events)
    return report("captured" if events else "empty", events)


def collect(udid, start):
    if not UDID.fullmatch(udid) or not START.fullmatch(start):
        return report("unavailable")
    predicate = 'subsystem == "com.hephaestus.player" AND category == "first-scene"'
    # The queried process is read-only. Bounded time and a narrow native
    # subsystem/category predicate limit raw capture; only labels are exported.
    try:
        result = subprocess.run(
            ["xcrun", "simctl", "spawn", udid, "log", "show", "--start", start,
             "--info", "--style", "ndjson", "--predicate", predicate],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=30,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return report("unavailable")
    if result.returncode != 0:
        return report("unavailable")
    return parse_capture(result.stdout)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", required=True)
    parser.add_argument("--start-file", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        start = args.start_file.read_text(encoding="ascii").strip()
    except (OSError, UnicodeError):
        start = ""
    result = collect(args.udid, start)
    args.out.write_text(json.dumps(result, separators=(",", ":")) + "\n",
                        encoding="ascii")
    # A missing capture never masks an existing XCTest failure or creates
    # synthetic success. The output status is advisory evidence only.
    print("first_scene_capture=" + result["capture_status"])


if __name__ == "__main__":
    main()
