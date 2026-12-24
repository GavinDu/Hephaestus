import SwiftUI

/// Which sign-in Profile offers. Release builds use Sign in with Apple.
/// Debug builds use the server's access code, because they are signed
/// without the Apple capability so that a free Apple team can install them.
enum ProfileSignInMethod {
    static func usesAccessCode(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        #if DEBUG
        // The UI tests of the shipping sign-in run in a Debug build too.
        return !arguments.contains("--ui-test-release-sign-in")
        #else
        return false
        #endif
    }
}

#if DEBUG
/// The access code field and its button, as rows of Profile's Account section.
struct AccessCodeSignInRows: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var code = ""
    @State private var isSigningIn = false
    /// What Profile shows under the rows; nil clears it.
    let show: (String?) -> Void

    private var isEmpty: Bool { code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        SecureField("Access code", text: $code)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit(signIn)
            .disabled(isSigningIn)
            .frame(minHeight: 44)
            .accessibilityIdentifier("profile.accessCode.field")
        Button(action: signIn) {
            Group {
                if isSigningIn {
                    ProgressView()
                } else {
                    Text("Sign in").fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity,
                   minHeight: ProfileAppleSignInLayout.buttonHeight(for: dynamicTypeSize) - 14)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isEmpty || isSigningIn)
        .accessibilityLabel("Sign in with access code")
        .accessibilityIdentifier("profile.accessCode.signIn")
        Text("This is a test version, so it signs in with your server's access code instead of Apple. Your games stay with this device, and a sign-in lasts 30 days.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func signIn() {
        guard !isEmpty, !isSigningIn else { return }
        isSigningIn = true
        show(nil)
        Task {
            let outcome = await AccessCodeSignIn().signIn(code: code)
            isSigningIn = false
            switch outcome {
            case .signedIn:
                code = ""
                show("Signed in. This session lasts 30 days.")
                DevLog.info(.api, "signed in with an access code")
            case .failed(let message):
                // Hidden text is easier to type again than to correct.
                if message == AccessCodeRejection.wrongCode.message { code = "" }
                show(message)
                DevLog.error(.api, "access code sign-in did not complete")
            }
        }
    }
}
#endif
