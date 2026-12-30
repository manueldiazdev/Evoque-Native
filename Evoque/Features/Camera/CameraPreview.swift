import AVFoundation
import SwiftUI

/// Uses a video preview layer directly so camera frames never pass through SwiftUI.
struct CameraPreview: UIViewRepresentable {
    let camera: CameraSession
    let device: AVCaptureDevice

    func makeUIView(context: Context) -> PreviewSurface {
        let surface = PreviewSurface()
        surface.previewLayer.videoGravity = .resizeAspectFill
        surface.previewLayer.session = camera.session
        surface.orientationChanged = camera.setInterfaceOrientation
        if #available(iOS 17, *) { surface.trackRotation(of: device) }
        return surface
    }

    func updateUIView(_ uiView: PreviewSurface, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewSurface, coordinator: ()) {
        uiView.previewLayer.session = nil
    }
}

final class PreviewSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var orientationChanged: ((UIInterfaceOrientation) -> Void)?
    private var rotationObservation: NSKeyValueObservation?
    private var rotationCoordinator: AnyObject?
    private var lastOrientation: UIInterfaceOrientation?

    @available(iOS 17, *)
    func trackRotation(of device: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in
                guard let connection = self?.previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                connection.videoRotationAngle = angle
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 17) {
            guard let orientation = window?.windowScene?.interfaceOrientation,
                  orientation != lastOrientation, let direction = AVCaptureVideoOrientation(rawValue: orientation.rawValue) else { return }
            lastOrientation = orientation
            if let connection = previewLayer.connection, connection.isVideoOrientationSupported {
                connection.videoOrientation = direction
            }
            orientationChanged?(orientation)
        }
    }
}
