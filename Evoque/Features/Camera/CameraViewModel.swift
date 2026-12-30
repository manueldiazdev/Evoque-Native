import AVFoundation
import SwiftUI

enum CameraMode {
    case diary, routine
}

@MainActor
final class CameraViewModel: ObservableObject {
    enum Phase {
        case starting, needsPermission, denied, restricted, ready, interrupted, unavailable(String)
    }

    let camera = CameraSession()
    let mode: CameraMode
    @Published private(set) var phase = Phase.starting
    @Published private(set) var device: AVCaptureDevice?
    @Published private(set) var guidance = FaceGuidance.findFace
    @Published private(set) var face: FaceReading?
    @Published private(set) var isCapturing = false
    @Published private(set) var savedCount = 0
    @Published var captureError: String?
    @Published private(set) var routineFinished = false

    private let save: @MainActor (Data) async throws -> Void
    private var tracker = FaceHoldTracker()
    private var activation: UUID?

    init(mode: CameraMode, save: @escaping @MainActor (Data) async throws -> Void) {
        self.mode = mode
        self.save = save
    }

    func activate() async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        activation = id
        isCapturing = false
        tracker.reset()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            phase = .needsPermission
        case .denied:
            phase = .denied
        case .restricted:
            phase = .restricted
        case .authorized:
            phase = .starting
            do {
                let onFaces: @Sendable ([FaceReading], TimeInterval) -> Void = { [weak self] faces, time in
                    Task { @MainActor in
                        guard let self, self.activation == id else { return }
                        self.updateFaceGuidance(faces, at: time)
                    }
                }
                let device = try await camera.start(onFaces: mode == .diary ? onFaces : nil)
                guard activation == id else { return }
                self.device = device
                phase = camera.session.isInterrupted ? .interrupted : .ready
            } catch {
                guard activation == id else { return }
                phase = .unavailable(error.localizedDescription)
            }
        @unknown default:
            phase = .restricted
        }
    }

    func requestPermission() async {
        let id = activation
        _ = await AVCaptureDevice.requestAccess(for: .video)
        guard activation != nil, activation == id else { return }
        await activate()
    }

    func deactivate() {
        activation = nil
        tracker.reset()
        guidance = .findFace
        face = nil
        isCapturing = false
        phase = .starting
        camera.stop()
    }

    func interrupted() {
        guard activation != nil else { return }
        tracker.reset()
        guidance = .findFace
        face = nil
        phase = .interrupted
    }

    func resumeAfterInterruption() async {
        guard activation != nil, case .interrupted = phase else { return }
        await activate()
    }

    func reportSessionFailure(_ error: Error?) {
        guard activation != nil else { return }
        deactivate()
        phase = .unavailable(error?.localizedDescription ?? CameraFailure.sessionUnavailable.localizedDescription)
    }

    private func updateFaceGuidance(_ faces: [FaceReading], at time: TimeInterval) {
        guard case .ready = phase, !isCapturing, captureError == nil else { return }
        face = faces.count == 1 ? faces.first : nil
        guidance = tracker.update(faces: faces, at: time)
        if guidance == .capture {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            takePhoto()
        }
    }

    func takePhoto() {
        guard case .ready = phase, let id = activation, !isCapturing, !routineFinished else { return }
        isCapturing = true
        tracker.reset()
        Task {
            defer {
                if activation == id {
                    isCapturing = false
                    guidance = .findFace
                }
            }
            do {
                let jpeg = try await camera.takePhoto()
                guard activation == id else { return }
                try await save(jpeg)
                guard activation == id else { return }
                savedCount += 1
                if mode == .routine { routineFinished = true }
            } catch {
                guard activation == id else { return }
                captureError = error.localizedDescription
            }
        }
    }
}
