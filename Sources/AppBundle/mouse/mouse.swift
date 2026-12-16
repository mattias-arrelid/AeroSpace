import AppKit
import Common

@MainActor var currentlyManipulatedWithMouseWindowId: OpaqueWindowId? = nil
/// The window that another program moves or resizes on the user's behalf, between `grab-window on` and
/// `grab-window off`. Its moves and resizes are handled like a drag with the mouse, button held or not
@MainActor var grabbedWindowId: OpaqueWindowId? = nil
/// `grab-window on --keep-size`: a drag of the grabbed window moves it within its row or column, every window
/// keeping its size, instead of swapping it with the window under the pointer
@MainActor var grabKeepsSize: Bool = false
/// `grab-window on --move|--resize`: the one kind of change of the grabbed window that is a drag. A program that
/// only resizes the window knows that a move of it is none: the window sliding back into its tile after the
/// previous drag, for example, which can't be told from a drag by its position
@MainActor var grabOperation: GrabWindowCmdArgs.Operation? = nil

/// Whether a change of the grabbed window is no drag, because the grab is for the other kind of change
@MainActor
func grabIgnores(_ operation: GrabWindowCmdArgs.Operation, of window: Window) -> Bool {
    grabbedWindowId == window.windowId && grabOperation != nil && grabOperation != operation
}
var isLeftMouseButtonDown: Bool { NSEvent.pressedMouseButtons == 1 }

/// Whether a drag of `window` is still going on: the left mouse button is down, or the window is grabbed
@MainActor
func isDragging(_ window: Window) -> Bool {
    isLeftMouseButtonDown || grabbedWindowId == window.windowId
}

@MainActor
func isManipulatedWithMouse(_ window: Window) async throws -> Bool {
    guard !window.isHiddenInCorner else { return false } // Don't allow to resize/move windows of hidden workspaces
    guard currentlyManipulatedWithMouseWindowId == nil || window.windowId == currentlyManipulatedWithMouseWindowId else { return false }
    // A grabbed window is named explicitly, so it doesn't have to be focused
    // (while an app shows a sheet, for example, the sheet is the focused window)
    if grabbedWindowId == window.windowId { return true }
    return try await isLeftMouseButtonDown.andAsync { @Sendable @MainActor in try await getNativeFocusedWindow(.cancellable) == window }
}

/// Same motivation as in monitorFrameNormalized
var mouseLocation: Point { NSEvent.mouseLocation.asMyPoint.withYAxisFlipped }
