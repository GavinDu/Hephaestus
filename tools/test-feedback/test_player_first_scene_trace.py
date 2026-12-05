"""Production source guard for fixed, nonce-owned first-scene diagnostics."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Hephaestus/Player/PixiPlayer.swift"

class FirstSceneTraceTests(unittest.TestCase):
    def test_trace_uses_native_owner_and_fixed_labels(self):
        src = SOURCE.read_text()
        trace = src.split("struct PlayerFirstSceneTrace {", 1)[1].split(
            "/// Compatibility façade", 1)[0]
        self.assertIn("nativeNonce == documentNonce", trace)
        self.assertIn("observed.insert(stage).inserted", trace)
        self.assertIn('"player first-scene trace: " + stage.rawValue', trace)
        self.assertIn("firstSceneTrace.prepare(nativeNonce: nonce)", src)
        self.assertEqual(src.count("documentEpochGate.invalidate()"), src.count(
            "documentEpochGate.invalidate()\n        firstSceneTrace.invalidate()"))
        emitter = src.split("private static func emitFirstSceneTrace(", 1)[1].split(
            "static func acceptsCurrentDocumentNonce", 1)[0]
        for marker in ("nonce == documentEpochGate.currentNonce",
                       "sessionFingerprint == credentialFingerprint()",
                       "ownsActiveAttachment(webView, lease: lease)",
                       "documentEpochGate.acceptsV2(nativeNonce)"):
            self.assertIn(marker, emitter)
        self.assertNotIn("PlayerTelemetry", emitter)
        self.assertIn("traceAttachedScene(.sheetCallbackInvoked, nonce: traceNonce)", src)
        delivery = src.split("private func reportAcceptedFirstSceneSubmission(", 1)[1].split(
            "private func handleMetric(", 1)[0]
        deferred = delivery.split("Task { @MainActor [weak self] in", 1)[1]
        self.assertIn("self.acceptsCurrentHostCallbacks", deferred)
        self.assertIn("captured: milestone, current: self.currentHostMilestone", deferred)
        self.assertIn("let view = self.attachedWebView", deferred)
        self.assertLess(deferred.index("ownsCurrentSceneDeliveryAttachment("),
                        deferred.index("permitsDeferredFirstSceneDelivery("))
        scope = src.split("static func ownsCurrentSceneDeliveryAttachment(", 1)[1].split(
            "static func ownsCurrentMetricAttachment(", 1)[0]
        self.assertIn("ownsActiveAttachment(webView, lease: lease)", scope)
        self.assertIn("cachedFingerprint: sessionFingerprint", scope)
        self.assertIn("currentFingerprint: credentialFingerprint()", scope)
        self.assertNotIn("DevLog", scope)
        self.assertNotIn("PlayerTelemetry", scope)
        scope_policy = src.split("static func permitsDeferredSceneDelivery(", 1)[1].split(
            "static func shouldPurge(", 1)[0]
        self.assertIn("guard let cachedFingerprint, !cachedFingerprint.isEmpty", scope_policy)
        self.assertIn("cachedFingerprint == currentFingerprint", scope_policy)
        self.assertLess(deferred.index("permitsDeferredFirstSceneDelivery("),
                        deferred.index("self.onFirstSceneRenderSubmit(milliseconds)"))
        policy = src.split("static func permitsDeferredFirstSceneDelivery(", 1)[1].split(
            "static func project(", 1)[0]
        for proof in ("captured.gameID == current.gameID",
                      "captured.attachmentLease == current.attachmentLease",
                      "nonce == current.nativeDocumentNonce",
                      "session == current.validatedRuntimeSessionID"):
            self.assertIn(proof, policy)
        self.assertIn("message.webView === view", src)
        self.assertIn("traceAttachedScene(.navigationFinished, nonce: traceNonce)", src)
        self.assertIn("traceAttachedScene(.metricAdmissionRejected, nonce: traceNonce)", src)
        self.assertLess(src.index("traceAttachedScene(.attachedBridgeAccepted, nonce: traceNonce)"),
                        src.index("handleMetric(body, runtimeSessionID: runtimeSessionID)"))
        self.assertIn("emitFirstSceneTrace(captured ? .speculativeAccepted : .speculativeRejected", src)

if __name__ == "__main__":
    unittest.main()
