"""Source contract only; actual native evidence must come from CI."""
from pathlib import Path
import os
import subprocess
import tempfile
import textwrap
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


class IPadPresentationCommentsEvidenceTests(unittest.TestCase):
    """Exercise the shell package and exit trap with temporary test-only logs."""

    def setUp(self):
        path = Path(__file__).resolve().parents[2] / ".github/workflows/player-presentation.yml"
        self.text = path.read_text(encoding="utf-8")
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def step(self, name):
        return self.text.split("      - name: " + name + "\n", 1)[1].split(
            "\n      - name:", 1
        )[0]

    def script(self, name):
        script = self.step(name).split("        run: |\n", 1)[1]
        # Ignore workflow-level comments after the last shell command.
        lines = []
        for line in script.splitlines():
            if line and not line.startswith("          "):
                break
            lines.append(line)
        return textwrap.dedent("\n".join(lines)).replace("/tmp/", str(self.root) + "/")

    def write(self, suffix, data):
        (self.root / ("player-presentation-ipad-comments-" + suffix)).write_bytes(data)

    def package(self):
        name = "Package standalone iPad Player Presentation Comments evidence"
        subprocess.run(["bash", "-e", "-o", "pipefail", "-c", self.script(name)],
                       check=True, capture_output=True, timeout=10)
        out = self.root / "player-presentation-ipad-comments-standalone"
        return out, (out / "status.txt").read_text()

    def test_fixed_categories_same_simulator_and_original_smoke(self):
        smoke = self.step("Run iPad player smoke test")
        show = self.step("Capture iPad Comments presenter signals")
        for step in (smoke, show):
            self.assertIn('$' + '{{ steps.ipad.outputs.udid }}', step)
            self.assertIn("ulimit -f 8192", step)
            self.assertIn('subsystem == "ai.tinydream.Hephaestus" AND (category == "ArcadePulseComments" OR category == "ArcadePulseSidebar" OR category == "ArcadePulseCreator")', step)
        self.assertLess(smoke.index("log stream"), smoke.index("xcodebuild test"))
        self.assertIn("trap stop_comments_stream EXIT", smoke)
        self.assertIn("-only-testing:HephaestusUITests/PlayerSmokeTests", smoke)
        self.assertIn("-parallel-testing-enabled NO", smoke)
        self.assertIn("CODE_SIGNING_ALLOWED=NO 2>&1 | tee", smoke)
        upload = self.step("Upload standalone iPad Player Presentation Comments evidence")
        self.assertIn("if: always()", upload)
        self.assertIn("name: player-presentation-ipad-comments-presenter-signals", upload)
        original = self.step("Upload iPad smoke artifacts")
        self.assertIn("/tmp/player-presentation-ipad.xcresult.zip", original)
        self.assertIn("/tmp/player-presentation-ipad-screenshots", original)
        self.assertIn("/tmp/player-presentation-ipad-comments-presenter.log", original)

    def test_complete_bytes_and_collection_metadata_preserved(self):
        stream = b"2026-12-02 12:00:00.123 test-only marker\n"
        show = b"test-only show\n"
        self.write("presenter-stream.log", stream)
        self.write("presenter.log", show)
        self.write("collection.txt", b"requested-stop=yes\nstream-exit=143\ntest-exit=65\n")
        self.write("show-status.txt", b"show-exit=0\n")
        out, status = self.package()
        self.assertEqual(status, "stream complete-copy\nshow complete-copy\n")
        self.assertEqual((out / "stream.log").read_bytes(), stream)
        self.assertEqual((out / "show.log").read_bytes(), show)
        self.assertIn("test-exit=65", (out / "collection.txt").read_text())

    def test_missing_and_empty_reported_without_fake_logs(self):
        self.write("presenter.log", b"")
        out, status = self.package()
        for expected in ("collection missing", "show-collection missing", "stream missing", "show empty"):
            self.assertIn(expected, status)
        self.assertFalse((out / "stream.log").exists())
        self.assertFalse((out / "show.log").exists())

    def test_oversize_and_early_exit_never_claim_complete(self):
        self.write("presenter-stream.log", b"x" * 4194305)
        self.write("presenter.log", b"test-only partial show\n")
        self.write("collection.txt", b"requested-stop=no\nstream-exit=153\n")
        self.write("show-status.txt", b"show-exit=1\n")
        out, status = self.package()
        self.assertIn("stream oversize", status)
        self.assertFalse((out / "stream.log").exists())
        self.assertIn("show incomplete-collection-copy", status)
        self.assertEqual((out / "show.log").read_bytes(), b"test-only partial show\n")

    def test_failed_stream_within_limit_is_explicitly_incomplete(self):
        self.write("presenter-stream.log", b"test-only partial stream\n")
        self.write("collection.txt", b"requested-stop=no\nstream-exit=1\n")
        out, status = self.package()
        self.assertIn("stream incomplete-collection-copy", status)
        self.assertEqual((out / "stream.log").read_bytes(), b"test-only partial stream\n")

    def test_exit_trap_preserves_success_and_failure_and_reaps_stream(self):
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        for name, body in {
            "xcrun": '#!/bin/bash\nprintf "test-only stream marker\\n"\nexec sleep 60\n',
            "xcodebuild": '#!/bin/bash\nsleep 0.2\nexit "$MOCK_TEST_EXIT"\n',
        }.items():
            script = bin_dir / name
            script.write_text(body)
            script.chmod(0o755)
        script = self.script("Run iPad player smoke test").replace(
            '$' + '{{ steps.ipad.outputs.udid }}', "test-only-device"
        )
        for code in (0, 65):
            env = dict(os.environ, PATH=str(bin_dir) + os.pathsep + os.environ["PATH"],
                       XCODE_PROJECT="test-only", XCODE_SCHEME="test-only",
                       MOCK_TEST_EXIT=str(code))
            run = subprocess.run(["bash", "-e", "-o", "pipefail", "-c", script],
                                 env=env, capture_output=True, timeout=10)
            self.assertEqual(run.returncode, code, run.stderr.decode())
            status = (self.root / "player-presentation-ipad-comments-collection.txt").read_text()
            self.assertIn("requested-stop=yes", status)
            self.assertIn("test-exit=" + str(code), status)
            self.assertIn("stream-exit=143", status)


if __name__ == "__main__":
    unittest.main()
