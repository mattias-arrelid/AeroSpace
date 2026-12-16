@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct WindowIdNativeTest {
    init() async throws { setUpWorkspacesForTests() }

    /// Every command that takes `--window-id` takes `--window-id-native`, and says so in its help
    @Test func testEveryCommandWithWindowIdTakesWindowIdNative() {
        var commandsWithWindowId: [CmdKind] = []
        for kind in CmdKind.allCases where kind != .execAndForget { // Its arguments are a shell command
            let error = parseCommand([kind.rawValue, "--window-id", "1", "--window-id-native", "1"]).errorOrNil ?? ""
            if error.contains("Unknown flag '--window-id'") { continue }
            commandsWithWindowId.append(kind)
            assertEquals(error.contains("Unknown flag '--window-id-native'"), false, additionalMsg: kind.rawValue)

            guard case .help(let help) = parseCommand([kind.rawValue, "--help"]) else {
                Issue.record("\(kind.rawValue) --help")
                continue
            }
            #expect(help.contains("--window-id-native <window-id-native>"), "\(kind.rawValue): \(help)")
        }
        #expect(commandsWithWindowId.contains(.layout))
        #expect(commandsWithWindowId.contains(.grabWindow))
    }

    @Test func testParse() {
        let layout = parseCommand(["layout", "--window-id-native", "1234", "floating", "tiling"]).cmdOrNil
        assertEquals(layout?.args.nativeWindowId, 1234)
        assertNil(layout?.args.windowId)
        assertEquals(parseCommand("layout --window-id 1 --window-id-native 1 floating").errorOrNil, "ERROR: Conflicting flags: --window-id, --window-id-native")
        assertEquals(parseCommand("layout --window-id-native 1 --workspace a floating").errorOrNil, "ERROR: Conflicting flags: --window-id-native, --workspace")
        assertEquals(parseCommand("layout --window-id-native foo floating").errorOrNil, "ERROR: Failed to parse 'foo' CLI argument: Can't convert 'foo' to UInt32")

        // Where --window-id stands for a target, so does --window-id-native
        assertNil(parseCommand("focus --window-id-native 1").errorOrNil)
        assertEquals(parseCommand("focus --window-id-native 1 --ignore-floating").errorOrNil, "--window-id-native is incompatible with other options")
        assertEquals(parseCommand("move-node-to-workspace --window-id-native 1 next").errorOrNil, "--window-id-native is incompatible with (next|prev)")
        assertNil(parseCommand("run-callback --window-id-native 1 on-window-detected").errorOrNil)
        assertEquals(parseCommand("run-callback --window-id-native 1 on-focus-changed").errorOrNil, "--window-id-native is only allowed with 'on-window-detected'")
        assertNotNil(parseCommand("run-callback --for-every-window --window-id-native 1 on-window-detected").errorOrNil)
    }

    @Test func testAnUnknownWindowIdNativeFailsTheCommand() async {
        let result = await parseCommand("layout --window-id-native 4294967295 floating").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertNotEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stderr, ["Invalid <window-id-native> 4294967295 passed to --window-id-native"])
    }
}
