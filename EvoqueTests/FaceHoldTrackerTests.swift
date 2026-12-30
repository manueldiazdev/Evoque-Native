import XCTest
@testable import Evoque

final class FaceHoldTrackerTests: XCTestCase {
    private func face(width: CGFloat = 850) -> FaceReading {
        FaceReading(pitch: 0, yaw: 0, roll: 0, bounds: CGRect(x: 0, y: 0, width: width, height: width),
                    frameSize: CGSize(width: 1080, height: 1920))
    }

    func testContinuousSingleFaceCapturesAtTenSeconds() {
        var tracker = FaceHoldTracker()
        let faces = [face()]
        for second in 0..<10 {
            XCTAssertEqual(tracker.update(faces: faces, at: TimeInterval(second)), .hold(secondsRemaining: 10 - second))
        }
        XCTAssertEqual(tracker.update(faces: faces, at: 10), .capture)
        XCTAssertEqual(tracker.update(faces: faces, at: 10.25), .hold(secondsRemaining: 10))
    }

    func testMultiplePeopleSmallFaceAndMissingFramesResetHold() {
        var tracker = FaceHoldTracker()
        let close = face()
        XCTAssertEqual(tracker.update(faces: [close], at: 0), .hold(secondsRemaining: 10))
        XCTAssertEqual(tracker.update(faces: [close, close], at: 0.5), .onePerson)
        XCTAssertEqual(tracker.update(faces: [face(width: 200)], at: 1), .moveCloser)
        XCTAssertEqual(tracker.update(faces: [], at: 1.5), .findFace)
        XCTAssertEqual(tracker.update(faces: [close], at: 2), .hold(secondsRemaining: 10))
        XCTAssertEqual(tracker.update(faces: [close], at: 3), .hold(secondsRemaining: 9))
        XCTAssertEqual(tracker.update(faces: [close], at: 15), .hold(secondsRemaining: 10))
    }
}
