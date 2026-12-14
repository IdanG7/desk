import CoreGraphics
import Testing
@testable import DeskCore

@Suite struct PlacementTests {
    let bounds = CGRect(x: 0, y: 50, width: 1000, height: 800)

    @Test func frameInsideBoundsIsUnchanged() {
        let frame = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(Placement.clamp(frame, to: bounds) == frame)
    }

    @Test func frameOutsideIsShiftedInsidePreservingSize() {
        let frame = CGRect(x: 900, y: -40, width: 300, height: 200)
        #expect(Placement.clamp(frame, to: bounds) == CGRect(x: 700, y: 50, width: 300, height: 200))
    }

    @Test func oversizedFrameIsReducedToBounds() {
        let frame = CGRect(x: -10, y: 0, width: 5000, height: 5000)
        #expect(Placement.clamp(frame, to: bounds) == bounds)
    }

    @Test func boundsOnSecondaryDisplayWithNegativeOrigin() {
        let secondary = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
        #expect(Placement.clamp(frame, to: secondary) == CGRect(x: -400, y: 100, width: 400, height: 300))
    }

    @Test func emptyBoundsLeavesFrameUntouched() {
        let frame = CGRect(x: 1, y: 2, width: 3, height: 4)
        #expect(Placement.clamp(frame, to: .zero) == frame)
    }

    @Test func centeredFrameIsCentred() {
        let frame = Placement.centered(size: CGSize(width: 200, height: 100), in: bounds)
        #expect(frame == CGRect(x: 400, y: 400, width: 200, height: 100))
    }

    @Test func centeredOriginIsWholePoints() {
        let odd = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let frame = Placement.centered(size: CGSize(width: 420, height: 300), in: odd)
        #expect(frame == CGRect(x: 546, y: 324, width: 420, height: 300))
    }
}
