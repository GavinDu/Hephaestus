import Foundation
import Testing
@testable import Hephaestus

/// Pure current-Coordinator admission; never emits a social event or score.
struct PlayerRuntimeMetricDispatchPolicyTests {
    private func mayStart(
        owner: Bool = true, running: Bool = true, cancelled: Bool = false,
        expected: String = "session_current", current: String? = "session_current"
    ) -> Bool {
        PlayerRuntimeMetricDispatchPolicy.mayStart(
            ownsCurrentAttachment: owner,
            permitsRuntimeEvents: running,
            taskCancelled: cancelled,
            expectedSessionID: expected,
            currentSessionID: current
        )
    }

    @Test func onlyCurrentAttachmentAndCurrentDocumentSessionMayStartSocialMetrics() {
        #expect(mayStart())
        #expect(!mayStart(owner: false))
        #expect(!mayStart(running: false))
        #expect(!mayStart(cancelled: true))
        #expect(!mayStart(current: nil))
        #expect(!mayStart(expected: "old_session"))
        #expect(!mayStart(current: "successor_session"))
        #expect(!mayStart(expected: "", current: ""))
        #expect(!mayStart(expected: "bad session", current: "bad session"))
        #expect(mayStart(expected: String(repeating: "x", count: 128),
                         current: String(repeating: "x", count: 128)))
        #expect(!mayStart(expected: String(repeating: "x", count: 129),
                          current: String(repeating: "x", count: 129)))
        #expect(!mayStart(expected: "owner \n token", current: "owner \n token"))
        #expect(!mayStart(expected: "é", current: "é"))
    }

    @Test func staleAsyncMetricNeverAdmitsAfter160NavigationOrLeaseTransitions() {
        for cycle in 0..<160 {
            let retired = "old_runtime_\(cycle)"
            let successor = "new_runtime_\(cycle)"
            #expect(PlayerRuntimeMetricDispatchPolicy.mayStart(
                ownsCurrentAttachment: true, permitsRuntimeEvents: true,
                taskCancelled: false, expectedSessionID: retired,
                currentSessionID: retired
            ))
            // After a navigation, the same WebView can still be physically
            // present. A different valid document session must reject old work.
            #expect(!PlayerRuntimeMetricDispatchPolicy.mayStart(
                ownsCurrentAttachment: true, permitsRuntimeEvents: true,
                taskCancelled: false, expectedSessionID: retired,
                currentSessionID: successor
            ))
            // A new SwiftUI Coordinator can take the same view/URL. Its
            // attachment lease must not permit old tasks to emit metrics.
            #expect(!PlayerRuntimeMetricDispatchPolicy.mayStart(
                ownsCurrentAttachment: false, permitsRuntimeEvents: true,
                taskCancelled: false, expectedSessionID: retired,
                currentSessionID: retired
            ))
            // A detached/terminated launch or task cancellation also revokes.
            #expect(!PlayerRuntimeMetricDispatchPolicy.mayStart(
                ownsCurrentAttachment: true, permitsRuntimeEvents: false,
                taskCancelled: false, expectedSessionID: retired,
                currentSessionID: retired
            ))
            #expect(!PlayerRuntimeMetricDispatchPolicy.mayStart(
                ownsCurrentAttachment: true, permitsRuntimeEvents: true,
                taskCancelled: true, expectedSessionID: retired,
                currentSessionID: retired
            ))
        }
    }

    @MainActor @Test func metricRequestCannotUseSuccessorCredentialAcross160Rotations() {
        let url = URL(string: "https://example.invalid/v1/telemetry/social-event")!
        let anonymous = BackendConfig.sessionFingerprint(token: nil)
        var request = URLRequest(url: url)
        #expect(BackendConfig.metricCredentialMatches(expected: anonymous, request: request, current: anonymous))
        for cycle in 0..<160 {
            let originalToken = "test-original-\(cycle)"
            let successorToken = "test-successor-\(cycle)"
            let original = BackendConfig.sessionFingerprint(token: originalToken)
            let successor = BackendConfig.sessionFingerprint(token: successorToken)
            request.setValue("Bearer " + originalToken, forHTTPHeaderField: "Authorization")
            #expect(BackendConfig.metricCredentialMatches(expected: original, request: request, current: original))
            #expect(!BackendConfig.metricCredentialMatches(expected: original, request: request, current: successor))
            request.setValue("Bearer " + successorToken, forHTTPHeaderField: "Authorization")
            #expect(!BackendConfig.metricCredentialMatches(expected: original, request: request, current: original))
            #expect(!BackendConfig.metricCredentialMatches(expected: original, request: request, current: successor))
            #expect(!BackendConfig.metricCredentialMatches(expected: anonymous, request: request, current: anonymous))
            request.setValue(nil, forHTTPHeaderField: "Authorization")
            #expect(!BackendConfig.metricCredentialMatches(expected: original, request: request, current: original))
            request.setValue("Basic invalid", forHTTPHeaderField: "Authorization")
            #expect(!BackendConfig.metricCredentialMatches(expected: anonymous, request: request, current: anonymous))
        }
    }

    @MainActor @Test func metricCredentialRejectsAmbiguousHeaderAndLegacyIdentity() {
        let url = URL(string: "https://example.invalid/v1/telemetry/social-event")!
        for token in ["a b", "a,b", "a;b", "a:b", "a=b", "=", "a/b+c_-.~=="] {
            let digest = BackendConfig.sessionFingerprint(token: token)
            var request = URLRequest(url: url)
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            #expect(BackendConfig.metricCredentialMatches(expected: digest, request: request, current: digest) == (token == "a/b+c_-.~=="))
        }
        let anonymous = BackendConfig.sessionFingerprint(token: nil)
        var legacy = URLRequest(url: url)
        legacy.setValue("fixture", forHTTPHeaderField: "X-User-ID")
        #expect(!BackendConfig.metricCredentialMatches(expected: anonymous, request: legacy, current: anonymous))
        let bearer = BackendConfig.sessionFingerprint(token: "fixture-token")
        legacy.setValue("Bearer fixture-token", forHTTPHeaderField: "Authorization")
        #expect(!BackendConfig.metricCredentialMatches(expected: bearer, request: legacy, current: bearer))
    }
}
