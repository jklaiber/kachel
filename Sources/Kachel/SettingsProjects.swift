import AppKit
import KachelCore
import SwiftUI

/// Projects: sets of apps on chosen workspaces, opened with one command
/// (`project work`, `kachel up work`).
struct ProjectsPane: View {
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                Button { newProject() } label: { Label("New Project", systemImage: "plus") }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("A project opens a set of apps on chosen workspaces with one key or command, like your work setup after a restart. What isn't running starts, what is moves to its workspace, and the layouts are set. The windows line up in the order of the list: the first is the master. You stay where you are.")
                        .foregroundStyle(.secondary)
                    Link("Projects", destination: URL(string: "https://kachel.app/workspaces/#projects")!)
                }
                .font(.caption)
            }
            ForEach(m.s.projects, id: \.name) { p in
                ProjectEditor(m: m, project: p)
            }
        }
    }

    private func newProject() {
        let names = Set(m.s.projects.map { $0.name.lowercased() })
        let name = (1...).lazy.map { $0 == 1 ? "work" : "project\($0)" }.first { !names.contains($0) }!
        // Starts as what you have open now: change what you like from there.
        let places = ProjectsPane.placesNow?() ?? WindowManager.shared.projectPlacesNow()
        m.edit { KSettings.setProjects($0, m.s.projects + [Project(name: name, places: places)]) }
    }

    /// The website's picture: no windows of yours (Screenshots).
    static var placesNow: (() -> [Project.Place])?
}

/// One project: its name, its key, and its workspaces with their apps and layout.
struct ProjectEditor: View {
    @ObservedObject var m: SettingsModel
    var project: Project
    @State private var name = ""
    @State private var confirmDelete = false

    var body: some View {
        Section {
            FieldRow("Name", text: $name) { rename() }
            HStack {
                Text("Shortcut")
                Spacer()
                KeyRecorder(chord: key) { chord in m.assign(chord, command: "project \(project.name)", replacing: key) }
                    .frame(width: 130)
            }
            ForEach(Array(project.places.enumerated()), id: \.offset) { i, place in
                PlaceRow(m: m, place: place, workspaces: m.s.workspaces, layouts: m.s.layouts,
                         taken: Set(project.places.map(\.workspace)).subtracting([place.workspace])) { change in
                    save { if $0.places.indices.contains(i) { change(&$0.places[i]) } }
                } remove: {
                    save { if $0.places.indices.contains(i) { $0.places.remove(at: i) } }
                }
            }
            HStack {
                Button { addWorkspace() } label: { Label("Add Workspace", systemImage: "plus") }
                    .disabled(project.places.count >= m.s.workspaces.count)
                Button("Take from Now") {
                    let now = WindowManager.shared.projectPlacesNow()
                    save { $0.places = Project.places(now: now, keepingCommandsOf: $0.places) }
                }
                .help("Every workspace with windows now, its apps and its layout. Commands stay.")
                Spacer()
                Button("Open Now") { WindowManager.shared.perform(.project(project.name)) }
                    .disabled(project.places.isEmpty)
                Button("Delete Project", role: .destructive) { confirmDelete = true }
            }
            .confirmationDialog("Delete “\(project.name)”?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { m.edit { KSettings.setProjects($0, m.s.projects.filter { $0.name != project.name }) } }
            } message: { Text("Its apps stay open. ⌘Z brings it back.") }
        } header: {
            HStack(spacing: 6) {
                Text(project.name)
                Text("kachel up \(project.name)").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .onAppear { name = project.name }
        .onChange(of: project.name) { _, n in name = n }
    }

    private var key: KeyChord? { m.s.keys.first { $0.value == .project(project.name) }?.key }

    private func save(_ change: (inout Project) -> Void) {
        var list = m.s.projects
        guard let i = list.firstIndex(where: { $0.name == project.name }) else { return }
        change(&list[i])
        m.edit { KSettings.setProjects($0, list) }
    }

    private func addWorkspace() {
        let used = Set(project.places.compactMap { m.s.workspaceIndex(named: $0.workspace) })
        guard let free = m.s.workspaces.indices.first(where: { !used.contains($0) }) else { return }
        save { $0.places.append(.init(workspace: m.s.workspaces[free], open: [])) }
    }

    private func rename() {
        let old = project.name, s = m.s
        guard let new = Self.validName(name, renaming: old, in: s) else { name = old; return }
        m.edit { Self.rename(old, to: new, in: $0, settings: s) }
    }

    /// The name to rename to, or nil if it can't be: empty, with a space
    /// (`kachel up` takes one word), unchanged, or another project's.
    static func validName(_ typed: String, renaming old: String, in s: KSettings) -> String? {
        let new = typed.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, !new.contains(" "), new != old else { return nil }
        let others = s.projects.filter { $0.name != old }.map { $0.name.lowercased() }
        return others.contains(new.lowercased()) ? nil : new
    }

    /// Renaming also updates the keys that open it.
    static func rename(_ old: String, to new: String, in text: String, settings s: KSettings) -> String {
        var list = s.projects
        guard let i = list.firstIndex(where: { $0.name == old }) else { return text }
        list[i].name = new
        var t = KSettings.setProjects(text, list)
        for (chord, cmd) in s.keys where cmd == .project(old) {
            t = KSettings.setKey(t, chord: chord, chordText: chordText(chord, mod: s.mod), command: "project \(new)", mod: s.mod)
        }
        return t
    }
}

/// A workspace in a project: which, its apps, and its layout.
struct PlaceRow: View {
    @ObservedObject var m: SettingsModel
    var place: Project.Place
    var workspaces: [String]
    var layouts: [LayoutKind]
    var taken: Set<String>
    var change: ((inout Project.Place) -> Void) -> Void
    var remove: () -> Void
    @State private var typed = ""

    /// The first entry with a window: it gets the big spot.
    static func master(_ items: [Project.Item]) -> Int? {
        items.firstIndex { if case .run(let r) = $0 { return r.app != nil }; return true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Workspace").fontWeight(.medium)
                Picker("Workspace", selection: Binding(get: { place.workspace }, set: { v in change { $0.workspace = v } })) {
                    ForEach(workspaces, id: \.self) { w in Text(w).tag(w).disabled(taken.contains(w)) }
                    if !workspaces.contains(place.workspace) { Text(place.workspace).tag(place.workspace) }
                }
                .labelsHidden().filledMenu()
                Text("Layout").padding(.leading, 12)
                Picker("Layout", selection: Binding(get: { place.layout?.configName ?? "" },
                                                    set: { v in change { $0.layout = LayoutKind(configName: v) } })) {
                    Text("As it is").tag("")
                    ForEach(layouts, id: \.self) { Text($0.rawValue).tag($0.configName) }
                }
                .labelsHidden().filledMenu()
                Spacer()
                RemoveButton("Take this workspace out of the project") { remove() }
            }
            ForEach(Array(place.items.enumerated()), id: \.offset) { i, item in
                Divider()
                let last = place.items.count - 1, isMaster = i == Self.master(place.items)
                switch item {
                case .app(let app):
                    HStack(spacing: 8) {
                        EntryNumber(i)
                        AppIcon(app: app)
                        Text(AppChip.name(app)).lineLimit(1)
                        if isMaster { MasterTag() }
                        Spacer()
                        EntryButtons(name: AppChip.name(app), index: i, last: last) { step in change { $0.move(i, by: step) } } remove: { removeItem(i) }
                    }
                case .run(let r):
                    CommandRow(run: r, apps: commandApps, index: i, last: last, isMaster: isMaster) { new in
                        change { if $0.items.indices.contains(i) { $0.items[i] = .run(new) } }
                    } move: { step in
                        change { $0.move(i, by: step) }
                    } remove: { removeItem(i) }
                }
            }
            Divider()
            HStack(spacing: 8) {
                Menu {
                    ForEach(runningApps, id: \.self) { a in
                        Button(a.name) { add(a.id) }
                    }
                } label: { Label("Add App", systemImage: "plus") }
                .filledMenu()
                BoxedField(title: "Add an app by name", text: $typed, prompt: "or type a name, then Return", onlyOnReturn: true) { add(typed); typed = "" }
                    .frame(width: 200)
                Spacer()
                Menu {
                    ForEach(Project.Run.recipes, id: \.name) { r in
                        Button(r.name) { change { $0.items.append(.run(r.run)) } }
                    }
                } label: { Label("Add Command", systemImage: "terminal") }
                .filledMenu()
                .help("A shell command of your own, like a browser window with a page: pick one to start from and edit it")
            }
        }
        .padding(.vertical, 4)
    }

    private func removeItem(_ i: Int) {
        change { if $0.items.indices.contains(i) { $0.items.remove(at: i) } }
    }

    private func add(_ app: String) {
        let a = app.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !place.open.contains(where: { $0.lowercased() == a.lowercased() }) else { return }
        change { $0.items.append(.app(a)) }
    }

    /// Whose window a command can open: any running app, also one in the list.
    private var commandApps: [String] { allRunning.map(\.name) }

    private var runningApps: [RunningApp] {
        allRunning.filter { a in !place.open.contains { Project.same($0, bundleID: a.id, appName: a.name) } }
    }

    private var allRunning: [RunningApp] {
        if let demo = AppChip.demoRunning { return demo }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { RunningApp(id: $0.bundleIdentifier!, name: $0.localizedName ?? $0.bundleIdentifier!) }
            .sorted { $0.name < $1.name }
    }

    typealias RunningApp = PlaceRowApp
}

struct PlaceRowApp: Hashable { var id: String; var name: String }

/// A command of a project: what it runs, and whose window it opens.
private struct CommandRow: View {
    var run: Project.Run
    var apps: [String]
    var index: Int
    var last: Int
    var isMaster: Bool
    var save: (Project.Run) -> Void
    var move: (Int) -> Void
    var remove: () -> Void
    @State private var command = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                EntryNumber(index)
                Image(systemName: "terminal").foregroundStyle(.secondary).frame(width: 18)
                Text("Command opens")
                Menu(run.app.map { "a window of \(AppChip.name($0))" } ?? "no window") {
                    Button("No Window: Just Run It") { save(.init(typed, app: nil)) }
                    Divider()
                    ForEach(apps, id: \.self) { a in Button(a) { save(.init(typed, app: a)) } }
                }
                .filledMenu()
                .help("The app whose new window this opens: that window goes on this workspace")
                if isMaster { MasterTag() }
                Spacer()
                // What you typed but haven't left yet moves along.
                EntryButtons(name: "this command", index: index, last: last) { step in commit(); move(step) } remove: { remove() }
            }
            BoxedField(title: "Command", text: $command, prompt: #"open -na "Google Chrome" --args --new-window https://…"#, command: true) { commit() }
                .padding(.leading, 22)
        }
        .onAppear { command = run.command }
        .onChange(of: run.command) { _, c in command = c }
    }

    /// What's in the field, or the saved command while it's empty.
    private var typed: String { command.isEmpty ? run.command : command }

    private func commit() {
        if command != run.command, !command.isEmpty { save(.init(command, app: run.app)) }
    }
}

/// An entry's place in the list, which is its window's place on the workspace.
private struct EntryNumber: View {
    var index: Int
    init(_ index: Int) { self.index = index }
    var body: some View {
        Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 14, alignment: .trailing)
    }
}

/// Up, down and out of the list.
private struct EntryButtons: View {
    var name: String
    var index: Int
    var last: Int
    var move: (Int) -> Void
    var remove: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            MoveButtons(name: name, index: index, last: last, first: "the first is the master", move: move)
            Button { remove() } label: { Image(systemName: "xmark.circle.fill") }
                .help("Take \(name) out").accessibilityLabel("Take \(name) out")
        }
        .buttonStyle(.borderless).foregroundStyle(.secondary)
    }
}

/// Which entry's window gets the big spot.
private struct MasterTag: View {
    var body: some View {
        Text("Master").font(.caption.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.2))).foregroundStyle(Color.accentColor)
            .help("The first window in the list is the master: the big one, on the left in Tall")
    }
}

/// How an app of a project is shown: its icon and name.
enum AppChip {
    /// The website's pictures: icons that look the same on every Mac.
    static var demoIcons: [String: NSImage] = [:]
    static var demoRunning: [PlaceRowApp]?

    static func icon(_ app: String) -> NSImage? {
        if let i = demoIcons[app] { return i }
        return WindowManager.appURL(app).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// "com.apple.Safari" → "Safari"; names stay as they are.
    static func name(_ app: String) -> String {
        guard app.contains("."), !app.contains(" "), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return app }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

extension WindowManager {
    /// What you have open now, as a project: every workspace with windows,
    /// the apps on it (by bundle ID), and its layout.
    func projectPlacesNow() -> [Project.Place] {
        var out: [Project.Place] = []
        var seen = Set<String>()
        for (i, ws) in ss.workspaces.enumerated() where i < Config.current.workspaces.count {
            var apps: [String] = []
            for id in ws.windows where !scratchParked.contains(id) && !scratchWindow.values.contains(id) {
                guard let app = windows[id]?.bundleID, !apps.contains(app), seen.insert(app).inserted else { continue }
                apps.append(app)
            }
            guard !apps.isEmpty else { continue }
            out.append(.init(workspace: Config.current.workspaces[i], open: apps, layout: ws.layout))
        }
        return out
    }
}
