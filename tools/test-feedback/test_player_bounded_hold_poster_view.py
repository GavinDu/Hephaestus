"""Guard the attempt-owned bounded poster display integration (#853)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class BoundedHoldPosterViewTests(unittest.TestCase):
    def test_shipping_backdrop_uses_attempt_identity_and_revocation(self):
        src = (ROOT / "Hephaestus/Player/PixiPlayer.swift").read_text()
        backdrop = src.split("private var holdBackdrop: some View {", 1)[1].split(
            "private var holdLoadingOverlay", 1
        )[0]
        for marker in (
            "if let holdURL = admittedHoldPosterURL",
            "scenePhase == .active, !sessionRevoked, loadError == nil",
            "terminalNoSceneAttempt != attempt",
            "PlayerBoundedHoldPosterView(url: holdURL",
            ".id(PlayerHoldPosterViewIdentity(gameID: gameID, attempt: attempt, url: holdURL))",
            "Color.black",
            ".accessibilityHidden(true)",
        ):
            self.assertIn(marker, backdrop)
        self.assertNotIn("AsyncImage(", backdrop)

    def test_transport_then_decode_then_current_lease_publication(self):
        src = (ROOT / "Hephaestus/Player/PlayerBoundedHoldPosterView.swift").read_text()
        fetch = src.index("await PlayerBoundedHoldPosterTransport.fetch")
        decode = src.index("PlayerHoldPosterRasterDecoder.decode")
        publish = src.index("raster = decoded")
        guard = "lease.accepts(token, cancelled: Task.isCancelled)"
        self.assertLess(fetch, src.index(guard, fetch))
        self.assertLess(src.index(guard, fetch), decode)
        self.assertLess(decode, src.index(guard, decode))
        self.assertLess(src.index(guard, decode), publish)
        self.assertIn(".onDisappear {\n            lease.revoke()\n            raster = nil", src)
        for forbidden in ("AsyncImage(", "URLSession.shared", "UIImage(data:", "PlayerTelemetry", "WKWebView", "firstScene"):
            self.assertNotIn(forbidden, src)


if __name__ == "__main__":
    unittest.main()
