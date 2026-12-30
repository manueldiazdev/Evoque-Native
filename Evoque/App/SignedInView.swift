import SwiftUI

/// Owns navigation and the diary for exactly one signed-in account.
struct SignedInView: View {
    private enum Destination: Hashable {
        case routine
        case settings
    }

    let accountID: String
    @ObservedObject var session: SessionViewModel
    @StateObject private var diary: DiaryViewModel
    @State private var path: [Destination] = []
    @State private var showingCamera = false

    init(accountID: String, session: SessionViewModel) {
        self.accountID = accountID
        self.session = session
        _diary = StateObject(wrappedValue: DiaryViewModel(accountID: accountID))
    }

    var body: some View {
        NavigationStack(path: $path) {
            DiaryHomeView(
                model: diary,
                onCamera: { showingCamera = true },
                onRoutine: { path.append(.routine) },
                onSettings: { path.append(.settings) },
                onSignOut: { session.signOut() }
            )
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .routine:
                    RoutineView(accountID: accountID, diary: diary)
                case .settings:
                    SettingsView(session: session)
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraView(mode: .diary) { jpeg in
                _ = try await diary.savePhoto(jpeg)
            }
        }
        .task { await diary.load() }
    }
}
