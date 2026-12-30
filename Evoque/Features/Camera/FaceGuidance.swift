import CoreGraphics
import Foundation

struct FaceReading {
    let pitch: Double?
    let yaw: Double?
    let roll: Double?
    // The bounds use upright image pixels and a top-left origin.
    let bounds: CGRect
    let frameSize: CGSize

    var isCloseEnough: Bool {
        // Scale the original 750-pixel guide to the resolution of the front camera.
        max(bounds.width, bounds.height) >= min(frameSize.width, frameSize.height) * 0.70
    }
}

enum FaceGuidance: Equatable {
    case findFace
    case onePerson
    case moveCloser
    case hold(secondsRemaining: Int)
    case capture

    var prompt: String {
        switch self {
        case .findFace: return "Look at the camera"
        case .onePerson: return "Keep just one face in the frame"
        case .moveCloser: return "Move a little closer"
        case .hold(let seconds): return "Hold still · \(seconds)s"
        case .capture: return "Taking photo…"
        }
    }
}

struct FaceHoldTracker {
    private var beganAt: TimeInterval?
    private var lastFrameAt: TimeInterval?

    mutating func update(faces: [FaceReading], at time: TimeInterval) -> FaceGuidance {
        guard faces.count == 1, let face = faces.first, face.isCloseEnough else {
            reset()
            if faces.isEmpty { return .findFace }
            return faces.count == 1 ? .moveCloser : .onePerson
        }

        // Count only continuous observations. A stalled camera must not finish a hold.
        if let lastFrameAt, time - lastFrameAt > 1 {
            beganAt = nil
        }
        lastFrameAt = time
        let start = beganAt ?? time
        beganAt = start
        let secondsRemaining = Int(ceil(10 - (time - start)))
        guard secondsRemaining > 0 else {
            reset()
            return .capture
        }
        return .hold(secondsRemaining: secondsRemaining)
    }

    mutating func reset() {
        beganAt = nil
        lastFrameAt = nil
    }
}
