import AuthenticationServices
import SwiftUI

struct LoginView: View {
    @ObservedObject var session: SessionViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var phraseIndex = 0
    @State private var window: UIWindow?

    private let phrases = [
        "Glow Big or Glow Home!", "Shine Bright Like a Diamond!", "Light Up the World!",
        "Stay Radiant, Stay You!", "Your Glow is Contagious!"
    ]

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("Evoque")
                .font(.custom("PlayfairDisplay-Bold", size: 58, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
            Text(phrases[phraseIndex])
                .font(.custom("PlayfairDisplay-Regular", size: 18, relativeTo: .body))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .id(phraseIndex)
            Spacer()
            SignInWithAppleButton(.signIn, onRequest: session.prepareAppleRequest) { result in
                Task { await session.finishAppleSignIn(result) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 52)
            .clipShape(Capsule())

            Button {
                Task { await session.signInWithGoogle(anchor: window) }
            } label: {
                HStack {
                    Image("GoogleMark").resizable().frame(width: 21, height: 21)
                    Text("Sign in with Google").font(.headline)
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(.white, in: Capsule())
                .overlay(Capsule().strokeBorder(.gray.opacity(0.35)))
            }
            #if DEBUG
            Button("Test Login", action: session.signInForTesting)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("testLogin")
            #endif
        }
        .disabled(session.isSigningIn)
        .padding(.horizontal, 26)
        .padding(.bottom, 24)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background(Color("DiaryBackground").ignoresSafeArea())
        .background(WindowReader(window: $window))
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                withAnimation(.easeInOut(duration: 0.5)) {
                    phraseIndex = (phraseIndex + 1) % phrases.count
                }
            }
        }
        .alert("Account", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK") { session.errorMessage = nil }
        } message: {
            Text(session.errorMessage ?? "")
        }
    }
}

/// The sign-in sheet must be anchored to the exact window that initiated it.
private struct WindowReader: UIViewRepresentable {
    @Binding var window: UIWindow?

    func makeUIView(context: Context) -> WindowView {
        let view = WindowView()
        view.didAttach = { newWindow in
            DispatchQueue.main.async { window = newWindow }
        }
        return view
    }

    func updateUIView(_ uiView: WindowView, context: Context) {}

    final class WindowView: UIView {
        var didAttach: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            didAttach?(window)
        }
    }
}
