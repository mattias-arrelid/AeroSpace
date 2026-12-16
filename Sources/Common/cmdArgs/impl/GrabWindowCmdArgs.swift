public struct GrabWindowCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    fileprivate init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .grabWindow,
        help: grab_window_help_generated,
        flags: [
            "--window-id": windowIdSubArgParser(),
            "--window-id-native": nativeWindowIdSubArgParser(),
            "--keep-size": trueBoolFlag(\.keepSize),
            "--move": ArgParser(\.operation, constSubArgParserFun(GrabWindowCmdArgs.Operation?.some(.move))),
            "--resize": ArgParser(\.operation, constSubArgParserFun(GrabWindowCmdArgs.Operation?.some(.resize))),
        ],
        posArgs: [newMandatoryPosArgParser(\.targetState, parseGrabState, placeholder: GrabWindowCmdArgs.State.unionLiteral)],
        conflictingFlags: [
            ["--move", "--resize"],
        ],
    )

    public var targetState: Lateinit<State> = .uninitialized
    /// A drag moves the window within its row or column, as `move` does, instead of swapping it
    public var keepSize: Bool = false
    /// The one kind of change that counts as a drag. Nil: both
    public var operation: Operation? = nil

    public init(rawArgs: [String], targetState: State) {
        self.commonState = .init(rawArgs.slice)
        self.targetState = .initialized(targetState)
    }

    public enum State: String, CaseIterable, Sendable {
        case on, off
    }

    public enum Operation: String, Sendable {
        case move, resize
    }
}

func parseGrabWindowCmdArgs(_ args: StrArrSlice) -> ParsedCmd<GrabWindowCmdArgs> {
    parseSpecificCmdArgs(GrabWindowCmdArgs(rawArgs: args), args)
        .filter("--keep-size, --move and --resize are only compatible with 'on'") {
            (!$0.keepSize && $0.operation == nil) || $0.targetState.val == .on
        }
        .filter("--window-id and --window-id-native are only compatible with 'on'") {
            ($0.windowId == nil && $0.nativeWindowId == nil) || $0.targetState.val == .on
        }
}

private func parseGrabState(i: PosArgParserInput) -> ParsedCliArgs<GrabWindowCmdArgs.State> {
    .init(parseEnum(i.arg, GrabWindowCmdArgs.State.self), advanceBy: 1)
}
