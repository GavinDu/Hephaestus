#!/usr/bin/env python3
"""Print small JPEG copies of chosen XCTest screenshots into the job log.

Reviewers (and Claude sessions whose network can't reach the artifact store)
can read a screenshot from the log alone. Each image is one line:

    REVIEW-IMG <attachment name> <base64 JPEG>

Only attachments whose name starts with one of the --prefix values are
printed, each shrunk to --max-px on its longest side with macOS `sips`.
Advisory: it never fails the job.
"""
import argparse
import base64
import json
import pathlib
import subprocess
import sys
import tempfile


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True, help="xcresulttool export attachments directory")
    ap.add_argument("--prefix", action="append", required=True)
    ap.add_argument("--max-px", type=int, default=560)
    ap.add_argument("--limit", type=int, default=8)
    args = ap.parse_args()

    root = pathlib.Path(args.input)
    manifest_path = root / "manifest.json"
    if not manifest_path.exists():
        print("REVIEW-IMG none: no exported attachments")
        return 0
    manifest = json.loads(manifest_path.read_text())
    printed = 0
    for entry in manifest:
        for item in entry.get("attachments", []):
            name = item.get("suggestedHumanReadableName", "")
            file_name = item.get("exportedFileName", "")
            if not any(name.startswith(p) for p in args.prefix) or not file_name:
                continue
            source = root / file_name
            if not source.exists() or printed >= args.limit:
                continue
            with tempfile.TemporaryDirectory() as tmp:
                out = pathlib.Path(tmp) / "review.jpg"
                result = subprocess.run(
                    ["sips", "-Z", str(args.max_px), "-s", "format", "jpeg",
                     "-s", "formatOptions", "60", str(source), "--out", str(out)],
                    capture_output=True)
                if result.returncode != 0 or not out.exists():
                    print(f"REVIEW-IMG {name.split('_')[0]} skipped: could not convert")
                    continue
                data = base64.b64encode(out.read_bytes()).decode()
            print(f"REVIEW-IMG {name.split('_')[0]} {data}")
            printed += 1
    print(f"REVIEW-IMG printed {printed} image(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
