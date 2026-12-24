"""A free Apple team must be able to sign Debug builds; Release keeps its capabilities."""
from pathlib import Path
import plistlib
import unittest

ROOT = Path(__file__).resolve().parents[2]
SETTING = "CODE_SIGN_ENTITLEMENTS"


class DebugSigningContractTests(unittest.TestCase):
    def app_settings(self, configuration):
        project = (ROOT / "Hephaestus.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        marker = f'/* {configuration} configuration for PBXNativeTarget "Hephaestus" */ = {{'
        self.assertEqual(project.count(marker), 1)
        return project.split(marker, 1)[1].split("};\n\t\t\tname =", 1)[0]

    def test_debug_asks_for_no_paid_capability(self):
        self.assertNotIn(SETTING, self.app_settings("Debug"))

    def test_release_keeps_apple_sign_in_and_game_links(self):
        self.assertIn(f"{SETTING} = Hephaestus/Hephaestus.entitlements;", self.app_settings("Release"))
        with open(ROOT / "Hephaestus/Hephaestus.entitlements", "rb") as f:
            entitlements = plistlib.load(f)
        self.assertEqual(entitlements["com.apple.developer.applesignin"], ["Default"])
        self.assertEqual(entitlements["com.apple.developer.associated-domains"],
                         ["applinks:html-5-game-generator.replit.app"])


if __name__ == "__main__":
    unittest.main()
