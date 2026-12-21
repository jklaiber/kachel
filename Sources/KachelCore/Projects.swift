import Foundation

/// A set of apps on chosen workspaces, opened with one command:
///
///   projects:
///     work:
///       - workspace: 1
///         open: [Terminal, Safari]
///         layout: tall
///       - workspace: 3
///         open: [com.tinyspeck.slackmacgap]
///
/// `project work` (or `kachel up work`) opens what isn't running yet, brings
/// what is to its workspace, and sets the layouts. You stay where you are.
public struct Project: Equatable {
    public struct Place: Equatable {
        public var workspace: String
        /// Bundle IDs or app names, like rules.
        public var open: [String]
        public var layout: LayoutKind?
        /// Commands of your own: `open -na "Google Chrome" --args --new-window URL`.
        public var run: [Run]
        public init(workspace: String, open: [String], layout: LayoutKind? = nil, run: [Run] = []) {
            self.workspace = workspace; self.open = open; self.layout = layout; self.run = run
        }
    }

    /// A shell command, and the app whose next new window it opens: that
    /// window goes on the project's workspace, the app's others stay put.
    /// Without an app the command just runs.
    public struct Run: Equatable {
        public var command: String
        public var app: String?
        public init(_ command: String, app: String? = nil) { self.command = command; self.app = app }
    }

    public var name: String
    public var places: [Place]
    public init(name: String, places: [Place]) { self.name = name; self.places = places }

    /// Which workspace (index) an app goes to in this project, if any.
    public func workspace(bundleID: String?, appName: String?, in settings: Settings) -> Int? {
        for p in places where p.open.contains(where: { Self.same($0, bundleID: bundleID, appName: appName) }) {
            return settings.workspaceIndex(named: p.workspace)
        }
        return nil
    }

    public static func same(_ app: String, bundleID: String?, appName: String?) -> Bool {
        let a = app.lowercased()
        return a == bundleID?.lowercased() || a == appName?.lowercased()
    }
}

extension Settings {
    public func project(named name: String) -> Project? {
        projects.first { $0.name.lowercased() == name.lowercased() }
    }

    static func parseProjects(_ v: Any, workspaces: [String]) throws -> [Project] {
        if v is NSNull { return [] }
        guard let dict = v as? [String: Any] else {
            throw SettingsError("projects must be a mapping: a name, then its workspaces (see the example in the docs)")
        }
        var probe = Settings()
        probe.workspaces = workspaces
        return try dict.keys.sorted().map { name in
            let ctx = "projects.\(name)"
            guard !name.contains(" ") else { throw SettingsError("\(ctx): a project's name can't contain spaces") }
            guard let list = dict[name] as? [Any] else { throw SettingsError("\(ctx) must be a list of workspaces") }
            let places: [Project.Place] = try list.enumerated().map { i, item in
                let at = "\(ctx)[\(i + 1)]"
                guard let d = item as? [String: Any] else { throw SettingsError("\(at) must be a mapping with workspace: and open:") }
                if let bad = d.keys.first(where: { !["workspace", "open", "layout"].contains($0) }) {
                    throw SettingsError("\(at): unknown setting '\(bad)' (use workspace, open, layout)")
                }
                guard let ws = d["workspace"].map({ "\($0)" }), probe.workspaceIndex(named: ws) != nil else {
                    throw SettingsError("\(at) needs workspace: one of \(workspaces.joined(separator: ", "))")
                }
                var open: [String] = [], run: [Project.Run] = []
                let items: [Any] = d["open"].map { ($0 as? [Any]) ?? [$0] } ?? []
                for (j, o) in items.enumerated() {
                    guard let m = o as? [String: Any] else { open.append("\(o)"); continue }
                    let here = "\(at).open[\(j + 1)]"
                    if let bad = m.keys.first(where: { !["run", "app"].contains($0) }) {
                        throw SettingsError("\(here): unknown setting '\(bad)' (use run, and app for whose window it opens)")
                    }
                    guard let c = m["run"].map({ "\($0)" }), !c.trimmingCharacters(in: .whitespaces).isEmpty else {
                        throw SettingsError("\(here) needs run: a shell command")
                    }
                    let app = m["app"].map { "\($0)" }
                    run.append(Project.Run(c, app: app?.isEmpty == true ? nil : app))
                }
                var layout: LayoutKind?
                if let l = d["layout"] {
                    guard let k = LayoutKind(configName: "\(l)") else { throw SettingsError("\(at): unknown layout '\(l)'") }
                    layout = k
                }
                return Project.Place(workspace: ws, open: open.filter { !$0.isEmpty }, layout: layout, run: run)
            }
            return Project(name: name, places: places)
        }
    }
}

extension Settings {
    /// Replace `projects:` as a whole (the settings window edits them
    /// together). Comments above the section stay, also the commented-out
    /// example under it; comments inside the old entries don't.
    public static func setProjects(_ text: String, _ projects: [Project]) -> String {
        var entries: [String] = []
        for p in projects.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
            entries.append("  \(yamlScalar(p.name)):")
            if p.places.isEmpty { entries[entries.count - 1] += " []" }
            for place in p.places {
                entries.append("    - workspace: \"\(place.workspace.replacingOccurrences(of: "\"", with: ""))\"")
                if place.run.isEmpty {
                    entries.append("      open: \(flowList(place.open))")
                } else {
                    entries.append("      open:")
                    entries += place.open.map { "        - \(yamlScalar($0))" }
                    for r in place.run {
                        // Single quotes: a command's quotes and backslashes stay as they are.
                        entries.append("        - run: '\(r.command.replacingOccurrences(of: "'", with: "''"))'")
                        if let a = r.app { entries.append("          app: \(yamlScalar(a))") }
                    }
                }
                if let l = place.layout { entries.append("      layout: \(l.configName)") }
            }
        }
        var lines = text.components(separatedBy: "\n")
        guard let head = lines.firstIndex(where: { $0.hasPrefix("projects:") }) else {
            let block = projects.isEmpty ? ["projects: {}"] : ["projects:"] + entries
            let at = lines.firstIndex { $0.hasPrefix("# Keys:") } ?? lines.firstIndex { $0.hasPrefix("keys:") } ?? lines.count
            lines.insert(contentsOf: block + [""], at: at)
            return lines.joined(separator: "\n")
        }
        // Drop the old entries: indented lines up to the next top-level line,
        // keeping indented comments.
        var i = head + 1
        while i < lines.count, lines[i].isEmpty || lines[i].hasPrefix(" ") {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, !t.hasPrefix("#") { lines.remove(at: i) } else { i += 1 }
        }
        lines[head] = projects.isEmpty ? "projects: {}" : "projects:"
        lines.insert(contentsOf: entries, at: head + 1)
        return lines.joined(separator: "\n")
    }
}

extension Project {
    /// "Take from Now": the apps and layouts open now, keeping the commands
    /// (they open windows of their own, which aren't "the apps on a workspace").
    public static func places(now: [Place], keepingCommandsOf old: [Place]) -> [Place] {
        var out = now
        for o in old where !o.run.isEmpty {
            if let i = out.firstIndex(where: { $0.workspace == o.workspace }) {
                out[i].run = o.run
            } else {
                out.append(Place(workspace: o.workspace, open: [], layout: o.layout, run: o.run))
            }
        }
        return out
    }
}

extension Project.Run {
    /// Starting points for "Add Command" in Settings, to edit from there.
    public static let recipes: [(name: String, run: Project.Run)] = [
        ("A Web Page in a New Chrome Window",
         .init(#"open -na "Google Chrome" --args --new-window https://example.com"#, app: "com.google.Chrome")),
        ("A Web Page in a New Safari Window",
         .init(#"osascript -e 'tell application "Safari" to make new document with properties {URL:"https://example.com"}'"#, app: "com.apple.Safari")),
        ("A New iTerm Window",
         .init(#"osascript -e 'tell application "iTerm" to create window with default profile'"#, app: "com.googlecode.iterm2")),
        ("A New Terminal Window",
         .init(#"osascript -e 'tell application "Terminal" to do script ""'"#, app: "com.apple.Terminal")),
        ("Any Command (No Window)", .init(#"shortcuts run "My Shortcut""#)),
    ]
}
