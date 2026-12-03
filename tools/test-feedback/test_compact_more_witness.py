"""Source-only checks for #882; native first-tap evidence is separate."""
from pathlib import Path
import unittest

class CompactMoreWitnessTests(unittest.TestCase):
    def setUp(self):
        self.source = (Path(__file__).resolve().parents[2] /
                       "Hephaestus/Views/Discover/DiscoverView.swift").read_text()

    def test_one_native_owner_and_deferred_dispatch(self):
        self.assertEqual(self.source.count(".sheet(isPresented: $compactMorePresented"), 1)
        self.assertEqual(self.source.count('UI_CREATOR_COMPACT_MORE_TAP_DELIVERED'), 1)
        self.assertEqual(self.source.count('UI_CREATOR_COMPACT_MORE_MOUNTED'), 1)
        self.assertEqual(self.source.count('UI_CREATOR_COMPACT_MORE_DISMISSED'), 1)
        self.assertEqual(self.source.count('UI_CREATOR_COMPACT_MORE_HOST_PRESENTED='), 1)
        self.assertIn('completeCompactMoreDismissal()', self.source)
        self.assertIn('.accessibilityIdentifier("feed.landscape.more")', self.source)
        self.assertIn('.accessibilityIdentifier("feed.landscape.more.scroll")', self.source)

    def test_debug_only_fixed_markers(self):
        lines = self.source.splitlines()
        for i, line in enumerate(lines):
            if 'UI_CREATOR_COMPACT_MORE_' in line:
                self.assertEqual(lines[i-1].strip(), '#if DEBUG')
                self.assertEqual(lines[i+1].strip(), '#endif')
                self.assertNotIn('game.id', line)
                self.assertNotIn('searchText', line)
                self.assertNotIn('ownerID', line)


class CompactMoreEvidenceWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.workflow = (Path(__file__).resolve().parents[2] /
                         ".github/workflows/player-presentation.yml").read_text()

    def block(self, start, end):
        return self.workflow.split(start, 1)[1].split(end, 1)[0]

    def test_iphone_live_capture_reuses_verified_ipad_exit_and_bound_contract(self):
        phone = self.block("          # #882:", "          xcodebuild test")
        pad = self.block("          # #867:", "          xcodebuild test")
        self.assertEqual(phone.replace("iphone", "ipad"), pad)
        self.assertIn("trap stop_comments_stream EXIT", phone)
        self.assertIn("ulimit -f 8192", phone)

    def test_iphone_package_reuses_verified_ipad_failure_paths_and_original_artifact(self):
        phone = self.block("      - name: Capture iPhone Comments presenter signals",
                           "      - name: Export iPhone UI screenshot evidence")
        pad = self.block("      - name: Capture iPad Comments presenter signals",
                         "      - name: Export iPad UI screenshot evidence")
        normalized = phone.replace("iphone-more-presenter-signals",
                                   "iphone-comments-presenter-signals")
        self.assertEqual(normalized.replace("iPhone", "iPad").replace("iphone", "ipad"), pad)
        self.assertIn("incomplete-collection-copy", phone)
        self.assertIn("name: player-presentation-iphone-more-presenter-signals", phone)
        original = self.block("      - name: Upload player smoke artifacts", "  ios-ipad-smoke:")
        for item in ("player-presentation-smoke.xcresult.zip",
                     "player-presentation-iphone-screenshots",
                     "player-presentation-iphone-comments-collection.txt"):
            self.assertIn(item, original)

if __name__ == "__main__":
    unittest.main()
