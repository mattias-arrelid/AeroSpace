public struct GrabWindowCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    fileprivate init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .grabWindow,
        help: grab_window_help_generated,
        flags: [
            "--window-id": windowIdSubArgParser(),
            "--move": ArgParser(\.operation, constSubArgParserFun(GrabWindowCmdArgs.Operation?.some(.move))),
            "--resize": ArgParser(\.operation, constSubArgParserFun(GrabWindowCmdArgs.Operation?.some(.resize))),
        ],
        posArgs: [newMandatoryPosArgParser(\.targetState, parseGrabState, placeholder: GrabWindowCmdArgs.State.unionLiteral)],
        conflictingFlags: [
            ["--move", "--resize"],
        ],
    )

    public var targetState: Lateinit<State> = .uninitialized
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
        .filter("--move and --resize are only compatible with 'on'") { $0.operation == nil || $0.targetState.val == .on }
        .filter("--window-id is only compatible with 'on'") { $0.windowId == nil || $0.targetState.val == .on }
}

private func parseGrabState(i: PosArgParserInput) -> ParsedCliArgs<GrabWindowCmdArgs.State> {
    .init(parseEnum(i.arg, GrabWindowCmdArgs.State.self), advanceBy: 1)
}
