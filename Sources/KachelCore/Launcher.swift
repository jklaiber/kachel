import Foundation

/// The bar menu's brain (like dmenu): what you can pick, which of it matches
/// what you typed, and scripts with their arguments. No AppKit, so it's
/// unit-tested.
public enum Launcher {
    public struct Item: Equatable {
        public enum Kind: Equatable {
            case app(path: String)
            /// A Kachel command, as written in the config (`layout tall`).
            case command(String)
            case script(Script)
            /// A line given to `kachel menu`, or one of a script argument's choices.
            case choice
            /// An open window: going there.
            case window(id: WindowID, pid: Int32, app: String, title: String, focused: Bool)
            /// What you typed, worked out ("12*7" → "84"): ↩ copies it.
            case result(String)
            /// Nothing matched: look it up on the web…
            case webSearch(String)
            /// …or run it as a shell command, its output in the bar.
            case shell(String)
        }
        public var title: String
        public var kind: Kind
        /// Shown dimmer after the title: a window's workspace.
        public var detail: String?
        /// Other words it's found by ("caffeinate" for keep awake).
        public var aliases: [String] = []

        public init(title: String, kind: Kind, detail: String? = nil, aliases: [String] = []) {
            self.title = title; self.kind = kind; self.detail = detail; self.aliases = aliases
        }

        /// Remembered by this, for "used recently".
        public var key: String {
            switch kind {
            case .app(let p): return "app:" + p
            case .command(let c): return "command:" + c
            case .script(let s): return "script:" + s.path
            case .choice: return "choice:" + title
            case .window(let id, _, _, _, _): return "window:\(id)"
            case .result: return "result:"
            case .webSearch: return "web:"
            case .shell: return "shell:"
            }
        }

        public var script: Script? { if case .script(let s) = kind { return s }; return nil }

        /// What what you type is matched against.
        var words: [String] {
            switch kind {
            case .script(let s): return [title] + s.keywords
            case .window(_, _, let app, let t, _): return [app, t]
            default: return [title] + aliases
            }
        }

        var isWindow: Bool { if case .window = kind { return true }; return false }
        var isFocusedWindow: Bool { if case .window(_, _, _, _, true) = kind { return true }; return false }

        /// An open window, as the menu lists it: "Slack — #team", its workspace beside it.
        public static func window(id: WindowID, pid: Int32, app: String, title: String, workspace: String, focused: Bool) -> Item {
            let t = title.trimmingCharacters(in: .whitespaces)
            let shown = t.isEmpty || t == app ? app : "\(app) — \(t)"
            return Item(title: shown, kind: .window(id: id, pid: pid, app: app, title: t, focused: focused), detail: workspace)
        }
    }

    /// A script of yours, with what its first comment lines say about it:
    ///
    ///     # @kachel.title Call in Teams
    ///     # @kachel.argument Who
    ///     # @kachel.choices cat people.tsv
    ///     # @kachel.argument Note (optional)
    ///     # @kachel.silent
    public struct Script: Equatable {
        public var path: String
        public var title: String
        /// What you type before its argument: the file's name (`call` for
        /// call.sh), or the title's first word.
        public var keywords: [String]
        public var arguments: [Argument]
        /// The program in its `#!` line, to run it when it isn't executable.
        public var interpreter: String?
        /// `@kachel.silent`: nothing shows in the bar when it's done.
        /// Otherwise the last line it prints does, for a few seconds.
        public var silent = false

        public init(path: String, title: String, keywords: [String], arguments: [Argument], interpreter: String?, silent: Bool = false) {
            self.path = path; self.title = title; self.keywords = keywords
            self.arguments = arguments; self.interpreter = interpreter; self.silent = silent
        }

        public var folder: String { (path as NSString).deletingLastPathComponent }
    }

    public struct Argument: Equatable {
        public var placeholder: String
        public var optional: Bool
        /// What to pick from as you type (a fixed list; from a Raycast dropdown).
        public var choices: [Choice] = []
        /// Or a command that prints them, one a line (`title<tab>value`):
        /// `# @kachel.choices ./contacts.sh`
        public var choicesCommand: String?
        public init(placeholder: String, optional: Bool, choices: [Choice] = [], choicesCommand: String? = nil) {
            self.placeholder = placeholder; self.optional = optional
            self.choices = choices; self.choicesCommand = choicesCommand
        }
    }

    public struct Choice: Equatable {
        public var title: String
        /// What the script gets.
        public var value: String
        public init(title: String, value: String) { self.title = title; self.value = value }
    }

    // MARK: matching

    /// Empty query: the ones you used last, then the rest by title. Otherwise
    /// only matches, best first; recent use breaks ties and lifts a little.
    /// - recent: item keys, most recent first.
    public static func results(_ query: String, in items: [Item], recent: [String] = []) -> [Item] {
        let rank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.isEmpty {
            // What you used lately, your open windows (last used first, the
            // one you're in last of all), then the rest by title.
            func group(_ i: Item) -> Int { i.isFocusedWindow ? 2 : i.isWindow ? 0 : 1 }
            return items.enumerated().sorted { l, r in
                let a = rank[l.element.key] ?? .max, b = rank[r.element.key] ?? .max
                if a != b { return a < b }
                let ga = group(l.element), gb = group(r.element)
                if ga != gb { return ga < gb }
                if l.element.isWindow { return l.offset < r.offset }
                if case .choice = l.element.kind { return l.offset < r.offset }     // as given
                return l.element.title.localizedCaseInsensitiveCompare(r.element.title) == .orderedAscending
            }.map(\.element)
        }
        let scored: [(Item, Bool, Int, Int)] = items.enumerated().compactMap { i, item in
            var total = 0
            let words = item.words
            for t in tokens {
                guard let s = words.compactMap({ WindowSearch.score(t, in: $0) }).max() else { return nil }
                total += s
            }
            // "te": Terminal and TextEdit before Sys-te-m Settings, however
            // lately you used that; recent use only sorts within each group.
            let starts = tokens.allSatisfy { t in words.contains { startsAWord(t, in: $0) } }
            if let r = rank[item.key] { total += max(2, 12 - r) }      // used lately: a little higher
            if item.isWindow { total += 4 }                             // "slack": the open window before the app
            if item.isFocusedWindow { total -= 50 }                     // you're already there
            return (item, starts, total, i)
        }
        return scored.sorted { l, r in
            if l.1 != r.1 { return l.1 }
            if l.2 != r.2 { return l.2 > r.2 }
            if l.0.title.count != r.0.title.count { return l.0.title.count < r.0.title.count }
            return l.3 < r.3
        }.map(\.0)
    }

    // MARK: how a match reads

    /// One match as the menu writes it: "Open *No*tes", or "*No*tes  Ideas for
    /// the weekend [3]".
    public struct Look: Equatable {
        /// Dimmer, before the name: what ↩ does, where the name alone could
        /// mean two things.
        public var verb: String?
        public var name: String
        /// Positions in `name` of the letters you typed.
        public var nameLetters: [Int] = []
        /// Dimmer, after the name: a window's title.
        public var title: String?
        public var titleLetters: [Int] = []
        /// In a small box at the end: a window's workspace.
        public var badge: String?

        public init(verb: String? = nil, name: String, nameLetters: [Int] = [], title: String? = nil,
                    titleLetters: [Int] = [], badge: String? = nil) {
            self.verb = verb; self.name = name; self.nameLetters = nameLetters
            self.title = title; self.titleLetters = titleLetters; self.badge = badge
        }

        /// For VoiceOver.
        public var spoken: String {
            ([verb, name].compactMap { $0 }.joined(separator: " ")) + (title.map { ", \($0)" } ?? "")
                + (badge.map { ", workspace \($0)" } ?? "")
        }
    }

    /// How `items` (what matched `query`) read in the menu. A window is its
    /// app's name; its title comes with it once you type, or when the app has
    /// more than one window. An app that also has a window here says "Open".
    public static func looks(_ items: [Item], query: String, nameLimit: Int = 40, titleLimit: Int = 30) -> [Look] {
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var windows: [String: Int] = [:]
        for case .window(_, _, let app, _, _) in items.map(\.kind) { windows[app, default: 0] += 1 }
        return items.map { item in
            let words = item.words
            // Each word you typed marks letters where it fits best, as in `results`.
            var letters: [Int: Set<Int>] = [:]
            switch item.kind {
            case .result, .webSearch, .shell: break
            default:
                for t in tokens {
                    var best: (word: Int, match: (score: Int, letters: [Int]))?
                    for (i, w) in words.enumerated() {
                        if let m = WindowSearch.match(t, in: w), m.score > (best?.match.score ?? .min) { best = (i, m) }
                    }
                    if let best { letters[best.word, default: []].formUnion(best.match.letters) }
                }
            }
            let name = excerpt(words[0], letters: letters[0] ?? [], limit: nameLimit)
            var look = Look(name: name.text, nameLetters: name.letters)
            switch item.kind {
            case .window(_, _, let app, let title, _):
                look.badge = item.detail
                if !title.isEmpty, title != app, !tokens.isEmpty || windows[app, default: 0] > 1 {
                    let t = excerpt(title, letters: letters[1] ?? [], limit: titleLimit)
                    look.title = t.text
                    look.titleLetters = t.letters
                }
            case .app where windows[item.title] != nil:
                look.verb = "Open"
            case .webSearch:
                look.verb = "Search the web for"
            case .shell:
                look.verb = "Run"
            default: break
            }
            return look
        }
    }

    /// What ↩ can still do when nothing matches what you typed.
    public static func fallbacks(_ text: String) -> [Item] {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        return [Item(title: t, kind: .webSearch(t)), Item(title: t, kind: .shell(t))]
    }

    /// The web search for `text`.
    public static func searchURL(_ text: String) -> URL? {
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: text)]
        return c.url
    }

    /// The rest of the first match's name, for the grey text after what you
    /// typed: "saf" → "ari". Only when its name starts with what you typed.
    public static func completion(_ text: String, first: Item?) -> String {
        guard let first, !text.isEmpty, !text.hasSuffix(" ") else { return "" }
        switch first.kind {
        case .result, .webSearch, .shell, .choice: return ""
        default: break
        }
        let name = first.words[0]                 // a window: its app, as the match shows it
        guard name.count > text.count, name.lowercased().hasPrefix(text.lowercased()) else { return "" }
        return String(name.dropFirst(text.count))
    }

    /// `text` in at most `limit` characters: its beginning, or, when what you
    /// typed is further in, the part around that.
    static func excerpt(_ text: String, letters: Set<Int>, limit: Int) -> (text: String, letters: [Int]) {
        let t = Array(text)
        guard t.count > limit else { return (text, letters.sorted()) }
        var from = 0
        if let last = letters.max(), let firstLetter = letters.min(), last >= limit - 1 {
            // A little before the first letter, further if the last one wouldn't
            // fit (with an "…" at both ends), never past the first.
            from = max(1, min(max(firstLetter - 6, last - limit + 3), firstLetter, t.count - limit + 1))
        }
        let room = limit - (from > 0 ? 1 : 0)
        let cut = from + room < t.count
        let part = t[from..<(cut ? from + room - 1 : t.count)]
        let shift = (from > 0 ? 1 : 0) - from
        return ((from > 0 ? "…" : "") + String(part) + (cut ? "…" : ""),
                letters.filter { part.indices.contains($0) }.map { $0 + shift }.sorted())
    }

    /// Whether `token` begins where a word of `text` does ("te" in "Text
    /// Edit", "Teams"; "set" in "System Settings"; not "te" in "System").
    static func startsAWord(_ token: String, in text: String) -> Bool {
        let t = Array(text)
        guard let first = token.first?.lowercased() else { return true }
        for i in t.indices where t[i].lowercased() == first {
            let atStart = i == 0 || !(t[i - 1].isLetter || t[i - 1].isNumber) || (t[i].isUppercase && t[i - 1].isLowercase)
            if atStart, WindowSearch.score(token, in: String(t[i...])) != nil { return true }
        }
        return false
    }

    /// "call sam": a script that takes an argument, named by what you typed
    /// first, and the rest. nil when the text doesn't start that way.
    public static func argumentMode(_ query: String, in items: [Item]) -> (script: Item, argument: String)? {
        let q = query.lowercased()
        var best: (Item, Int)?
        for item in items {
            guard let s = item.script, !s.arguments.isEmpty else { continue }
            for k in s.keywords + [s.title] {
                let k = k.lowercased()
                guard !k.isEmpty, q.hasPrefix(k + " "), k.count > (best?.1 ?? 0) else { continue }
                best = (item, k.count)
            }
        }
        guard let (item, n) = best else { return nil }
        return (item, String(query.dropFirst(n + 1)))
    }

    /// What you typed, split into a script's arguments: one word each, and
    /// the last one gets the rest ("call sam huber" with one argument: "sam huber").
    public static func split(_ text: String, into count: Int) -> [String] {
        guard count > 0 else { return [] }
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return [] }
        return t.split(separator: " ", maxSplits: count - 1, omittingEmptySubsequences: true).map(String.init)
    }

    // MARK: scripts

    /// A script from its file: its `@kachel.` lines, else its name
    /// ("open-ticket.sh" → "Open ticket"). Raycast's script command lines
    /// (`@raycast.title`, `@raycast.argument1 {json}`, `@raycast.mode`) are
    /// read too, so a script from there works as it is.
    public static func script(path: String, text: String) -> Script {
        let file = (path as NSString).lastPathComponent
        let stem = (file as NSString).deletingPathExtension
        var title: String?
        var own: [Argument] = []                 // @kachel.argument, in order
        var theirs: [Int: Argument] = [:]        // @raycast.argumentN
        var interpreter: String?
        var silent = false
        for (n, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).prefix(60).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if n == 0, line.hasPrefix("#!") {
                interpreter = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                continue
            }
            let kachel = line.range(of: "@kachel.")
            guard let r = kachel ?? line.range(of: "@raycast.") else { continue }
            let prefix = line[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            guard ["#", "//", "--", ";"].contains(prefix) else { continue }
            let rest = line[r.upperBound...]
            let key = rest.prefix { !$0.isWhitespace }
            let value = rest.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
            switch (kachel != nil, key) {
            case (_, "title"): if !value.isEmpty { title = value }
            case (true, "silent"): silent = true
            case (true, "argument"):
                // "Note (optional)": you may leave it out.
                var name = value, optional = false
                if name.lowercased().hasSuffix("(optional)") {
                    optional = true
                    name = String(name.dropLast(10)).trimmingCharacters(in: .whitespaces)
                }
                own.append(Argument(placeholder: name, optional: optional))
            case (true, "choices"):
                // For the argument above it (the first one, if there's none yet).
                guard !value.isEmpty else { break }
                if own.isEmpty { own.append(Argument(placeholder: "", optional: false)) }
                own[own.count - 1].choicesCommand = value
            case (false, "mode"): silent = value == "silent"
            case (false, "argument1"), (false, "argument2"), (false, "argument3"):
                theirs[Int(String(key.last!))!] = argument(value)
            default: break
            }
        }
        let name = title ?? readable(stem)
        var keywords = [stem.lowercased()]
        if let first = name.split(separator: " ").first.map({ $0.lowercased() }), first != keywords[0] { keywords.append(first) }
        let arguments = own.isEmpty ? (1...3).compactMap { theirs[$0] } : own
        return Script(path: path, title: name, keywords: keywords, arguments: arguments, interpreter: interpreter, silent: silent)
    }

    /// `{ "type": "text", "placeholder": "Name", "optional": true }`, or a
    /// dropdown: `"type": "dropdown", "data": [{ "title": "Sam", "value": "sam@x.ch" }]`.
    private static func argument(_ json: String) -> Argument {
        let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        let data = d["data"] as? [[String: Any]] ?? []
        let choices = data.compactMap { e -> Choice? in
            let v = e["value"] as? String ?? e["title"] as? String
            guard let v else { return nil }
            return Choice(title: e["title"] as? String ?? v, value: v)
        }
        return Argument(placeholder: d["placeholder"] as? String ?? "", optional: d["optional"] as? Bool ?? false, choices: choices)
    }

    /// A choices command's output: a line each, `title<tab>value` or just the value.
    public static func choices(fromOutput text: String) -> [Choice] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = parts.first, !first.isEmpty else { return nil }
            return Choice(title: first, value: parts.count > 1 && !parts[1].isEmpty ? parts[1] : first)
        }
    }

    /// Which of a script's arguments you're typing: its number, what you
    /// typed of it, and what came before ("hello wor" with two: 1, "wor", "hello ").
    public static func argumentPosition(_ text: String, count: Int) -> (index: Int, part: String, before: String) {
        guard count > 1 else { return (0, text, "") }
        let parts = text.split(separator: " ", maxSplits: count - 1, omittingEmptySubsequences: false)
        let part = String(parts.last ?? "")
        return (max(0, parts.count - 1), part, String(text.dropLast(part.count)))
    }

    /// "open-ticket" → "Open ticket".
    static func readable(_ stem: String) -> String {
        let words = stem.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Where Homebrew and Nix put tools: apps only get the system's PATH.
    public static let toolPath = "/opt/homebrew/bin:/usr/local/bin:$HOME/.nix-profile/bin:/etc/profiles/per-user/$USER/bin:/run/current-system/sw/bin"

    /// The environment every shell command Kachel starts runs with (spawn,
    /// the terminal, scratchpads, bar widgets, scripts, hooks): `env` with
    /// Homebrew's and Nix's tools on the PATH, before the system's.
    public static func toolEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = env
        let home = env["HOME"] ?? NSHomeDirectory(), user = env["USER"] ?? NSUserName()
        let tools = toolPath.replacingOccurrences(of: "$HOME", with: home).replacingOccurrences(of: "$USER", with: user)
        let system = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let rest = system.split(separator: ":").map(String.init).filter { !tools.split(separator: ":").map(String.init).contains($0) }
        env["PATH"] = ([tools] + rest).joined(separator: ":")
        return env
    }

    /// The shell line that runs `script` with `arguments` (single-quoted),
    /// from its own folder, with the usual places for Homebrew and Nix tools
    /// on the PATH (see toolEnvironment; set here too for the script's own children).
    public static func shellLine(_ script: Script, arguments: [String], executable: Bool) -> String {
        let dir = (script.path as NSString).deletingLastPathComponent
        let run = executable ? quote(script.path) : (script.interpreter ?? "/bin/sh") + " " + quote(script.path)
        let path = toolPath
        return "PATH=\"\(path):$PATH\"; cd \(quote(dir)) && exec \(run)" + arguments.map { " " + quote($0) }.joined()
    }

    /// What ↩ does while you type a script's arguments.
    public enum Step: Equatable {
        /// A choice went in, and another argument is needed: the text now.
        case typeMore(String)
        /// Run it with these.
        case run([String])
        /// An argument it needs is missing.
        case missing
    }

    /// ↩ on a script's arguments: with `choice` (the value of the one
    /// chosen), it takes the place of what you typed of that argument;
    /// without, what you typed is split up. A choice stays one argument,
    /// spaces and all.
    public static func enter(_ typed: String, choice: String?, arguments: [Argument]) -> Step {
        let required = arguments.filter { !$0.optional }.count
        if let choice {
            let pos = argumentPosition(typed, count: arguments.count)
            if arguments.dropFirst(pos.index + 1).contains(where: { !$0.optional }) {
                return .typeMore(pos.before + choice + " ")
            }
            let args = split(pos.before, into: pos.index) + [choice]
            return args.count >= required ? .run(args) : .missing
        }
        let args = split(typed, into: arguments.count)
        return args.count >= required ? .run(args) : .missing
    }

    /// What a script said: its last line with something on it, colour codes aside.
    public static func lastLine(_ text: String) -> String {
        let plain = text.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        return plain.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
    }

    /// A script's choices command, run like the script: from its folder, with the same PATH.
    public static func choicesLine(_ script: Script, command: String) -> String {
        let path = toolPath
        return "PATH=\"\(path):$PATH\"; cd \(quote(script.folder)) && \(command)"
    }

    public static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: Kachel's own commands

    /// The commands worth picking from a menu: going places, layouts,
    /// scratchpads, and Kachel's windows.
    public static func commands(workspaces: [String], scratchpads: [String], layouts: [LayoutKind], screens: Int = 1,
                                keepAwake: [Int] = BarSettings().keepAwakeMinutes, projects: [String] = []) -> [Item] {
        var out: [Command] = workspaces.indices.map { .greedyView($0) }
        out += projects.map { .project($0) }
        out += scratchpads.map { .scratchpad($0) }
        out += layouts.map { .setLayout($0) }
        out += [.nextLayout, .toggleFloat, .toggleFullscreen, .resetSizes, .toggleTiling, .windowSearch, .appRule,
                .toggleFocusFollowsMouse, .settings, .shortcuts, .tour, .welcome, .reload, .restart, .quit]
        // The window you're in: "move 4", "close", "master".
        out += workspaces.indices.map { .shift($0) }
        out += [.close, .swapMaster, .windowBack, .mark(nil), .jumpToMark(nil)]
        if screens > 1 { out += [.shiftToNextScreen, .shiftToPrevScreen] }
        // Keep awake, also as "caffeinate 8h" / "decaffeinate" (like Raycast's).
        out += keepAwake.map { .keepAwake(minutes: $0) } + [.keepAwake(minutes: nil), .keepAwakeOff]
        return out.map { c in
            var title = ShortcutList.describe(c).label
            var aliases: [String] = []
            if case .greedyView(let i) = c, i < workspaces.count { title = "Workspace \(workspaces[i])" }
            if case .shift(let i) = c, i < workspaces.count { title = "Move window to workspace \(workspaces[i])" }
            if case .settings = c { title = "Kachel Settings" }
            if case .keepAwake(let m) = c { aliases = ["caffeinate" + (m.map { " " + BarSettings.durationText($0) } ?? "")] }
            if case .keepAwakeOff = c { aliases = ["decaffeinate", "caffeinate off"] }
            return Item(title: title, kind: .command(c.configText), aliases: aliases)
        }
    }

    /// "caffeinate 3 hours", "keep awake 90m", "caffeinate 8": keep awake for
    /// exactly that long, whatever the menu's usual times are. A bare number
    /// is hours. nil when the text isn't that.
    public static func keepAwake(_ query: String) -> Item? {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard let prefix = ["caffeinate", "keep-awake", "keep awake", "awake"].first(where: { q.hasPrefix($0 + " ") }) else { return nil }
        var spoken = String(q.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        if spoken.hasPrefix("for ") { spoken = String(spoken.dropFirst(4)) }
        if Double(spoken) != nil { spoken += "h" }
        let words: [(String, String)] = [("hours", "h"), ("hour", "h"), ("hrs", "h"), ("hr", "h"),
                                         ("minutes", "m"), ("minute", "m"), ("mins", "m"), ("min", "m"), (" and ", ""), (" ", "")]
        for (long, short) in words { spoken = spoken.replacingOccurrences(of: long, with: short) }
        guard let m = try? BarSettings.durations([spoken]).first else { return nil }
        let c = Command.keepAwake(minutes: m)
        return Item(title: ShortcutList.describe(c).label, kind: .command(c.configText))
    }
}
