"""Source contract for isolated, bounded post-transport poster decoding."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class RasterDecoderSourceTests(unittest.TestCase):
    def test_source_admission_precedes_thumbnail_and_output_check_follows(self):
        src = (ROOT / "Hephaestus/Player/PlayerHoldPosterRasterDecoder.swift").read_text()
        decode = src.split("static func decode(", 1)[1]
        thumb = decode.index("CGImageSourceCreateThumbnailAtIndex")
        for marker in ("PlayerHoldPosterResponseBudget.maximumBytes",
                       "UTType.png.identifier, UTType.jpeg.identifier",
                       "CGImageSourceGetCount(source) == 1",
                       "CGImageSourceGetStatus(source) == .statusComplete",
                       "CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete",
                       "PlayerHoldPosterResponseBudget.dimensionsAllowed",
                       "kCGImageSourceThumbnailMaxPixelSize: maximumDimension"):
            self.assertLess(decode.index(marker), thumb)
        self.assertGreater(decode.index("outputAllowed(width: raster.width"), thumb)
        self.assertLess(decode.index("outputAllowed(width: raster.width"), decode.index("return raster"))
        self.assertIn("bytesPerRow <= maximumReturnedBytes / height", src)
        self.assertNotIn("UIImage(data:", src)
        self.assertNotIn("CGImageSourceCreateImageAtIndex(", src)
        self.assertGreaterEqual(decode.count("!Task.isCancelled"), 3)

    def test_seam_does_not_change_shipping_handoff(self):
        src = (ROOT / "Hephaestus/Player/PlayerHoldPosterRasterDecoder.swift").read_text()
        self.assertNotIn("PlayerTelemetry", src)
        self.assertNotIn("URLSession", src)
        self.assertNotIn("WKWebView", src)


if __name__ == "__main__":
    unittest.main()
