"""Source contract only; actual native evidence must come from CI."""
from pathlib import Path
import unittest


class IPadCommentsEvidenceArtifactTests(unittest.TestCase):
    def setUp(self):
        workflow = Path(__file__).resolve().parents[2] / ".github/workflows/ios.yml"
        self.text = workflow.read_text(encoding="utf-8")
        self.package = self.text.split(
            "      - name: Package standalone iPad Comments presenter evidence\n", 1
        )[1].split("      - name:", 1)[0]
        self.upload = self.text.split(
            "      - name: Upload standalone iPad Comments presenter evidence\n", 1
        )[1].split("      - name:", 1)[0]

    def test_always_publish_full_scoped_copies_or_explicit_status(self):
        for token in ("if: always()", "/tmp/ipad-comments-presenter-stream.log",
                      "/tmp/ipad-comments-presenter.log", "wc -c",
                      "bytes > 4194304", "missing", "empty", "oversize",
                      'cp "$source" "$evidence/$kind.log"', "complete-copy"):
            self.assertIn(token, self.package)
        self.assertNotIn("tail ", self.package)
        self.assertNotIn("head ", self.package)
        self.assertIn("if: always()", self.upload)
        self.assertIn("name: ipad-comments-presenter-signals", self.upload)
        self.assertIn("path: /tmp/ipad-comments-standalone/", self.upload)

    def test_original_native_bundle_and_strict_test_remain(self):
        original = self.text.split("      - name: Upload iPad UI evaluation artifacts\n", 1)[1]
        for token in ("/tmp/ipad-feed-ui.xcresult", "/tmp/ipad-feed-ui-screenshots",
                      "/tmp/ipad-comments-presenter.log", "/tmp/ipad-comments-presenter-stream.log"):
            self.assertIn(token, original)
        self.assertIn("testArcadePulseGameGridSocialActionsHaveTrue44ptTargets", self.text)
        self.assertIn("CODE_SIGNING_ALLOWED=NO 2>&1 | tee /tmp/ipad-feed-ui.log || {", self.text)


if __name__ == "__main__":
    unittest.main()
