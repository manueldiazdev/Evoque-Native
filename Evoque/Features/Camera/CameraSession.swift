import AVFoundation
import UIKit
import Vision

enum CameraFailure: LocalizedError {
    case noFrontCamera, configuration, sessionUnavailable, capture

    var errorDescription: String? {
        switch self {
        case .noFrontCamera: return "This device has no front camera available."
        case .configuration: return "Evoque couldn’t start the camera."
        case .sessionUnavailable: return "The camera is temporarily unavailable."
        case .capture: return "Evoque couldn’t capture this photo. Please try again."
        }
    }
}

/// Owns the capture pipeline. Configuration, Vision work and pending photo state are
/// confined to the session queue. The preview layer uses the session on the main thread.
final class CameraSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "Evoque.CameraSession", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let frameOutput = AVCaptureVideoDataOutput()
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private var device: AVCaptureDevice?
    private var lastAnalysis = -Double.infinity
    private var onFaces: (@Sendable ([FaceReading], TimeInterval) -> Void)?
    private var pendingPhoto: (id: Int64, result: CheckedContinuation<Data, Error>)?
    private var captureAngle: (() -> CGFloat)?

    func start(onFaces: (@Sendable ([FaceReading], TimeInterval) -> Void)?) async throws -> AVCaptureDevice {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    self.onFaces = onFaces
                    self.lastAnalysis = -Double.infinity
                    let device = try self.device ?? self.configure(guided: onFaces != nil)
                    if !self.session.isRunning {
                        self.session.startRunning()
                    }
                    guard self.session.isRunning else { throw CameraFailure.sessionUnavailable }
                    continuation.resume(returning: device)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configure(guided: Bool) throws -> AVCaptureDevice {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            throw CameraFailure.noFrontCamera
        }
        let input = try AVCaptureDeviceInput(device: camera)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input) else { throw CameraFailure.configuration }
        session.addInput(input)
        guard session.canAddOutput(photoOutput) else {
            session.removeInput(input)
            throw CameraFailure.configuration
        }
        session.addOutput(photoOutput)
        if guided {
            guard session.canAddOutput(frameOutput) else {
                session.removeOutput(photoOutput)
                session.removeInput(input)
                throw CameraFailure.configuration
            }
            frameOutput.alwaysDiscardsLateVideoFrames = true
            frameOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            session.addOutput(frameOutput)
            frameOutput.setSampleBufferDelegate(self, queue: queue)
        }
        if #available(iOS 17, *) {
            let rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
            captureAngle = { rotation.videoRotationAngleForHorizonLevelCapture }
            if let connection = frameOutput.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0 // Vision receives the sensor buffer and an explicit orientation.
            }
        } else {
            orientLegacyOutputs(.portrait)
        }
        if let connection = frameOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        device = camera
        return camera
    }

    func setInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        if #unavailable(iOS 17) {
            queue.async { self.orientLegacyOutputs(orientation) }
        }
    }

    @available(iOS, introduced: 16, obsoleted: 17)
    private func orientLegacyOutputs(_ orientation: UIInterfaceOrientation) {
        guard let direction = AVCaptureVideoOrientation(rawValue: orientation.rawValue) else { return }
        for output in [photoOutput as AVCaptureOutput, frameOutput] {
            if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
                connection.videoOrientation = direction
            }
        }
    }

    func stop() {
        queue.async {
            self.onFaces = nil
            if self.session.isRunning { self.session.stopRunning() }
            self.pendingPhoto?.result.resume(throwing: CancellationError())
            self.pendingPhoto = nil
        }
    }

    func takePhoto() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.session.isRunning, !self.session.isInterrupted, self.pendingPhoto == nil else {
                    continuation.resume(throwing: CameraFailure.sessionUnavailable)
                    return
                }
                if #available(iOS 17, *), let angle = self.captureAngle?(),
                   let connection = self.photoOutput.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.photoQualityPrioritization = self.photoOutput.maxPhotoQualityPrioritization
                self.pendingPhoto = (settings.uniqueID, continuation)
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let id = photo.resolvedSettings.uniqueID
        let data = photo.fileDataRepresentation()
        queue.async {
            guard let pending = self.pendingPhoto, pending.id == id else { return }
            self.pendingPhoto = nil
            if let data, error == nil {
                pending.result.resume(returning: data)
            } else {
                pending.result.resume(throwing: error ?? CameraFailure.capture)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings, error: Error?) {
        guard let error else { return }
        let id = settings.uniqueID
        queue.async {
            guard let pending = self.pendingPhoto, pending.id == id else { return }
            self.pendingPhoto = nil
            pending.result.resume(throwing: error)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        guard let onFaces, time.isFinite, time - lastAnalysis >= 0.25,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = time
        let quarterTurns = Int(((captureAngle?() ?? 0) / 90).rounded())
        let orientationIndex = (quarterTurns % 4 + 4) % 4
        let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientations[orientationIndex])
        let width = CGFloat(CVPixelBufferGetWidth(pixels))
        let height = CGFloat(CVPixelBufferGetHeight(pixels))
        let size = orientationIndex.isMultiple(of: 2) ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
        do {
            try handler.perform([faceRequest])
            let faces = (faceRequest.results ?? []).map { face in
                let rect = face.boundingBox
                return FaceReading(
                    pitch: face.pitch.map { $0.doubleValue * 180 / .pi },
                    yaw: face.yaw.map { $0.doubleValue * 180 / .pi },
                    roll: face.roll.map { $0.doubleValue * 180 / .pi },
                    bounds: CGRect(x: rect.minX * size.width, y: (1 - rect.maxY) * size.height,
                                   width: rect.width * size.width, height: rect.height * size.height),
                    frameSize: size
                )
            }
            onFaces(faces, time)
        } catch {
            onFaces([], time)
        }
    }
}
