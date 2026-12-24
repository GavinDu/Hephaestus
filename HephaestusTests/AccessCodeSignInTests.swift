import Foundation
import Testing
@testable import Hephaestus

/// The access code sign-in of test builds. Every code and key here is made up.
@MainActor
struct AccessCodeSignInTests {
    private static let keptKey = String(repeating: "k", count: 43)

    /// Stands in for the Keychain and the server.
    @MainActor
    private final class Device {
        var key: AccessCodeDeviceKey.Lookup = .missing
        var canSaveKey = true
        var canSaveSession = true
        var answer: Result<String, Error> = .success("session")
        var sent: [(code: String, key: String)] = []
        var session: String?

        func signIn(_ code: String) async -> AccessCodeSignIn.Outcome {
            await AccessCodeSignIn(
                loadKey: { self.key },
                saveKey: { new in
                    if self.canSaveKey { self.key = .found(new) }
                    return self.canSaveKey
                },
                forgetKey: { self.key = .missing },
                exchange: { code, key in
                    self.sent.append((code, key))
                    return try self.answer.get()
                },
                saveSession: { token in
                    if self.canSaveSession { self.session = token }
                    return self.canSaveSession
                }
            ).signIn(code: code)
        }
    }

    @Test func aFirstSignInMakesAKeyTheServerAccepts() async {
        let device = Device()
        #expect(await device.signIn("  practice-code \n") == .signedIn)
        #expect(device.session == "session")
        #expect(device.sent.first?.code == "practice-code")
        #expect(AccessCodeDeviceKey.isValid(device.sent.first?.key ?? ""))
        #expect(device.key == .found(device.sent.first?.key ?? ""))
    }

    @Test func signingInAgainKeepsTheSameAccount() async {
        let device = Device()
        _ = await device.signIn("practice-code")
        device.session = nil // signed out
        #expect(await device.signIn("practice-code") == .signedIn)
        #expect(device.sent.count == 2)
        #expect(device.sent[0].key == device.sent[1].key)
    }

    @Test func aWrongCodeKeepsTheKeyAndTheDeviceSignedOut() async {
        let device = Device()
        device.key = .found(Self.keptKey)
        device.answer = .failure(AccessCodeRejection.wrongCode)
        #expect(await device.signIn("nope-nope") == .failed(AccessCodeRejection.wrongCode.message))
        #expect(device.key == .found(Self.keptKey))
        #expect(device.session == nil)
    }

    @Test func aDeletedAccountGetsANewKeyOnTheNextTry() async {
        let device = Device()
        device.key = .found(Self.keptKey)
        device.answer = .failure(AccessCodeRejection.accountDeleted)
        #expect(await device.signIn("practice-code") == .failed(AccessCodeRejection.accountDeleted.message))
        device.answer = .success("session")
        #expect(await device.signIn("practice-code") == .signedIn)
        #expect(device.sent[1].key != Self.keptKey)
    }

    @Test func aSilentKeychainNeverReplacesTheKey() async {
        let device = Device()
        device.key = .unavailable
        #expect(await device.signIn("practice-code") == .failed(AccessCodeSignIn.keychainMessage))
        #expect(device.sent.isEmpty)
        #expect(device.key == .unavailable)
    }

    @Test func nothingIsSentWithoutACodeOrAKeptKey() async {
        let device = Device()
        #expect(await device.signIn("   ") != .signedIn)
        device.canSaveKey = false
        #expect(await device.signIn("practice-code") == .failed(AccessCodeSignIn.keychainMessage))
        #expect(device.sent.isEmpty)
    }

    @Test func aSessionThatCannotBeSavedIsNotCalledSignedIn() async {
        let device = Device()
        device.canSaveSession = false
        #expect(await device.signIn("practice-code") == .failed(AccessCodeSignIn.keychainMessage))
    }

    @Test func serverRefusalsAreReadFromTheirFixedCodes() {
        func read(_ status: Int, _ body: String) -> AccessCodeRejection? {
            AccessCodeRejection.from(status: status, body: Data(body.utf8))
        }
        #expect(read(404, #"{"error":"web_sign_in_off","message":"private text"}"#) == .switchedOff)
        #expect(read(404, "404 page not found") == .switchedOff)
        #expect(read(401, #"{"error":"wrong_access_code","message":"private text"}"#) == .wrongCode)
        #expect(read(429, #"{"error":"too_many_attempts"}"#) == .tooManyAttempts)
        #expect(read(403, #"{"error":"account_deleted"}"#) == .accountDeleted)
        #expect(read(400, #"{"error":"invalid_device_key"}"#) == .badDeviceKey)
        #expect(read(500, "oops") == nil)
        for refusal in [AccessCodeRejection.switchedOff, .wrongCode, .tooManyAttempts, .accountDeleted, .badDeviceKey] {
            #expect(!refusal.message.contains("private text"))
        }
    }

    @Test func otherFailuresGetPlainMessages() {
        #expect(AccessCodeSignIn.message(for: URLError(.notConnectedToInternet)).contains("offline"))
        #expect(AccessCodeSignIn.message(for: URLError(.timedOut)).contains("isn't answering"))
        #expect(!AccessCodeSignIn.message(for: APIError.badStatus(502)).contains("502"))
    }

    @Test func madeKeysAreRandomAndURLSafe() throws {
        let first = try #require(AccessCodeDeviceKey.make())
        let second = try #require(AccessCodeDeviceKey.make())
        #expect(AccessCodeDeviceKey.isValid(first))
        #expect(first != second)
        #expect(!AccessCodeDeviceKey.isValid(String(repeating: "k", count: 31)))
        #expect(!AccessCodeDeviceKey.isValid(String(repeating: "k", count: 129)))
        #expect(!AccessCodeDeviceKey.isValid(String(repeating: "k", count: 40) + "+/="))
    }

    @Test func deletingAnAccountForgetsOnlyAnAccessCodeKey() {
        var forgotten = 0
        AccessCodeSignIn.accountWasDeleted("apple:000123", forgetKey: { forgotten += 1 })
        #expect(forgotten == 0)
        AccessCodeSignIn.accountWasDeleted("web:abc", forgetKey: { forgotten += 1 })
        #expect(forgotten == 1)
    }

    /// What the practice server really sends for an account without games.
    @Test func aNewAccountsProfileLoadsWithoutPosts() throws {
        let body = #"{"avatar_url":"","creator_id":"web:abc","display_name":"","follower_count":0,"following_count":0,"is_following":false,"is_friend":false,"post_count":0,"posts":null}"#
        let profile = try JSONDecoder().decode(CreatorProfile.self, from: Data(body.utf8))
        #expect(profile.creator_id == "web:abc")
        #expect(profile.posts.isEmpty)
    }

    @Test func testBuildsAskForTheCodeUnlessATestWantsTheShippingScreen() {
        #expect(ProfileSignInMethod.usesAccessCode(arguments: []))
        #expect(!ProfileSignInMethod.usesAccessCode(arguments: ["--ui-test-release-sign-in"]))
    }
}
