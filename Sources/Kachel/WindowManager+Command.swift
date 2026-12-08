import AppKit
import ApplicationServices
import KachelCore

extension WindowManager {
    // MARK: - the kachel command

    /// One line from `kachel …` (see Ctl.swift).
    func ctl(_ text: String) -> (ok: Bool, output: String) {
        let r = ctlReply(text)
        return (r.ok, r.output)
    }

    /// What goes back over the socket: the output, or the error with its code.
    func socketAnswer(_ text: String) -> (ok: Bool, output: String) {
        let r = ctlReply(text)
        return (r.ok, r.ok ? r.output : Ctl.errorReply(code: r.code ?? .badCommand, message: r.output))
    }

    /// The same, with why it didn't work (API.ErrorCode) for `kachel --json`.
    func ctlReply(_ text: String) -> (ok: Bool, output: String, code: API.ErrorCode?) {
        Log.info("kachel command: \(text)")
        func no(_ code: API.ErrorCode, _ message: String) -> (Bool, String, API.ErrorCode?) { (false, message, code) }
        let parts = text.split(separator: " ").map(String.init)
        switch parts.first {
        case "version":
            if parts.dropFirst().first == "--json" {
                return (true, Self.json(["app": AppVersion.string, "api": API.version]), nil)
            }
            return (true, "Kachel.app \(AppVersion.string)", nil)
        case "dump": dumpState(); return (true, "written to ~/Library/Logs/Kachel.log", nil)
        case "settings": settingsWindow.show(); return (true, "", nil)
        case "open-link":
            // A second copy of Kachel was started to open a kachel:// link and
            // hands it over: checked like any link (no shell, no keystrokes).
            guard parts.count == 2, let url = URL(string: parts[1]) else { return no(.badCommand, "open-link kachel://…") }
            let r = openLink(url)
            return (r.ok, r.output, r.ok ? nil : .badCommand)
        case "query":
            guard managing else { return no(.notManaging, "Kachel isn't managing windows yet (Accessibility permission)") }
            do {
                return (true, try query(Array(parts.dropFirst())), nil)
            } catch let e as API.TargetError {
                return no(e.code, e.message)
            } catch {
                return no(.badQuery, "\(error)")
            }
        default:
            // "shift 3; workspace 3": one after the other, up to the first that fails.
            let commands = API.commands(text)
            guard !commands.isEmpty else { return no(.badCommand, "no command") }
            for line in commands {
                do {
                    try run(line)
                } catch let e as API.TargetError {
                    return no(e.code, commands.count > 1 ? "\(line): \(e.message)" : e.message)
                } catch {
                    return no(.badCommand, commands.count > 1 ? "\(line): \(error)" : "\(error)")
                }
            }
            return (true, "", nil)
        }
    }

    /// One command, perhaps for a window or workspace other than yours.
    private func run(_ line: String) throws {
        let t = try API.target(line)
        let count = Config.current.workspaces.count
        if let id = t.window {
            guard managing else { throw API.TargetError(code: .notManaging, message: "Kachel isn't managing windows yet") }
            guard windows[id] != nil, ss.workspaceIndex(of: id) != nil else {
                throw API.TargetError(code: .noWindow, message: "there's no window \(id) (kachel query windows)")
            }
            // "focus --window 4127": go there, as from window search.
            if t.command == "focus" { goToWindow(id); return }
            let cmd = try Settings.parseCommand(t.command, workspaceCount: count, context: "command")
            try perform(cmd, window: id)
        } else if let name = t.workspace {
            guard let i = workspaceIndex(named: name) else {
                throw API.TargetError(code: .noWorkspace, message: "there's no workspace \(name) (kachel query workspaces)")
            }
            let cmd = try Settings.parseCommand(t.command, workspaceCount: count, context: "command")
            try perform(cmd, workspace: i)
        } else {
            perform(try Settings.parseCommand(t.command, workspaceCount: count, context: "command"))
        }
    }

    /// A workspace by its name, or its number (1 is the first).
    func workspaceIndex(named name: String) -> Int? {
        if let i = ss.workspaces.firstIndex(where: { $0.tag == name }) { return i }
        if let n = Int(name), ss.workspaces.indices.contains(n - 1) { return n - 1 }
        return nil
    }

    /// `--window`: a command for that window, wherever it is; you stay where you are.
    func perform(_ cmd: Command, window w: WindowID) throws {
        func refuse() -> API.TargetError {
            API.TargetError(code: .badOption, message: "\(cmd.configText) doesn't take --window; these do: "
                            + "focus, shift, shift-to-screen, shift-to-next-screen, shift-to-prev-screen, toggle-float, "
                            + "close, swap-master, swap-down, swap-up, taller, shorter")
        }
        syncFocusFromSystem(followHidden: false)
        guard let ws = ss.workspaceIndex(of: w) else { throw API.TargetError(code: .noWindow, message: "there's no window \(w)") }
        switch cmd {
        case .close:
            windows[w]?.close()
            return
        case .shift(let i): ss.shift(w, to: i)
        case .shiftToScreen(let s):
            guard ss.screenWorkspace.indices.contains(s) else { throw API.TargetError(code: .badCommand, message: "there's no display \(s + 1)") }
            ss.shift(w, to: ss.screenWorkspace[s])
        case .shiftToNextScreen: ss.shift(w, to: ss.screenWorkspace[ss.neighbourScreen(+1)])
        case .shiftToPrevScreen: ss.shift(w, to: ss.screenWorkspace[ss.neighbourScreen(-1)])
        case .toggleFloat: ss.toggleFloating(w)
        case .swapMaster: ss.on(workspace: ws, window: w) { $0.swapMaster() }
        case .swapDown: ss.on(workspace: ws, window: w) { $0.swapDown() }
        case .swapUp: ss.on(workspace: ws, window: w) { $0.swapUp() }
        case .taller: ss.on(workspace: ws, window: w) { $0.scaleFocusedWeight(1.25) }
        case .shorter: ss.on(workspace: ws, window: w) { $0.scaleFocusedWeight(0.8) }
        default: throw refuse()
        }
        Log.info("command \(cmd) for window \(w)")
        render()
    }

    /// `--workspace`: a command for that workspace, shown or not; you stay where you are.
    func perform(_ cmd: Command, workspace i: Int) throws {
        let cfg = Config.current
        let op: (inout StackSet) -> Void
        switch cmd {
        case .setLayout(let k): op = { $0.setLayout(k) }
        case .nextLayout: op = { $0.nextLayout(in: cfg.layouts) }
        case .prevLayout: op = { $0.prevLayout(in: cfg.layouts) }
        case .resetSizes: op = { $0.resetSizes(ratio: cfg.ratio) }
        case .incMaster: op = { $0.incMaster(+1) }
        case .decMaster: op = { $0.incMaster(-1) }
        case .shrink: op = { $0.adjustRatio(-cfg.ratioStep) }
        case .expand: op = { $0.adjustRatio(+cfg.ratioStep) }
        case .toggleFullscreen: op = { $0.toggleFullscreen() }
        case .greedyView(let j) where j == i, .view(let j) where j == i:
            perform(cmd)
            return
        default:
            throw API.TargetError(code: .badOption, message: "\(cmd.configText) doesn't take --workspace; these do: "
                                  + "layout, next-layout, prev-layout, reset-sizes, inc-master, dec-master, shrink, expand, toggle-fullscreen")
        }
        syncFocusFromSystem(followHidden: false)
        ss.on(workspace: i, op)
        Log.info("command \(cmd) for workspace \(ss.workspaces[i].tag)")
        render()
    }

    static func json(_ value: Any, pretty: Bool = true) -> String {
        let opts: JSONSerialization.WritingOptions = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: opts) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// A `kachel://` link (see KachelLink): a window manager command, never a
    /// shell command or keystrokes, since any page can link here.
    @discardableResult
    func openLink(_ url: URL) -> (ok: Bool, output: String) {
        do {
            let cmd = try KachelLink.command(from: url, workspaceCount: Config.current.workspaces.count)
            Log.info("link: \(try KachelLink.commandText(from: url))")
            perform(cmd)
            return (true, "")
        } catch {
            Log.info("link refused: \(error)")
            if !headless { NSSound.beep() }
            return (false, "\(error)")
        }
    }

    /// `query <what> [--app <name>] [--workspace <name>]`: JSON, as documented
    /// on the command line page (its keys are a promise: see API).
    func query(_ args: [String]) throws -> String {
        guard let what = args.first else {
            throw API.TargetError(code: .badQuery, message: "query what? workspaces, windows, screens, focused or setup")
        }
        // --app and --workspace narrow it down; an app's name may have spaces.
        var filters: [String: String] = [:]
        var i = 1, key: String?
        while i < args.count {
            if args[i].hasPrefix("--") { key = String(args[i].dropFirst(2)); filters[key!] = "" }
            else if let k = key { filters[k] = filters[k]!.isEmpty ? args[i] : filters[k]! + " " + args[i] }
            else { throw API.TargetError(code: .badQuery, message: "query \(what) takes no \(args[i])") }
            i += 1
        }
        let allowed: Set<String> = what == "windows" ? ["app", "workspace", "floating"] : what == "workspaces" ? ["visible"] : []
        if let bad = filters.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw API.TargetError(code: .badOption, message: allowed.isEmpty
                ? "query \(what) takes no options"
                : "query \(what) takes " + allowed.sorted().map { "--\($0)" }.joined(separator: ", ") + ", not --\(bad)")
        }
        var wsFilter: Int?
        if let name = filters["workspace"] {
            guard let n = workspaceIndex(named: name) else {
                throw API.TargetError(code: .noWorkspace, message: "there's no workspace \(name)")
            }
            wsFilter = n
        }

        func window(_ id: WindowID) -> [String: Any] {
            let w = windows[id]
            var d: [String: Any] = [
                "id": id, "app": w.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.localizedName } ?? "",
                "bundle-id": w?.bundleID ?? "", "title": w?.title ?? "", "pid": w?.pid ?? 0,
                "workspace": ss.workspaceIndex(of: id).map { ss.workspaces[$0].tag } ?? NSNull(),
                "floating": ss.floating.contains(id), "visible": !hidden.contains(id),
                "focused": ss.current.focused == id,
            ]
            if let f = w?.frame { d["frame"] = ["x": f.minX, "y": f.minY, "width": f.width, "height": f.height] }
            return d
        }
        func workspace(_ i: Int) -> [String: Any] {
            let ws = ss.workspaces[i]
            return ["index": i + 1, "name": ws.tag, "layout": ws.effectiveLayout.configName,
                    "screen": ss.screenWorkspace.firstIndex(of: i).map { $0 + 1 } ?? NSNull(),
                    "visible": ss.screenWorkspace.contains(i), "focused": ss.currentWorkspaceIndex == i,
                    "windows": ws.windows, "focused-window": ws.focused ?? NSNull()]
        }
        let value: Any
        switch what {
        case "workspaces":
            value = ss.workspaces.indices.filter { filters["visible"] == nil || ss.screenWorkspace.contains($0) }.map(workspace)
        case "windows":
            let app = filters["app"]?.lowercased()
            value = ss.workspaces.indices.filter { wsFilter == nil || $0 == wsFilter }
                .flatMap { ss.workspaces[$0].windows }
                .filter { filters["floating"] == nil || ss.floating.contains($0) }
                .map(window)
                .filter { d in
                    guard let app, !app.isEmpty else { return true }
                    return (d["app"] as? String)?.lowercased() == app || (d["bundle-id"] as? String)?.lowercased() == app
                }
        case "screens":
            value = screens.enumerated().map { i, s -> [String: Any] in
                ["index": i + 1, "name": s.name, "builtin": s.builtin, "focused": ss.currentScreen == i,
                 "workspace": ss.screenWorkspace.indices.contains(i) ? ss.workspaces[ss.screenWorkspace[i]].tag : NSNull(),
                 "frame": ["x": s.frame.minX, "y": s.frame.minY, "width": s.frame.width, "height": s.frame.height]]
            }
        case "focused":
            value = ["workspace": workspace(ss.currentWorkspaceIndex),
                     "window": ss.current.focused.map(window) ?? NSNull()] as [String: Any]
        case "setup":
            value = ["setup": activeSetup?.name ?? NSNull(), "displays": Setup.displays(of: screenInfos),
                     "setups": Config.current.setups.map(\.name)] as [String: Any]
        default:
            throw API.TargetError(code: .badQuery, message: "query what? workspaces, windows, screens, focused or setup")
        }
        return Self.json(value)
    }
}
