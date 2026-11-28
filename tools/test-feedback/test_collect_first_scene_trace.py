import json
from pathlib import Path
import subprocess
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
        with patch.object(trace.subprocess, "run") as run:
            self.assertEqual(trace.collect("invalid", start)["capture_status"], "unavailable")
            run.assert_not_called()
            run.return_value = subprocess.CompletedProcess([], 0, stdout=entry("prepared"))
            self.assertEqual(trace.collect(udid, start)["stages"], ["prepared"])
            cmd = run.call_args.args[0]
            self.assertEqual(cmd[:6], ["xcrun", "simctl", "spawn", udid, "log", "show"])
            self.assertIn(start, cmd)
            self.assertIn("--info", cmd)
            self.assertIn("ndjson", cmd)
            self.assertEqual(run.call_args.kwargs["stderr"], subprocess.DEVNULL)
            run.return_value = subprocess.CompletedProcess([], 1, stdout=b"private-secret")
            self.assertEqual(trace.collect(udid, start), trace.report("unavailable"))
            run.side_effect = subprocess.TimeoutExpired("private-command", 30)
            self.assertEqual(trace.collect(udid, start), trace.report("unavailable"))

    def test_both_native_smoke_jobs_capture_and_upload_without_relaxing_test(self):
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/player-presentation.yml").read_text()
        for device in ("iphone", "ipad"):
            self.assertIn(f"--start-file /tmp/first-scene-{device}-start", workflow)
            self.assertIn(f"/tmp/player-presentation-{device}-first-scene.json", workflow)
            self.assertIn(f"steps.{device}.outputs.udid", workflow)
        self.assertEqual(workflow.count("collect_first_scene_trace.py \\"), 2)
        self.assertEqual(workflow.count("-only-testing:HephaestusUITests/PlayerSmokeTests"), 2)
        self.assertIn("set -o pipefail", workflow)
        self.assertIn("if: always()", workflow)


if __name__ == "__main__":
    unittest.main()
