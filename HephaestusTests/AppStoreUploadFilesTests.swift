import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// App Store Connect refuses an upload whose app bundle lacks an icon or a
/// privacy manifest. These read the built app, not the source files, so they
/// fail if either one drops out of the app target.
struct AppStoreUploadFilesTests {
    @Test func builtAppHasAnIcon() throws {
        let icons = try #require(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try #require(icons["CFBundlePrimaryIcon"] as? [String: Any])
        let files = try #require(primary["CFBundleIconFiles"] as? [String])
        let name = try #require(files.last)
        #expect(UIImage(named: name) != nil)
    }

    @Test func builtAppHasAPrivacyManifest() throws {
        let url = try #require(
            Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
                as? [String: Any])
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)

        // The app reads and writes its own UserDefaults, which needs a reason.
        let apis = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let defaults = try #require(apis.first {
            $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults"
        })
        #expect(defaults["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["CA92.1"])
    }
}
