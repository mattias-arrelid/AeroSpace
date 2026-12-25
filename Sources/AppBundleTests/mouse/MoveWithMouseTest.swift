@testable import AppBundle
import AppKit
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct MoveWithMouseTest {
    init() { setUpWorkspacesForTests() }

    private let tile = Rect(topLeftX: 3, topLeftY: 34, width: 1276.5, height: 2122)

    /// The layout putting a window back in its tile, or an app reporting a move while being resized
    @Test func testAMoveToItsTileIsNoDrag() {
        assertEquals(Rect(topLeftX: 3, topLeftY: 34, width: 1276, height: 2122).isWhereTheLayoutPutIt(tile), true)
        assertEquals(Rect(topLeftX: 3, topLeftY: 34, width: 1623, height: 2123).isWhereTheLayoutPutIt(tile), true)
        assertEquals(Rect(topLeftX: 4.5, topLeftY: 33, width: 1276, height: 2122).isWhereTheLayoutPutIt(tile), true)
    }

    @Test func testAMoveElsewhereIsADrag() {
        assertEquals(Rect(topLeftX: -14, topLeftY: 33, width: 1276, height: 2122).isWhereTheLayoutPutIt(tile), false)
        assertEquals(Rect(topLeftX: 3, topLeftY: 60, width: 1276, height: 2122).isWhereTheLayoutPutIt(tile), false)
    }

    @Test func testDragTargetIndexOfEqualWindows() {
        let sizes: [CGFloat] = [500, 500, 500]
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 100), 0)
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 700), 1)
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 1400), 2)
    }

    /// A small window over a big one goes past it only where it fits at its own size: no swapping back and forth
    @Test func testDragTargetIndexOfASmallWindowOverABigOne() {
        let sizes: [CGFloat] = [300, 700]
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 500), nil)
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 800), 1)
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 1, pointer: 500), 1) // It covers the pointer where it is
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 1, pointer: 100), 0)
    }

    /// Where the big window fits in either place, it stays where it is
    @Test func testDragTargetIndexOfABigWindowStaysWhereItFits() {
        let sizes: [CGFloat] = [800, 200]
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 500), 0)
        assertEquals(dragTargetIndex(sizes: sizes, draggedIndex: 0, pointer: 900), 1)
        assertEquals(dragTargetIndex(sizes: [200, 800], draggedIndex: 1, pointer: 500), 1)
    }

    @Test func testMoveWithinRowKeepsEverySize() {
        var window1: Window!
        var window2: Window!
        var window3: Window!
        let root = Workspace.getOrCreate(byName: name).rootTilingContainer
        root.apply {
            window1 = TestWindow.new(id: 1, parent: $0, adaptiveWeight: 300)
            window2 = TestWindow.new(id: 2, parent: $0, adaptiveWeight: 500)
            window3 = TestWindow.new(id: 3, parent: $0, adaptiveWeight: 200)
        }
        root.lastAppliedLayoutPhysicalRect = Rect(topLeftX: 0, topLeftY: 0, width: 1000, height: 1000)

        // Window 1, 300 wide, over window 3: it fits after window 3, at 700..1000
        assertEquals(moveWithinRow(window1, pointer: Point(x: 900, y: 10), over: window3), true)
        assertEquals(root.children.map { ($0 as? Window)?.windowId }, [2, 3, 1])
        assertEquals(root.children.map { $0.getWeight(.h) }, [500, 200, 300])

        // Window 1 over window 2, where it fits nowhere: nothing changes
        assertEquals(moveWithinRow(window1, pointer: Point(x: 350, y: 10), over: window2), true)
        assertEquals(root.children.map { ($0 as? Window)?.windowId }, [2, 3, 1])
    }

    @Test func testMoveWithinRowLeavesOtherContainersToTheSwap() {
        var window1: Window!
        var window2: Window!
        let root = Workspace.getOrCreate(byName: name).rootTilingContainer
        root.apply {
            window1 = TestWindow.new(id: 1, parent: $0)
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                window2 = TestWindow.new(id: 2, parent: $0)
            }
        }
        root.lastAppliedLayoutPhysicalRect = Rect(topLeftX: 0, topLeftY: 0, width: 1000, height: 1000)
        assertEquals(moveWithinRow(window1, pointer: Point(x: 900, y: 10), over: window2), false)
    }
}
