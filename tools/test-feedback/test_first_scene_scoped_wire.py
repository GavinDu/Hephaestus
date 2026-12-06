"""Synthetic wire fixtures, not native capture or provenance evidence."""
import unittest

from collect_first_scene_trace import STAGES
from first_scene_attempt_policy import group_attempts
from first_scene_scoped_wire import PREFIX, decode_scoped_message

SCOPE = "a" * 32


class ScopedWireTests(unittest.TestCase):
    def test_all_fixed_labels_and_bounds(self):
        for stage in STAGES | {"sceneAccepted", "watchdogTimedOut", "attemptRetired"}:
            for ordinal in (1, 65535):
                with self.subTest(stage=stage, ordinal=ordinal):
                    self.assertEqual(
                        decode_scoped_message(f"{PREFIX}{SCOPE} {ordinal} {stage}"),
                        ("decoded", {"scope": SCOPE, "ordinal": ordinal, "stage": stage}),
                    )

    def test_malformed_records_never_echo_input(self):
        for tail in (
            f"{SCOPE} 0 prepared", f"{SCOPE} 65536 prepared",
            f"{SCOPE} 01 prepared", f"{SCOPE} +1 prepared",
            f"{SCOPE} １ prepared", f"{SCOPE} 1 prepared\n",
            f"{SCOPE}  1 prepared", f"{SCOPE}\t1 prepared",
            f"{SCOPE} 1 prepared ", f"{SCOPE} 1 privateURL",
            f"{SCOPE} 1 prepared\x00", f"{SCOPE} 1 prepared\r",
            f"{SCOPE.upper()} 1 prepared", f"{SCOPE[:-1]}é 1 prepared",
            f"{SCOPE}0 1 prepared", f"{SCOPE[:-1]} 1 prepared",
            f"{SCOPE} 1 " + "a" * 100000,
            f"{SCOPE} 1 prepared {SCOPE}",
            PREFIX + f"{SCOPE} 1 prepared",
        ):
            with self.subTest(tail=tail[:80]):
                self.assertEqual(decode_scoped_message(PREFIX + tail), ("invalid", None))
        for value in (None, True, 1, [], {}, b"private", PREFIX.rstrip()):
            self.assertEqual(decode_scoped_message(value), ("invalid", None))

    def test_legacy_and_other_messages_are_not_scoped(self):
        for value in ("", "player first-scene trace: prepared",
                      "player first-scene document: 1 prepared", "unrelated"):
            self.assertEqual(decode_scoped_message(value), ("unrelated", None))

    def test_decode_and_group_without_public_identity(self):
        records = []
        for stage in ("prepared", "receiverAttached", "navigationStarted",
                      "navigationFinished", "watchdogTimedOut"):
            status, record = decode_scoped_message(f"{PREFIX}{SCOPE} 1 {stage}")
            self.assertEqual(status, "decoded")
            records.append(record)
        self.assertEqual(group_attempts(records, capture_complete=False),
                         {"status": "indeterminate", "attempts": []})
        result = group_attempts(records, capture_complete=True)
        self.assertEqual(result["status"], "classified")
        self.assertEqual(result["attempts"][0]["outcome"], "watchdogTimedOut")
        self.assertNotIn(SCOPE, repr(result))
        self.assertNotIn("ordinal", repr(result))


if __name__ == "__main__":
    unittest.main()
