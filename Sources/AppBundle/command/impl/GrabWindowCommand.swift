import AppKit
import Common

struct GrabWindowCommand: Command {
    let args: GrabWindowCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        switch args.targetState.val {
            case .on:
                guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
                guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
                if grabbedWindowId != nil && grabbedWindowId != window.windowId {
                    releaseGrabbedWindow() // One grab at a time
                }
                grabbedWindowId = window.windowId
                grabKeepsSize = args.keepSize
                grabOperation = args.operation
                return .succ
            case .off:
                releaseGrabbedWindow()
                return .succ
        }
    }
}

/// Ends the drag of the grabbed window, as releasing the mouse button ends a drag. The command's session lays
/// the windows out afterwards
@MainActor
private func releaseGrabbedWindow() {
    grabbedWindowId = nil
    grabKeepsSize = false
    grabOperation = nil
    _ = forgetManipulatedWithMouse()
}
