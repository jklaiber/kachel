import Foundation

/// The contract for everything outside Kachel that talks to it: the `kachel`
/// command, `kachel subscribe` and the hooks in the config (`on:`). Within
/// one `version`, fields and events are only ever added; removing or
/// renaming one is a new version, announced in the changelog.
public enum API {
    /// In every event (`"version": 1`) and in `kachel version --json`.
    public static let version = 1

    /// Every event, in the order the docs list them.
    public static let events = [
        "workspace", "focus", "layout", "windows",
        "window-opened", "window-closed", "floating", "fullscreen",
        "scratchpad", "tiling", "screens", "setup", "config",
    ]

    /// Why a command didn't work, for scripts: `kachel --json` prints it.
    public enum ErrorCode: String, CaseIterable {
        /// Kachel isn't running (exit 2).
        case notRunning = "not-running"
        /// No Accessibility permission yet: Kachel can't see windows.
        case notManaging = "not-managing"
        /// Not a command Kachel knows, or written wrong.
        case badCommand = "bad-command"
        /// `--window` or `--workspace` used wrongly, or with a command that doesn't take it.
        case badOption = "bad-option"
        /// `--window <id>`: no window with that ID.
        case noWindow = "no-window"
        /// `--workspace <name>`: no workspace by that name or number.
        case noWorkspace = "no-workspace"
        /// `query <what>`: nothing by that name.
        case badQuery = "bad-query"
    }

    // MARK: `--window` and `--workspace`

    /// A command and what it's for: `shift 3 --window 4127`.
    public struct Target: Equatable {
        public var command: String
        public var window: UInt32?
        public var workspace: String?
        public init(command: String, window: UInt32? = nil, workspace: String? = nil) {
            self.command = command; self.window = window; self.workspace = workspace
        }
    }

    /// Takes `--window <id>` and `--workspace <name>` (or `=`) off a command,
    /// wherever they are. A `spawn` command's text is left as it is.
    public static func target(_ text: String) throws -> Target {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if words.first == "spawn" || words.first == "send-key" { return Target(command: text.trimmingCharacters(in: .whitespaces)) }
        var t = Target(command: "")
        var i = 0
        while i < words.count {
            var w = words[i]
            var value: String?
            if let eq = w.firstIndex(of: "="), w.hasPrefix("--") {
                value = String(w[w.index(after: eq)...])
                w = String(w[..<eq])
            }
            guard w == "--window" || w == "--workspace" else { i += 1; continue }
            if value == nil {
                guard i + 1 < words.count else { throw TargetError(code: .badOption, message: "\(w) needs a value") }
                value = words[i + 1]
                words.remove(at: i + 1)
            }
            words.remove(at: i)
            if w == "--window" {
                guard let id = UInt32(value!) else {
                    throw TargetError(code: .badOption, message: "--window takes a window ID, like 4127 (kachel query windows)")
                }
                t.window = id
            } else {
                t.workspace = value
            }
        }
        if t.window != nil, t.workspace != nil {
            throw TargetError(code: .badOption, message: "use --window or --workspace, not both")
        }
        t.command = words.joined(separator: " ")
        return t
    }

    public struct TargetError: Error, Equatable, CustomStringConvertible {
        public var code: ErrorCode
        public var message: String
        public init(code: ErrorCode, message: String) { self.code = code; self.message = message }
        public var description: String { message }
    }

    // MARK: several at once

    /// `shift 3; workspace 3`: each command, in order. A `spawn` command takes
    /// the rest of the line, semicolons and all (it's shell).
    public static func commands(_ text: String) -> [String] {
        var out: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            let trimmed = rest.drop { $0 == " " || $0 == ";" }
            if trimmed.hasPrefix("spawn ") || trimmed == "spawn" {
                out.append(String(trimmed).trimmingCharacters(in: .whitespaces))
                break
            }
            if let semi = trimmed.firstIndex(of: ";") {
                let one = trimmed[..<semi].trimmingCharacters(in: .whitespaces)
                if !one.isEmpty { out.append(one) }
                rest = trimmed[trimmed.index(after: semi)...]
            } else {
                let one = trimmed.trimmingCharacters(in: .whitespaces)
                if !one.isEmpty { out.append(one) }
                break
            }
        }
        return out
    }

    // MARK: hooks

    /// An event as environment variables for a hook: `KACHEL_EVENT`,
    /// `KACHEL_JSON` (the whole line), and each field, nested ones joined
    /// with `_` (`KACHEL_WINDOW_ID`, `KACHEL_WINDOW_APP`), lists with spaces.
    public static func environment(event: String, json: String) -> [String: String] {
        var env = ["KACHEL_EVENT": event, "KACHEL_JSON": json]
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return env }
        func name(_ path: [String]) -> String {
            "KACHEL_" + path.joined(separator: "_").uppercased().replacingOccurrences(of: "-", with: "_")
        }
        func text(_ v: Any) -> String? {
            switch v {
            case is NSNull: return ""
            case let n as NSNumber:
                // JSONSerialization gives booleans as NSNumber too.
                if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
                return n.stringValue
            case let s as String: return s
            case let a as [Any]: return a.compactMap(text).joined(separator: " ")
            default: return nil
            }
        }
        func add(_ v: Any, _ path: [String]) {
            if let sub = v as? [String: Any] {
                for (k, x) in sub { add(x, path + [k]) }
            } else if let t = text(v) {
                env[name(path)] = t
            }
        }
        for (k, v) in d where k != "event" { add(v, [k]) }
        return env
    }

    /// The shell line a hook runs: its variables first, quoted, then the command
    /// (with Homebrew's and Nix's tools on the PATH, like scripts).
    public static func hookLine(_ command: String, environment env: [String: String]) -> String {
        let vars = env.keys.sorted().map { "\($0)=\(Launcher.quote(env[$0]!))" }.joined(separator: " ")
        return "export PATH=\"\(Launcher.toolPath):$PATH\" \(vars); \(command)"
    }
}
