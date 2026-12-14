import CoreGraphics
import Testing
@testable import DeskCore

@Suite struct FrameEditTests {
    let start = CGRect(x: 100, y: 100, width: 300, height: 200)
    let minimum = CGSize(width: 120, height: 80)

    @Test func movePreservesSizeAndSnaps() {
        let moved = FrameEdit.apply(to: start, translation: CGSize(width: 13, height: -27), region: .move,
                                    minimum: minimum, grid: 10)
        #expect(moved == CGRect(x: 110, y: 70, width: 300, height: 200))
    }

    @Test func resizeRightGrows() {
        let r = FrameEdit.apply(to: start, translation: CGSize(width: 50, height: 999), region: .right, minimum: minimum)
        #expect(r == CGRect(x: 100, y: 100, width: 350, height: 200))
    }

    @Test func resizeLeftKeepsRightEdgeAndStopsAtMinimum() {
        let r = FrameEdit.apply(to: start, translation: CGSize(width: 500, height: 0), region: .left, minimum: minimum)
        #expect(r.maxX == 400)
        #expect(r.width == 120)
    }

    @Test func resizeTopLeftCorner() {
        let r = FrameEdit.apply(to: start, translation: CGSize(width: -20, height: -30), region: [.top, .left], minimum: minimum)
        #expect(r == CGRect(x: 80, y: 70, width: 320, height: 230))
    }

    @Test func resizeHonoursMaximum() {
        let r = FrameEdit.apply(to: start, translation: CGSize(width: 900, height: 900), region: [.bottom, .right],
                                minimum: minimum, maximum: CGSize(width: 400, height: 250))
        #expect(r == CGRect(x: 100, y: 100, width: 400, height: 250))
    }

    @Test func resizeSnapsOnlyTheMovingEdge() {
        let odd = CGRect(x: 103, y: 100, width: 300, height: 200)
        let r = FrameEdit.apply(to: odd, translation: CGSize(width: 14, height: 0), region: .right, minimum: minimum, grid: 10)
        #expect(r.minX == 103)
        #expect(r.maxX == 420)
    }

    @Test func hitTestRegions() {
        let size = CGSize(width: 200, height: 100)
        #expect(EditRegion.hitTest(point: CGPoint(x: 2, y: 2), size: size, margin: 8) == [.left, .top])
        #expect(EditRegion.hitTest(point: CGPoint(x: 198, y: 50), size: size, margin: 8) == .right)
        #expect(EditRegion.hitTest(point: CGPoint(x: 100, y: 97), size: size, margin: 8) == .bottom)
        #expect(EditRegion.hitTest(point: CGPoint(x: 100, y: 50), size: size, margin: 8) == .move)
    }
}
