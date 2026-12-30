import XCTest
@testable import Evoque

final class RoutineDraftTests: XCTestCase {
    func testRestoredSubmissionKeepsPhotoAndProductOrder() {
        let attempt = PendingRoutine(
            id: "request-one", snapshotID: UUID(), period: .pm, capturedAt: Date(),
            products: [RoutineProduct(name: "Cleanser", ingredients: "Water"), RoutineProduct(name: "Moisturizer")],
            notes: "After exercise", photoIDs: ["front", "side"]
        )
        var draft = RoutineDraft(restoring: attempt)
        XCTAssertTrue(draft.matches(attempt))
        draft.notes += "  "
        XCTAssertTrue(draft.matches(attempt))
        draft.productRows.swapAt(0, 1)
        XCTAssertFalse(draft.matches(attempt))
        draft.productRows.swapAt(0, 1)
        draft.photoIDs.reverse()
        XCTAssertFalse(draft.matches(attempt))
    }

    func testCompositionWithNoProductsAndUpToThreePhotos() {
        var draft = RoutineDraft(period: .am)
        draft.noProducts = true
        XCTAssertNotNil(draft.validationError)
        for id in ["one", "two", "three", "four", "one"] { draft.addPhoto(id) }
        XCTAssertEqual(draft.photoIDs, ["one", "two", "three"])
        XCTAssertEqual(draft.products, [])
        XCTAssertNil(draft.validationError)
        draft.selectPhoto("two")
        draft.addPhoto("four")
        XCTAssertEqual(draft.photoIDs, ["one", "three", "four"])
        draft.noProducts = false
        XCTAssertNotNil(draft.validationError)
        draft.productRows[0] = ProductDraft(name: "  Cleanser ", ingredients: "  ")
        XCTAssertEqual(draft.products, [RoutineProduct(name: "Cleanser")])
        XCTAssertNil(draft.validationError)
    }
}
