@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct GrabWindowCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        testParseSingleCommandSucc("grab-window on", GrabWindowCmdArgs(rawArgs: [], targetState: .on))
        testParseSingleCommandSucc("grab-window off", GrabWindowCmdArgs(rawArgs: [], targetState: .off))
        assertNil(parseCommand("grab-window --window-id 1 on").errorOrNil)
        assertNil(parseCommand("grab-window on --window-id-native 1234").errorOrNil)
        assertEquals(parseCommand("grab-window --window-id 1 off").errorOrNil, "--window-id and --window-id-native are only compatible with 'on'")
        assertEquals(parseCommand("grab-window --window-id-native 1 off").errorOrNil, "--window-id and --window-id-native are only compatible with 'on'")
        assertNotNil(parseCommand("grab-window on --window-id 1 --window-id-native 1").errorOrNil)
        assertNotNil(parseCommand("grab-window").errorOrNil)
        assertEquals(parseCommand(["grab-window", "on", "--keep-size"]).cmdOrNil?.args.equals(GrabWindowCmdArgs(rawArgs: [], targetState: .on).with(\.keepSize, true)), true)
        assertEquals(parseCommand("grab-window --keep-size off").errorOrNil, "--keep-size, --move and --resize are only compatible with 'on'")
        assertEquals(parseCommand("grab-window --resize off").errorOrNil, "--keep-size, --move and --resize are only compatible with 'on'")
        assertEquals(parseCommand(["grab-window", "on", "--resize"]).cmdOrNil?.args.equals(GrabWindowCmdArgs(rawArgs: [], targetState: .on).with(\.operation, .resize)), true)
        assertNotNil(parseCommand("grab-window on --move --resize").errorOrNil)
    }

    @Test func testOnGrabsTheWindowAndOffReleasesIt() async {
        var window1: Window!
        Workspace.getOrCreate(byName: name).rootTilingContainer.apply {
            window1 = TestWindow.new(id: 1, parent: $0)
            _ = TestWindow.new(id: 2, parent: $0)
        }

        let on = await parseCommand("grab-window on --window-id 1").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(on.exitCode.rawValue, 0)
        assertEquals(grabbedWindowId, window1.windowId)

        let off = await parseCommand("grab-window off").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(off.exitCode.rawValue, 0)
        assertNil(grabbedWindowId)
    }

    @Test func testOnGrabsTheFocusedWindowByDefault() async {
        var window2: Window!
        Workspace.getOrCreate(byName: name).rootTilingContainer.apply {
            _ = TestWindow.new(id: 1, parent: $0)
            window2 = TestWindow.new(id: 2, parent: $0)
        }
        _ = window2.focusWindow()

        await parseCommand("grab-window on").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabbedWindowId, window2.windowId)
    }

    @Test func testOnWithAnUnknownNativeWindowIdFails() async {
        let result = await parseCommand("grab-window on --window-id-native 4294967295").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertNotEquals(result.exitCode.rawValue, 0)
        assertNil(grabbedWindowId)
    }

    @Test func testOnWithoutAWindowFails() async {
        let result = await parseCommand("grab-window on").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertNotEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stderr, [noWindowIsFocused])
        assertNil(grabbedWindowId)
    }

    /// A grabbed window's drag goes on without the mouse button. (`isManipulatedWithMouse` also asks
    /// `isHiddenInCorner`, which test windows don't implement)
    @Test func testAGrabbedWindowIsBeingDragged() async {
        var window1: Window!
        var window2: Window!
        Workspace.getOrCreate(byName: name).rootTilingContainer.apply {
            window1 = TestWindow.new(id: 1, parent: $0)
            window2 = TestWindow.new(id: 2, parent: $0)
        }
        _ = window2.focusWindow()
        let buttonDown = isLeftMouseButtonDown // The machine's real button
        #expect(isDragging(window1) == buttonDown)

        await parseCommand("grab-window on --window-id 1").cmdOrDie.run(.defaultEnv, .emptyStdin)
        #expect(isDragging(window1))
        #expect(isDragging(window2) == buttonDown)

        await parseCommand("grab-window off").cmdOrDie.run(.defaultEnv, .emptyStdin)
        #expect(isDragging(window1) == buttonDown)
    }

    @Test func testGrabbingAnotherWindowReleasesThePrevious() async {
        var window2: Window!
        Workspace.getOrCreate(byName: name).rootTilingContainer.apply {
            _ = TestWindow.new(id: 1, parent: $0)
            window2 = TestWindow.new(id: 2, parent: $0)
        }
        currentlyManipulatedWithMouseWindowId = OpaqueWindowId(1)
        await parseCommand("grab-window on --window-id 1").cmdOrDie.run(.defaultEnv, .emptyStdin)
        await parseCommand("grab-window on --window-id 2").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabbedWindowId, window2.windowId)
        assertNil(currentlyManipulatedWithMouseWindowId)
    }

    @Test func testAGrabForResizesIgnoresMoves() async {
        var window1: Window!
        var window2: Window!
        Workspace.getOrCreate(byName: name).rootTilingContainer.apply {
            window1 = TestWindow.new(id: 1, parent: $0)
            window2 = TestWindow.new(id: 2, parent: $0)
        }
        await parseCommand("grab-window on --window-id 1 --resize").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabIgnores(.move, of: window1), true)
        assertEquals(grabIgnores(.resize, of: window1), false)
        assertEquals(grabIgnores(.move, of: window2), false) // Not grabbed

        await parseCommand("grab-window on --window-id 1").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabIgnores(.move, of: window1), false)

        await parseCommand("grab-window on --window-id 1 --move").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabIgnores(.resize, of: window1), true)
        await parseCommand("grab-window off").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(grabIgnores(.resize, of: window1), false)
    }
}
