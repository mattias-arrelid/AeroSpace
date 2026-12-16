import AppKit
import Common

@MainActor
private var moveWithMouseTask: Task<(), any Error>? = nil

func movedObs(_: AXObserver, ax: AXUIElement, notif: CFString, _: UnsafeMutableRawPointer?) {
    let nativeWindowId = ax.containingNativeWindowId().valueOrNil()
    let notif = notif as String
    let pid = axTaskLocalAppThreadToken.orDie().pid
    Task.startUnstructured { @MainActor in
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        guard let nativeWindowId,
              let window = Window.get(byNativeId: nativeWindowId, pid: pid),
              try await isManipulatedWithMouse(window)
        else {
            scheduleCancellableCompleteRefreshSession(.ax(notif))
            return
        }
        if grabIgnores(.move, of: window) { return }
        moveWithMouseTask?.cancel()
        moveWithMouseTask = Task.startUnstructured {
            try checkCancellation(.cancellable)
            try await runLightSession(.ax(notif), token) {
                try await moveWithMouse(window)
            }
        }
    }
}

@MainActor
private func moveWithMouse(_ window: Window) async throws { // todo cover with tests
    resetClosedWindowsCache()
    switch window.windowParentCases {
        case .floatingWindowsContainer:
            try await moveFloatingWindow(window)
        case .macosFullscreenWindowsContainer, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
            return // Unconventional windows can't be moved with mouse
        case .tilingContainer:
            // A window reports moves it wasn't dragged by: AeroSpace's own layout putting it back in its tile (when it
            // lands after the next drag has begun), and some apps report one while being resized. Taken for a drag,
            // such a move forgets the window's tile, and every resize after it is ignored
            if let tile = window.lastAppliedLayoutPhysicalRect,
               let rect = try await window.getAxRect(.cancellable),
               rect.isWhereTheLayoutPutIt(tile)
            {
                return
            }
            moveTilingWindow(window)
        case nil: return
    }
}

@MainActor
private func moveFloatingWindow(_ window: Window) async throws {
    guard let targetWorkspace = try await window.getCenter(.cancellable)?.monitorApproximation.visibleWorkspace else { return }
    guard let parent = window.parent else { return }
    if targetWorkspace != parent {
        window.bindAsFloatingWindow(to: targetWorkspace)
    }
}

@MainActor
private func moveTilingWindow(_ window: Window) {
    noAwait {
        guard isDragging(window) else { return } // The mouse was released while runLightSession was awaiting. The drag is already finished
        currentlyManipulatedWithMouseWindowId = window.windowId
        window.lastAppliedLayoutPhysicalRect = nil
        let mouseLocation = mouseLocation
        let targetWorkspace = mouseLocation.monitorApproximation.visibleWorkspace
        let swapTarget = mouseLocation
            .findWindowRecursively(in: targetWorkspace.rootTilingContainer, virtual: false, fullscreenCoversAll: false)?
            .takeIf { $0 != window }
        if targetWorkspace != window.nodeWorkspace { // Move window to a different monitor
            let parent: TilingContainer
            let index: Int
            if let swapTarget,
               let (_parent, _index) = swapTarget.nearestAliveTilingParent(),
               let targetRect = swapTarget.lastAppliedLayoutPhysicalRect
            {
                parent = _parent
                index = mouseLocation.getProjection(_parent.orientation) >= targetRect.center.getProjection(_parent.orientation)
                    ? _index + 1
                    : _index
            } else {
                parent = targetWorkspace.rootTilingContainer
                index = 0
            }
            window.bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: index)
        } else if let swapTarget {
            if grabKeepsSize && grabbedWindowId == window.windowId && moveWithinRow(window, pointer: mouseLocation, over: swapTarget) {
                return
            }
            swapWindows(mruDominant: window, swapTarget)
        }
    }
}

/// Moves a window dragged over a window of its own row (or column) within that row, keeping every window's size,
/// as `move` does: to where its own slot contains the pointer. Returns false where the pointer is over a window
/// of another container, for the caller to swap the two
@MainActor
func moveWithinRow(_ window: Window, pointer: Point, over target: Window) -> Bool {
    guard let parent = window.parent as? TilingContainer, target.parent === parent, parent.layout == .tiles,
          let row = parent.lastAppliedLayoutPhysicalRect,
          let ownIndex = parent.children.firstIndex(where: { $0 === window })
    else { return false }
    let orientation = parent.orientation
    let sizes = parent.children.map { $0.getWeight(orientation) }
    let offset = pointer.getProjection(orientation) - row.topLeftCorner.getProjection(orientation)
    if let index = dragTargetIndex(sizes: sizes, draggedIndex: ownIndex, pointer: offset), index != ownIndex {
        let binding = window.unbindFromParent()
        window.bind(to: parent, adaptiveWeight: binding.adaptiveWeight, index: index)
    }
    return true
}

/// Where a window dragged within a row goes: the index among the other windows at which its own slot, at its own
/// size, contains `pointer` (an offset from the row's start). Where several do, the current one wins, else the
/// nearest; where none does, nil. A slot that has to contain the pointer, rather than "the window under the
/// pointer", is what keeps a small window from swapping back and forth with a big one
func dragTargetIndex(sizes: [CGFloat], draggedIndex: Int, pointer: CGFloat) -> Int? {
    let size = sizes[draggedIndex]
    var others = sizes
    others.remove(at: draggedIndex)
    var start: CGFloat = 0
    var fits: [Int] = []
    for index in 0 ... others.count {
        if pointer >= start && pointer < start + size { fits.append(index) }
        if index < others.count { start += others[index] }
    }
    if fits.contains(draggedIndex) { return draggedIndex }
    return fits.min { abs($0 - draggedIndex) < abs($1 - draggedIndex) }
}

extension Rect {
    /// Whether the window is where the layout put it: a move to here is no drag. Allows for rounding, as the
    /// resize does
    func isWhereTheLayoutPutIt(_ tile: Rect) -> Bool {
        abs(minX - tile.minX) <= 5 && abs(minY - tile.minY) <= 5
    }
}

@MainActor
func swapWindows(mruDominant window1: Window, _ window2: Window) {
    if window1 == window2 { return }

    let binding2 = window2.unbindFromParent()
    let binding1 = window1.unbindFromParent()

    window2.bind(to: binding1.parent, adaptiveWeight: binding1.adaptiveWeight, index: binding1.index)
    window1.bind(to: binding2.parent, adaptiveWeight: binding2.adaptiveWeight, index: binding2.index)
}

extension Point {
    @MainActor
    func findWindowRecursively(
        in tree: TilingContainer,
        virtual: Bool,
        fullscreenCoversAll: Bool,
    ) -> Window? {
        if fullscreenCoversAll {
            if let window = tree.mostRecentWindowRecursive, window.isFullscreen {
                return window
            }
        }
        return _findWindowRecursively(in: tree, virtual: virtual)
    }

    @MainActor
    private func _findWindowRecursively(in tree: TilingContainer, virtual: Bool) -> Window? {
        let point = self
        let target: TreeNode? = switch tree.layout {
            case .tiles:
                tree.inhabitedChildren.first(where: {
                    (virtual ? $0.lastAppliedLayoutVirtualRect : $0.lastAppliedLayoutPhysicalRect)?.contains(point) == true
                })
            case .accordion:
                tree.mostRecentInhabitedChild
        }
        guard let target else { return nil }
        return switch target.tilingTreeNodeCasesOrDie() {
            case .window(let window): window
            case .tilingContainer(let container): _findWindowRecursively(in: container, virtual: virtual)
        }
    }
}
