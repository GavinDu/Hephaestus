"""Collect only fixed native first-scene labels from a genuine simulator log.

This is a job-window observation, not evidence of a particular launch or a
GPU frame. Do not publish raw unified logs, metadata, or command errors.
"""
import argparse
import json
import os
from pathlib import Path
import re
import selectors
import subprocess
import time
from collections import deque

SUBSYSTEM = "com.hephaestus.player"
CATEGORY = "first-scene"
PREFIX = "player first-scene trace: "
STAGES = frozenset((
    "prepared", "navigationStarted", "navigationFinished", "receiverAttached",
    "speculativeReceived", "speculativeAccepted", "speculativeRejected",
    "attachedReceived", "attachedBridgeAccepted", "attachedBridgeRejected",
    "metricAdmissionRejected", "reducerAccepted", "hostProjectionRejected",
    "sheetCallbackInvoked", "sceneArrived", "sceneNonceUnbound", "sceneRouteDropped",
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


def capture_command(command, *, limit=MAX_CAPTURE_BYTES, timeout=30):
    """Read no more than limit+1 bytes, including while the child is active."""
    deadline = time.monotonic() + timeout
    raw = bytearray()
    try:
        with subprocess.Popen(command, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, bufsize=0) as process:
            try:
                with selectors.DefaultSelector() as selector:
                    selector.register(process.stdout, selectors.EVENT_READ)
                    while True:
                        remaining = deadline - time.monotonic()
                        if remaining <= 0 or not selector.select(remaining):
                            return "unavailable", b""
                        chunk = os.read(process.stdout.fileno(),
                                        min(64 * 1024, limit + 1 - len(raw)))
                        if not chunk:
                            break
                        raw.extend(chunk)
                        if len(raw) > limit:
                            return "capture_limit", b""
                remaining = deadline - time.monotonic()
                if remaining <= 0 or process.wait(timeout=remaining) != 0:
                    return "unavailable", b""
                return "ok", raw
            finally:
                # Stop the direct child on timeout, overflow, or read failure;
                # Popen closes the pipe and reaps the process on context exit.
                if process.poll() is None:
                    process.kill()
    except (OSError, subprocess.TimeoutExpired):
        return "unavailable", b""


def collect(udid, start):
    if not UDID.fullmatch(udid) or not START.fullmatch(start):
        return report("unavailable")
    predicate = 'subsystem == "com.hephaestus.player" AND category == "first-scene"'
    status, raw = capture_command(
        ["xcrun", "simctl", "spawn", udid, "log", "show", "--start", start,
         "--info", "--style", "ndjson", "--predicate", predicate]
    )
    return parse_capture(raw) if status == "ok" else report(status)


CAPTURE_STATUSES = frozenset(("captured", "empty", "partial", "truncated",
                              "unavailable", "capture_limit"))


def publication_report(result):
    """Fail closed if a future collector accidentally returns raw metadata."""
    if not isinstance(result, dict):
        return report("unavailable")
    status = result.get("capture_status")
    stages = result.get("stages")
    if (not isinstance(status, str) or status not in CAPTURE_STATUSES
            or not isinstance(stages, list) or len(stages) > MAX_EVENTS
            or any(not isinstance(stage, str) or stage not in STAGES for stage in stages)):
        return report("unavailable")
    if ((status == "captured" and not stages)
            or (status in ("empty", "unavailable", "capture_limit") and stages)
            or (status == "truncated" and len(stages) != MAX_EVENTS)):
        return report("unavailable")
    return report(status, stages)


def publication_line(result):
    # One bounded single line; no raw metadata, simulator ID or attempt claims.
    return "first_scene_evidence=" + json.dumps(
        publication_report(result), separators=(",", ":"), ensure_ascii=True)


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
    result = publication_report(collect(args.udid, start))
    args.out.write_text(json.dumps(result, separators=(",", ":")) + "\n",
                        encoding="ascii")
    # A missing capture never masks an existing XCTest failure or creates
    # synthetic success. The output status is advisory evidence only.
    print("first_scene_capture=" + result["capture_status"])
    print(publication_line(result))


if __name__ == "__main__":
    main()
