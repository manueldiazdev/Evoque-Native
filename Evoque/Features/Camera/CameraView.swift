import AVFoundation
import SwiftUI

struct CameraView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @StateObject private var model: CameraViewModel
    @State private var showMeasurements = false

    init(mode: CameraMode, onCapture: @escaping @MainActor (Data) async throws -> Void) {
        _model = StateObject(wrappedValue: CameraViewModel(mode: mode, save: onCapture))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.phase {
            case .ready:
                if let device = model.device {
                    CameraPreview(camera: model.camera, device: device).ignoresSafeArea()
                }
                captureControls
            case .starting:
                ProgressView("Starting camera…").tint(.white)
            case .needsPermission:
                message("Allow camera access to take a face photo.", action: "Allow camera") {
                    Task { await model.requestPermission() }
                }
            case .denied:
                message("Enable camera access for Evoque in Settings.", action: "Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .restricted:
                message("Camera access is restricted on this device.")
            case .interrupted:
                message("The camera is in use. Capture will resume when it’s available.")
            case .unavailable(let reason):
                message(reason, action: "Try again") { Task { await model.activate() } }
            }
        }
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").frame(width: 46, height: 46).background(.black.opacity(0.65), in: Circle())
            }
            .accessibilityLabel("Close camera")
            .padding()
        }
        .foregroundStyle(.white)
        .navigationBarHidden(true)
        .task(id: scenePhase) {
            if scenePhase == .active { await model.activate() } else { model.deactivate() }
        }
        .onDisappear { model.deactivate() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification, object: model.camera.session)) { _ in
            model.interrupted()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification, object: model.camera.session)) { _ in
            Task { await model.resumeAfterInterruption() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification, object: model.camera.session)) { event in
            model.reportSessionFailure(event.userInfo?[AVCaptureSessionErrorKey] as? Error)
        }
        .onChange(of: model.routineFinished) { if $0 { dismiss() } }
        .alert("Photo unavailable", isPresented: Binding(
            get: { model.captureError != nil }, set: { if !$0 { model.captureError = nil } }
        )) {
            Button("OK") { model.captureError = nil }
        } message: {
            Text(model.captureError ?? "")
        }
    }

    private var captureControls: some View {
        VStack(spacing: 12) {
            if model.mode == .diary {
                HStack {
                    Spacer()
                    Button {
                        showMeasurements.toggle()
                    } label: {
                        Image(systemName: "viewfinder").frame(width: 46, height: 46).background(.black.opacity(0.65), in: Circle())
                    }
                    .accessibilityLabel(showMeasurements ? "Hide face measurements" : "Show face measurements")
                }
                if showMeasurements { measurements }
            }
            Spacer()
            if model.savedCount > 0 {
                Label("\(model.savedCount) saved to diary", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .padding(8).background(.black.opacity(0.65), in: Capsule())
            }
            if model.mode == .diary {
                Text(model.isCapturing ? "Saving photo…" : model.guidance.prompt)
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.black.opacity(0.65), in: Capsule())
            }
            Button { model.takePhoto() } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 3).frame(width: 76, height: 76)
                    Circle().fill(.white).frame(width: 62, height: 62)
                    if model.isCapturing { ProgressView().tint(.black) }
                }
            }
            .accessibilityLabel("Take photo")
            .disabled(model.isCapturing)
        }
        .padding()
    }

    private var measurements: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let face = model.face {
                Text("Pitch \(angle(face.pitch))   Yaw \(angle(face.yaw))   Roll \(angle(face.roll))")
                Text("X \(Int(face.bounds.minX))   Y \(Int(face.bounds.minY))   W \(Int(face.bounds.width))   H \(Int(face.bounds.height))")
            } else {
                Text("No single face detected")
            }
        }
        .font(.caption.monospacedDigit())
        .padding(10).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
    }

    private func angle(_ degrees: Double?) -> String {
        degrees.map { "\(Int($0.rounded()))°" } ?? "—"
    }

    private func message(_ text: String, action: String? = nil, perform: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "camera").font(.largeTitle)
            Text(text).multilineTextAlignment(.center)
            if let action { Button(action, action: perform).buttonStyle(.borderedProminent) }
        }
        .padding(32)
    }
}
