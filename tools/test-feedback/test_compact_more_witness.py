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

if __name__ == "__main__":
    unittest.main()
