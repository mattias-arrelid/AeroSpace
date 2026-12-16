@testable import AppBundle
import Testing

@Suite struct MoveWithMouseTest {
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
}
