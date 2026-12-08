import AppKit
import KachelCore

/// What `kachel subscribe` watches. Compared after every change Kachel shows
/// in the bar, so an event goes out exactly when the bar would change.
struct EventState: Equatable {
    var workspace: Int
    /// The workspace on each display.
    var screens: [Int]
    var layouts: [String]
    var windows: [[WindowID]]
    var focused: WindowID?
    var title: String
    /// Every window Kachel manages, with what a window-closed event says of it.
    var known: [WindowID: KnownWindow] = [:]
    var floating: Set<WindowID> = []
    var fullscreen: [Bool] = []
    var paused = false
    /// Each scratchpad that has a window: showing (true) or put away.
    var scratchpads: [String: Bool] = [:]
    var screenNames: [String] = []
    /// The active setup's name.
    var setup: String?
}

struct KnownWindow: Equatable {
    var app: String
    var bundleID: String
    var workspace: String
}

extension WindowManager {
    static let eventKinds = API.events

    func eventState() -> EventState {
        let f = ss.current.focused.flatMap { windows[$0] != nil ? $0 : nil }
        return EventState(workspace: ss.currentWorkspaceIndex,
                          screens: ss.screenWorkspace,
                          layouts: ss.workspaces.map { tilingPaused ? "paused" : $0.effectiveLayout.configName },
                          windows: ss.workspaces.map { ws in ws.windows.filter { windows[$0] != nil && !scratchParked.contains($0) } },
                          focused: f, title: f.flatMap { windows[$0]?.title } ?? "",
                          known: knownWindows(),
                          floating: ss.floating.filter { windows[$0] != nil },
                          fullscreen: ss.workspaces.map(\.fullscreen),
                          paused: tilingPaused,
                          scratchpads: scratchWindow.filter { windows[$0.value] != nil }.mapValues { !scratchParked.contains($0) },
                          screenNames: screens.map(\.name),
                          setup: activeSetup?.name)
    }

    private func knownWindows() -> [WindowID: KnownWindow] {
        var out: [WindowID: KnownWindow] = [:]
        for ws in ss.workspaces {
            for id in ws.windows {
                guard let w = windows[id] else { continue }
                out[id] = KnownWindow(app: appName(of: w), bundleID: w.bundleID ?? "", workspace: ws.tag)
            }
        }
        return out
    }

    /// Hooks (`hooks:` in the config) and `kachel subscribe` hear it.
    private func dispatch(_ kind: String, _ line: String) {
        if onEvent != nil, eventsWanted() { onEvent?(kind, line) }
        for command in Config.current.hooks[kind] ?? [] {
            spawn(API.hookLine(command, environment: API.environment(event: kind, json: line)))
        }
    }

    /// An event that isn't a change of state (the config was read again).
    func announce(_ kind: String, _ fields: [String: Any]) {
        guard managing, let line = Self.eventLine(kind, fields) else { return }
        dispatch(kind, line)
    }

    static func eventLine(_ kind: String, _ fields: [String: Any]) -> String? {
        var d = fields
        d["event"] = kind
        d["version"] = API.version
        guard let data = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Sends the events for what changed since the last call.
    func publishEvents() {
        guard managing, (onEvent != nil && eventsWanted()) || !Config.current.hooks.isEmpty else { return }
        let now = eventState()
        guard let before = lastEvents else { lastEvents = now; return }
        guard now != before else { return }
        lastEvents = now
        for (kind, line) in events(from: before, to: now) { dispatch(kind, line) }
    }

    /// The events between two states (before nil: what a new subscriber gets first).
    func events(from before: EventState?, to now: EventState) -> [(kind: String, line: String)] {
        var out: [(String, String)] = []
        func tag(_ i: Int) -> String { ss.workspaces.indices.contains(i) ? ss.workspaces[i].tag : "" }
        func emit(_ kind: String, _ fields: [String: Any]) {
            if let line = Self.eventLine(kind, fields) { out.append((kind, line)) }
        }
        if before == nil || before!.workspace != now.workspace || before!.screens != now.screens {
            emit("workspace", ["workspace": tag(now.workspace),
                               "previous": before.map { tag($0.workspace) } ?? NSNull(),
                               "screen": ss.currentScreen + 1,
                               "visible": now.screens.map(tag)])
        }
        if let before {
            for i in now.layouts.indices where i >= before.layouts.count || before.layouts[i] != now.layouts[i] {
                emit("layout", ["workspace": tag(i), "layout": now.layouts[i]])
            }
            for i in now.windows.indices where i >= before.windows.count || before.windows[i] != now.windows[i] {
                emit("windows", ["workspace": tag(i), "windows": now.windows[i]])
            }
        } else {
            emit("layout", ["workspace": tag(now.workspace), "layout": now.layouts[now.workspace]])
        }
        if let before {
            // Opened first, so a hook placing a new window sees it before it's focused.
            for id in now.known.keys.sorted() where before.known[id] == nil {
                guard let w = windows[id], let k = now.known[id] else { continue }
                emit("window-opened", ["window": ["id": id, "app": k.app, "bundle-id": k.bundleID, "title": w.title,
                                                  "workspace": k.workspace, "floating": now.floating.contains(id)]])
            }
            for id in before.known.keys.sorted() where now.known[id] == nil {
                let k = before.known[id]!
                emit("window-closed", ["window": ["id": id, "app": k.app, "bundle-id": k.bundleID, "workspace": k.workspace]])
            }
            for id in now.floating.symmetricDifference(before.floating).sorted() where now.known[id] != nil && before.known[id] != nil {
                emit("floating", ["window": id, "floating": now.floating.contains(id)])
            }
            for i in now.fullscreen.indices where i < before.fullscreen.count && before.fullscreen[i] != now.fullscreen[i] {
                emit("fullscreen", ["workspace": tag(i), "fullscreen": now.fullscreen[i]])
            }
            for name in now.scratchpads.keys.sorted() where before.scratchpads[name] != now.scratchpads[name] {
                emit("scratchpad", ["name": name, "visible": now.scratchpads[name]!])
            }
            if before.paused != now.paused { emit("tiling", ["paused": now.paused]) }
            if before.setup != now.setup {
                emit("setup", ["setup": now.setup ?? NSNull(), "previous": before.setup ?? NSNull(),
                               "displays": Setup.displays(of: screenInfos)])
            }
            if before.screenNames != now.screenNames {
                emit("screens", ["screens": now.screenNames.enumerated().map { i, n -> [String: Any] in
                    ["index": i + 1, "name": n, "workspace": now.screens.indices.contains(i) ? tag(now.screens[i]) : NSNull()]
                }])
            }
        }
        if before == nil || before!.focused != now.focused || before!.title != now.title {
            var window: Any = NSNull()
            if let id = now.focused, let w = windows[id] {
                window = ["id": id, "app": appName(of: w), "bundle-id": w.bundleID ?? "", "title": w.title]
            }
            emit("focus", ["workspace": tag(now.workspace), "window": window])
        }
        return out
    }

    /// For a new subscriber: where things are now.
    func currentEvents() -> [(kind: String, line: String)] {
        guard managing else { return [] }
        publishEvents()                   // the others hear what's pending first
        let now = eventState()
        lastEvents = now
        return events(from: nil, to: now)
    }
}
