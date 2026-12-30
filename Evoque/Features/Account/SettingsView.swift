import SwiftUI

struct SettingsView: View {
    @ObservedObject var session: SessionViewModel

    var body: some View {
        Form {
            Section("Account") {
                if case let .signedIn(id) = session.state {
                    LabeledContent("Sign-in method", value: providerName(id))
                }
                Button("Sign out", role: .destructive, action: session.signOut)
            }
        }
        .navigationTitle("Settings")
    }

    private func providerName(_ id: String) -> String {
        if id.hasPrefix("apple:") { return "Apple" }
        if id.hasPrefix("google:") { return "Google" }
        return "Test account"
    }
}
