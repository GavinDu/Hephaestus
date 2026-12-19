"""Source-only standalone iPhone smoke budget and strict gate contract (#898)."""
from pathlib import Path
import unittest


class IPhoneSmokeBudgetContractTests(unittest.TestCase):
    def setUp(self):
        workflow = (Path(__file__).resolve().parents[2] / ".github"
                    / "workflows" / "ios.yml").read_text(encoding="utf-8")
        self.job = workflow.split("  player-smoke:\n", 1)[1].split(
            "  public-package-failure-diagnostic:", 1)[0]
        self.setup, self.execution = self.job.split(
            "      - name: Run player smoke test\n", 1)

    def test_bounded_setup_and_execution_leave_nominal_evidence_headroom(self):
        self.assertIn("timeout-minutes: 45", self.setup)
        self.assertIn("id: smoke_device\n        timeout-minutes: 7", self.setup)
        self.assertIn("timeout-minutes: 35", self.execution)
        self.assertIn('xcrun simctl bootstatus "$UDID" -b', self.setup)
        self.assertIn('echo "udid=$UDID" >> "$GITHUB_OUTPUT"', self.setup)
        self.assertIn("UDID: ${{ steps.smoke_device.outputs.udid }}", self.execution)
        # The smoke runs against the local fake backend, never the live one.
        self.assertIn('tools/fake-backend/run.sh --simulator', self.setup)
        self.assertNotIn("replit.app", self.setup)
        self.assertNotIn("xcodebuild test -project", self.setup)

    def test_single_full_suite_strict_invocation_and_artifacts(self):
        self.assertEqual(self.execution.count("xcodebuild test -project"), 1)
        self.assertIn("-only-testing:HephaestusUITests/PlayerSmokeTests ", self.execution)
        self.assertNotIn("-skip-testing:", self.execution)
        self.assertIn("-parallel-testing-enabled NO", self.execution)
        self.assertIn("set -o pipefail", self.execution)
        self.assertIn("tee /tmp/smoke.log || {", self.execution)
        self.assertIn("exit 1; }", self.execution)
        self.assertNotIn("continue-on-error:", self.job)
        for step in ("Build test-feedback artifact", "Export iPhone smoke screenshot evidence",
                     "Upload smoke artifacts"):
            self.assertIn("      - name: " + step + "\n        if: always()", self.execution)
        self.assertIn("/tmp/smoke.xcresult", self.execution)


if __name__ == "__main__":
    unittest.main()
