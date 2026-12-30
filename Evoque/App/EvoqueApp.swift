import SwiftUI

@main
struct EvoqueApp: App {
    @StateObject private var session = SessionViewModel()

    var body: some Scene {
        WindowGroup {
            Group {
                switch session.state {
                case .restoring:
                    ProgressView("Opening your diary…")
                case .signedOut:
                    LoginView(session: session)
                case .signedIn(let accountID):
                    SignedInView(accountID: accountID, session: session)
                        .id(accountID)
                }
            }
            .tint(.accentColor)
            .task { await session.restore() }
        }
    }
}
