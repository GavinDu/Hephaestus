"""Synthetic normalized policy fixtures; never real simulator evidence."""
import json
import unittest

from collect_first_scene_trace import MAX_EVENTS
from first_scene_attempt_policy import group_attempts

A = "a" * 32
B = "b" * 32


def row(scope, ordinal, stage):
    return {"scope": scope, "ordinal": ordinal, "stage": stage}


def attempt(scope=A, ordinal=1, outcome="watchdogTimedOut"):
    stages = ["prepared", "receiverAttached", "navigationStarted", "navigationFinished"]
    if outcome == "sceneAccepted":
        stages.extend(("reducerAccepted", "sheetCallbackInvoked"))
    return [row(scope, ordinal, s) for s in stages + [outcome]]


class AttemptPolicyTests(unittest.TestCase):
    def classify(self, records):
        return group_attempts(records, capture_complete=True)

    def test_same_ordinal_in_different_processes(self):
        records = attempt(A, 1) + attempt(B, 1, "sceneAccepted")
        result = self.classify(records)
        self.assertEqual(result["status"], "classified")
        self.assertEqual([a["outcome"] for a in result["attempts"]],
                         ["watchdogTimedOut", "sceneAccepted"])
        serialized = json.dumps(result)
        for private in (A, B, "scope", "ordinal"):
            self.assertNotIn(private, serialized)

    def test_interleaved_distinct_scopes(self):
        first, second = attempt(A), attempt(B, outcome="attemptRetired")
        result = self.classify([item for pair in zip(first, second) for item in pair])
        self.assertEqual(result["status"], "classified")
        self.assertEqual([a["outcome"] for a in result["attempts"]],
                         ["watchdogTimedOut", "attemptRetired"])

    def test_retirement_is_not_scene_acceptance(self):
        self.assertEqual(self.classify(attempt(outcome="attemptRetired"))["attempts"][0]["outcome"],
                         "attemptRetired")

    def test_incomplete_duplicate_conflicting_and_stale(self):
        valid = attempt()
        for records in (
            valid[:-1], valid[1:], valid + valid, valid + [row(A, 1, "sceneAccepted")],
            valid[:1] + valid, valid[:-1] + [row(A, 1, "receiverAttached")],
            valid[:1] + attempt(A, 2) + valid[1:],
            attempt(A, 2) + attempt(A, 1),
            valid[:2] + valid[-1:],
            valid[:-1] + [row(A, 1, "sceneAccepted")],
            valid + [row(A, 1, "sheetCallbackInvoked")],
        ):
            with self.subTest(records=records):
                self.assertEqual(self.classify(records),
                                 {"status": "indeterminate", "attempts": []})

    def test_invalid_records_never_export_input(self):
        valid = attempt()
        for invalid in (
            row("private-token", 1, "prepared"), row(A, True, "prepared"),
            row(A, 0, "prepared"), row(A, 65536, "prepared"),
            row(A, 1, "https://private.example"), row(A, 1, []),
            {"scope": A, "ordinal": 1, "stage": "prepared", "secret": "private"},
            None, [],
        ):
            with self.subTest(invalid=invalid):
                self.assertEqual(self.classify(valid + [invalid]),
                                 {"status": "invalid", "attempts": []})

    def test_causal_order_without_assuming_attachment_order(self):
        cold = attempt()
        prewarm = [cold[0], cold[2], cold[3], cold[1], cold[4]]
        self.assertEqual(self.classify(cold)["status"], "classified")
        self.assertEqual(self.classify(prewarm)["status"], "classified")
        for invalid in (
            [cold[0], cold[1], cold[3], cold[2], cold[4]],
            [cold[0], row(A, 1, "attachedReceived")] + cold[1:],
            cold[:-1] + [row(A, 1, "attachedBridgeAccepted"), cold[-1]],
            cold[:-1] + [row(A, 1, "speculativeAccepted"), cold[-1]],
            cold[:-1] + [row(A, 1, "reducerAccepted"),
                         row(A, 1, "sceneAccepted")],
        ):
            self.assertEqual(self.classify(invalid),
                             {"status": "indeterminate", "attempts": []})


    def test_explicit_early_retirement_and_later_complete_attempt(self):
        for prefix in (
            ("prepared",),
            ("prepared", "receiverAttached"),
            ("prepared", "navigationStarted"),
            ("prepared", "navigationStarted", "navigationFinished"),
            ("prepared", "navigationStarted", "speculativeReceived",
             "speculativeAccepted"),
        ):
            with self.subTest(prefix=prefix):
                early = [row(A, 1, stage) for stage in (*prefix, "attemptRetired")]
                result = self.classify(early + attempt(A, 2, "sceneAccepted"))
                self.assertEqual(result["status"], "classified")
                self.assertEqual(result["attempts"][0],
                                 {"outcome": "attemptRetired",
                                  "stages": [*prefix, "attemptRetired"]})
                self.assertEqual(result["attempts"][1]["outcome"], "sceneAccepted")
                self.assertNotIn(A, json.dumps(result))

    def test_early_retirement_does_not_relax_other_terminal_requirements(self):
        for stage in ("watchdogTimedOut", "sceneAccepted"):
            with self.subTest(stage=stage):
                self.assertEqual(self.classify([row(A, 1, "prepared"), row(A, 1, stage)]),
                                 {"status": "indeterminate", "attempts": []})
        early = [row(A, 1, "prepared"), row(A, 1, "attemptRetired")]
        self.assertEqual(group_attempts(early, capture_complete=False),
                         {"status": "indeterminate", "attempts": []})

    def test_early_retirement_rejects_missing_prepare_and_conflicting_events(self):
        early = [row(A, 1, "prepared"), row(A, 1, "attemptRetired")]
        for records in (
            early[1:],
            early[:1],
            early + [row(A, 1, "attemptRetired")],
            early + [row(A, 1, "sceneAccepted")],
            early + [row(A, 1, "navigationStarted")],
            early[:1] + [row(A, 1, "navigationFinished")] + early[1:],
            early[:1] + [row(A, 1, "attachedBridgeAccepted")] + early[1:],
            early[:1] + attempt(A, 2) + early[1:],
        ):
            with self.subTest(records=records):
                self.assertEqual(self.classify(records),
                                 {"status": "indeterminate", "attempts": []})

    def test_bounds_and_incomplete_capture(self):
        records = []
        for ordinal in range(1, MAX_EVENTS // 5 + 1):
            records.extend(attempt(A, ordinal))
        # Add one valid optional stage before the last terminal so this
        # exercises the exact publication bound and one-event overflow.
        self.assertEqual(MAX_EVENTS % 5, 1)
        records.insert(-1, row(A, MAX_EVENTS // 5, "speculativeReceived"))
        self.assertEqual(len(records), MAX_EVENTS)
        self.assertEqual(self.classify(records)["status"], "classified")
        self.assertEqual(self.classify(records + [row(B, 1, "prepared")])["status"],
                         "overflow")
        for incomplete in (False, None, 1):
            self.assertEqual(group_attempts(records, capture_complete=incomplete),
                             {"status": "indeterminate", "attempts": []})
        self.assertEqual(self.classify([]), {"status": "empty", "attempts": []})


if __name__ == "__main__":
    unittest.main()
