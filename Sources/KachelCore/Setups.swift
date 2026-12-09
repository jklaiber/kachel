import Foundation

/// A display setup: "MacBook" (the built-in display alone), "Home office"
/// (two external displays, the lid closed). While exactly its displays are
/// connected, its layouts and pins apply, over the top-level ones.
public struct Setup: Equatable {
    public var name: String
    /// `builtin`, or part of a display's name ("DELL U2723QE"), one per display.
    public var displays: [String]
    public var workspaceLayouts: [String: LayoutKind] = [:]
    public var workspaceScreens: [String: String] = [:]
    /// Come back to it the way you left it (layouts, which workspace each
    /// display shows) instead of its definition (#24).
    public var remember = false

    public init(name: String, displays: [String], workspaceLayouts: [String: LayoutKind] = [:],
                workspaceScreens: [String: String] = [:], remember: Bool = false) {
        self.name = name; self.displays = displays
        self.workspaceLayouts = workspaceLayouts; self.workspaceScreens = workspaceScreens
        self.remember = remember
    }

    /// What it sets up, without its name: when this changes, how you left
    /// the setup no longer counts and its definition applies again.
    public var definition: String {
        let layouts = workspaceLayouts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.configName)" }
        let pins = workspaceScreens.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        return ([displays.joined(separator: ",")] + layouts + pins).joined(separator: ";")
    }

    /// Whether these are exactly its displays: each of its entries is a
    /// different connected display, and none is left over.
    public func matches(_ screens: [ScreenInfo]) -> Bool {
        guard displays.count == screens.count else { return false }
        var used = [Bool](repeating: false, count: screens.count)
        func place(_ i: Int) -> Bool {
            guard i < displays.count else { return true }
            for s in screens.indices where !used[s] && Setup.display(displays[i], is: screens[s]) {
                used[s] = true
                if place(i + 1) { return true }
                used[s] = false
            }
            return false
        }
        return place(0)
    }

    /// `builtin` is the Mac's own display; anything else, part of a name.
    public static func display(_ entry: String, is screen: ScreenInfo) -> Bool {
        let e = entry.lowercased().trimmingCharacters(in: .whitespaces)
        if ["builtin", "built-in", "laptop"].contains(e) { return screen.builtin }
        return !screen.builtin && screen.name.lowercased().contains(e)
    }

    /// How a setup names these displays: `builtin` and each one's name.
    public static func displays(of screens: [ScreenInfo]) -> [String] {
        screens.map { $0.builtin ? "builtin" : $0.name }
    }

    /// The setup for exactly these displays, if there is one (the first, if two fit).
    public static func active(_ setups: [Setup], screens: [ScreenInfo]) -> Setup? {
        setups.first { $0.matches(screens) }
    }
}

extension Settings {
    /// These settings with `setup`'s layouts and pins over the top-level ones
    /// (for its workspaces; the others keep the top-level ones).
    public func applying(_ setup: Setup?) -> Settings {
        guard let setup else { return self }
        var s = self
        // A workspace is named by its name or number: drop the top-level entry
        // under either spelling when the setup sets one.
        func merge<V>(_ base: [String: V], _ over: [String: V]) -> [String: V] {
            var out = base
            for (k, v) in over {
                if let i = workspaceIndex(k) {
                    out[workspaces[i]] = nil
                    out["\(i + 1)"] = nil
                }
                out[k] = v
            }
            return out
        }
        s.workspaceLayouts = merge(workspaceLayouts, setup.workspaceLayouts)
        s.workspaceScreens = merge(workspaceScreens, setup.workspaceScreens)
        return s
    }

    /// "mail" or "3" → the workspace's index.
    public func workspaceIndex(_ key: String) -> Int? {
        if let i = workspaces.firstIndex(of: key) { return i }
        if let n = Int(key), n >= 1, n <= workspaces.count { return n - 1 }
        return nil
    }

    /// The pattern a workspace is pinned to (`workspace-screens`), by name or number.
    public func configuredScreen(forWorkspace i: Int) -> String? {
        guard workspaces.indices.contains(i) else { return nil }
        return workspaceScreens[workspaces[i]] ?? workspaceScreens["\(i + 1)"]
    }

    static func setups(_ v: Any, in s: Settings) throws -> [Setup] {
        if v is NSNull { return [] }
        guard let list = v as? [Any] else { throw SettingsError("setups must be a list") }
        let out = try list.enumerated().map { i, item -> Setup in
            let ctx = "setups[\(i + 1)]"
            guard let d = item as? [String: Any] else { throw SettingsError("\(ctx) must be a mapping with name and displays") }
            let keys = ["name", "displays", "workspace-layouts", "workspace-screens", "remember"]
            for k in d.keys.sorted() where !keys.contains(k) {
                throw SettingsError("\(ctx): unknown key '\(k)' (\(keys.joined(separator: ", ")))")
            }
            guard let name = d["name"].map({ "\($0)".trimmingCharacters(in: .whitespaces) }), !name.isEmpty else {
                throw SettingsError("\(ctx) needs a name")
            }
            let ctxName = "setups: \(name)"
            guard let displays = (d["displays"] as? [Any])?.map({ "\($0)".trimmingCharacters(in: .whitespaces) }),
                  !displays.isEmpty, !displays.contains(where: \.isEmpty) else {
                throw SettingsError("\(ctxName) needs its displays, e.g. displays: [builtin] or [DELL U2723QE, LG]")
            }
            return Setup(name: name, displays: displays,
                         workspaceLayouts: try d["workspace-layouts"].map { try workspaceLayouts($0, in: s, "\(ctxName): workspace-layouts") } ?? [:],
                         workspaceScreens: try d["workspace-screens"].map { try workspaceScreens($0, in: s, "\(ctxName): workspace-screens") } ?? [:],
                         remember: try d["remember"].map { try bool($0, "\(ctxName): remember") } ?? false)
        }
        var seen = Set<String>()
        for p in out where !seen.insert(p.name.lowercased()).inserted {
            throw SettingsError("setups: the name '\(p.name)' is used twice")
        }
        return out
    }

    /// Replace the whole `setups:` list (the settings window edits them as a
    /// whole). Comments around the section stay, also the commented-out example.
    public static func setSetups(_ text: String, _ setups: [Setup]) -> String {
        func map<V>(_ m: [String: V], _ value: (V) -> String) -> String {
            let keys = m.keys.sorted { (Int($0) ?? .max, $0) < (Int($1) ?? .max, $1) }
            return "{" + keys.map { "\"\($0)\": \(value(m[$0]!))" }.joined(separator: ", ") + "}"
        }
        var entries: [String] = []
        for p in setups {
            entries.append("  - name: \(yamlScalar(p.name))")
            entries.append("    displays: \(flowList(p.displays))")
            if !p.workspaceLayouts.isEmpty { entries.append("    workspace-layouts: \(map(p.workspaceLayouts, \.configName))") }
            if !p.workspaceScreens.isEmpty { entries.append("    workspace-screens: \(map(p.workspaceScreens, yamlScalar))") }
            if p.remember { entries.append("    remember: true") }
        }
        var lines = text.components(separatedBy: "\n")
        guard let head = lines.firstIndex(where: { $0.hasPrefix("setups:") }) else {
            let block = setups.isEmpty ? ["setups: []"] : ["setups:"] + entries
            let at = lines.firstIndex { $0.hasPrefix("menubar-icon:") } ?? lines.firstIndex { $0.hasPrefix("# Keys:") } ?? lines.count
            lines.insert(contentsOf: block + [""], at: at)
            return lines.joined(separator: "\n")
        }
        var i = head + 1
        while i < lines.count, lines[i].isEmpty || lines[i].hasPrefix(" ") || lines[i].hasPrefix("#   ") {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, !t.hasPrefix("#") { lines.remove(at: i) } else { i += 1 }
        }
        lines[head] = setups.isEmpty ? "setups: []" : "setups:"
        lines.insert(contentsOf: entries, at: head + 1)
        return lines.joined(separator: "\n")
    }
}
