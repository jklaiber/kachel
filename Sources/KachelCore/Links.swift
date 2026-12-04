import Foundation

/// `kachel://` links: the same commands as keys and the `kachel` command,
/// written as a link so launchers, Stream Deck, BetterTouchTool or a note can
/// run them without a shell.
///
///     kachel://workspace/3        → workspace 3
///     kachel://layout/tall        → layout tall
///     kachel://scratchpad/notes   → scratchpad notes
///     kachel://window-search      → window search
///
/// The first part is the command, every further part one more word.
public enum KachelLink {
    public static let scheme = "kachel"

    /// The command a link stands for, as you'd type it after `kachel`.
    public static func commandText(from url: URL) throws -> String {
        guard url.scheme?.lowercased() == scheme else { throw SettingsError("not a kachel:// link") }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var words: [String] = []
        if let host = parts?.host, !host.isEmpty { words.append(host) }
        // percentEncodedPath split, then decoded: "notes%2Fwork" stays one word.
        for p in (parts?.percentEncodedPath ?? "").split(separator: "/") {
            words.append(String(p).removingPercentEncoding ?? String(p))
        }
        guard !words.isEmpty else { throw SettingsError("the link names no command, e.g. kachel://workspace/2") }
        return words.joined(separator: " ")
    }

    /// The command a link runs, checked. Anything a web page could link to is
    /// a window manager command: never a shell command or keystrokes.
    public static func command(from url: URL, workspaceCount: Int) throws -> Command {
        let text = try commandText(from: url)
        let cmd = try Settings.parseCommand(text, workspaceCount: workspaceCount, context: "link")
        guard allowed(cmd) else {
            throw SettingsError("link: '\(text.split(separator: " ").first ?? "")' can't be run from a link, only from your config or the kachel command")
        }
        return cmd
    }

    /// `spawn` runs a shell command and `send-key` types into the front app:
    /// fine from your own config or shortcuts, not from any page that links here.
    public static func allowed(_ cmd: Command) -> Bool {
        switch cmd {
        case .spawn, .sendKey: return false
        default: return true
        }
    }
}
