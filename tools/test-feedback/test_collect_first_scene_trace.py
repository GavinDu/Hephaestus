import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

import collect_first_scene_trace as trace


def entry(stage, **extra):
    data = {"subsystem": trace.SUBSYSTEM, "category": trace.CATEGORY,
            "eventMessage": trace.PREFIX + stage}
    data.update(extra)
    return json.dumps(data).encode()


class FirstSceneCaptureTests(unittest.TestCase):
    def test_only_exact_fixed_labels_in_order_and_no_metadata(self):
        raw = b"\n".join([
            entry("prepared", secret="private-token", timestamp="private-time"),
            entry("navigationStarted"),
            entry("prepared https://private.invalid/?token=secret"),
            entry("navigationFinished", subsystem="wrong"),
            entry("attachedReceived", category="wrong"),
            entry("reducerAccepted"),
            entry("sheetCallbackInvoked", processImagePath="private-path"),
        ])
        result = trace.parse_capture(raw)
        self.assertEqual(result["capture_status"], "captured")
        self.assertEqual(result["stages"], ["prepared", "navigationStarted",
                                           "reducerAccepted", "sheetCallbackInvoked"])
        self.assertFalse(result["attempt_correlation"])
        encoded = json.dumps(result)
        for secret in ("private", "token", "timestamp", "subsystem", "processImagePath"):
            self.assertNotIn(secret, encoded)

    def test_empty_partial_and_truncated_are_distinct(self):
        self.assertEqual(trace.parse_capture(b"")["capture_status"], "empty")
        partial = trace.parse_capture(b"secret malformed\n" + entry("prepared"))
        self.assertEqual(partial["capture_status"], "partial")
        self.assertEqual(partial["stages"], ["prepared"])
        self.assertNotIn("secret", json.dumps(partial))
        many = trace.parse_capture(b"\n".join([entry("prepared")] * 300 + [entry("reducerAccepted")]))
        self.assertEqual(many["capture_status"], "truncated")
        self.assertEqual(len(many["stages"]), trace.MAX_EVENTS)
        self.assertEqual(many["stages"][-1], "reducerAccepted")
        self.assertEqual(trace.parse_capture(b"x" * (trace.MAX_CAPTURE_BYTES + 1))["capture_status"],
                         "capture_limit")

    def test_real_command_fixed_scope_and_errors_do_not_escape(self):
        udid = "12345678-1234-1234-1234-123456789ABC"
        start = "2026-11-28 10:00:00"
        with patch.object(trace, "capture_command") as capture:
            self.assertEqual(trace.collect("invalid", start)["capture_status"], "unavailable")
            capture.assert_not_called()
            capture.return_value = ("ok", entry("prepared"))
            self.assertEqual(trace.collect(udid, start)["stages"], ["prepared"])
            cmd = capture.call_args.args[0]
            self.assertEqual(cmd[:6], ["xcrun", "simctl", "spawn", udid, "log", "show"])
            self.assertIn(start, cmd)
            self.assertIn("--info", cmd)
            self.assertIn("ndjson", cmd)
            capture.return_value = ("unavailable", b"private-secret")
            self.assertEqual(trace.collect(udid, start), trace.report("unavailable"))
            capture.return_value = ("capture_limit", b"private-secret")
            self.assertEqual(trace.collect(udid, start), trace.report("capture_limit"))

    def test_live_child_capture_exact_limit_and_one_byte_over(self):
        for count, expected in ((4096, "ok"), (4097, "capture_limit")):
            status, raw = trace.capture_command(
                [sys.executable, "-c", f"import os; os.write(1, b'x' * {count})"],
                limit=4096, timeout=5,
            )
            self.assertEqual(status, expected)
            self.assertEqual(len(raw), count if expected == "ok" else 0)

    def test_live_child_continuous_output_stops_at_limit(self):
        status, raw = trace.capture_command(
            [sys.executable, "-c", "import os\nwhile True: os.write(1, b'x' * 4096)"],
            limit=8192, timeout=5,
        )
        self.assertEqual((status, raw), ("capture_limit", b""))

    def test_live_child_timeout_and_nonzero_discard_partial_output(self):
        for program, timeout in (
            ("import os,time; os.write(1,b'private'); time.sleep(30)", 0.5),
            ("import os,sys; os.write(1,b'private'); sys.exit(2)", 5),
        ):
            status, raw = trace.capture_command(
                [sys.executable, "-c", program], limit=4096, timeout=timeout,
            )
            self.assertEqual((status, raw), ("unavailable", b""))

    def test_publication_revalidates_and_never_serializes_extra_fields(self):
        good = trace.report("captured", ["prepared", "reducerAccepted", "prepared"])
        good["token"] = "private-secret"
        good["attempt_correlation"] = True
        line = trace.publication_line(good)
        self.assertTrue(line.startswith("first_scene_evidence="))
        parsed = json.loads(line.split("=", 1)[1])
        self.assertEqual(parsed, trace.report("captured", good["stages"]))
        self.assertNotIn("private-secret", line)
        for invalid in (
                None, {"capture_status": "private-secret", "stages": []},
                trace.report("captured", ["prepared", "private-secret"]),
                trace.report("captured", ["prepared"] * (trace.MAX_EVENTS + 1)),
                trace.report("captured"), trace.report("empty", ["prepared"]),
                trace.report("truncated", ["prepared"]),
                {"capture_status": {}, "stages": []},
                {"capture_status": "captured", "stages": [{}]}):
            self.assertEqual(trace.publication_report(invalid), trace.report("unavailable"))
            self.assertNotIn("private-secret", trace.publication_line(invalid))
        many = trace.report("truncated", ["attachedBridgeRejected"] * trace.MAX_EVENTS)
        self.assertEqual(trace.publication_report(many), many)
        self.assertLess(len(trace.publication_line(many)), 8192)

    def test_missing_capture_does_not_claim_attempt_correlation(self):
        for status in ("empty", "partial", "unavailable", "capture_limit"):
            value = trace.report(status)
            self.assertEqual(trace.publication_report(value), value)
            self.assertFalse(json.loads(trace.publication_line(value).split("=", 1)[1])
                             ["attempt_correlation"])

    def test_both_native_smoke_jobs_capture_and_upload_without_relaxing_test(self):
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/player-presentation.yml").read_text()
        for device in ("iphone", "ipad"):
            self.assertIn(f"--start-file /tmp/first-scene-{device}-start", workflow)
            self.assertIn(f"/tmp/player-presentation-{device}-first-scene.json", workflow)
            self.assertIn(f"steps.{device}.outputs.udid", workflow)
            self.assertIn(f"name: player-presentation-{device}-first-scene-evidence", workflow)
            self.assertIn(f"path: /tmp/player-presentation-{device}-first-scene.json", workflow)
        self.assertEqual(workflow.count("collect_first_scene_trace.py \\"), 2)
        self.assertEqual(workflow.count("-only-testing:HephaestusUITests/PlayerSmokeTests"), 2)
        self.assertIn("set -o pipefail", workflow)
        self.assertIn("if: always()", workflow)


if __name__ == "__main__":
    unittest.main()
