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
                    Text("A project opens a set of apps on chosen workspaces with one key or command, like your work setup after a restart. What isn't running starts, what is moves to its workspace, and the layouts are set. You stay where you are.")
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
            TextField("Name", text: $name).commitOnLeave { rename() }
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
private struct PlaceRow: View {
    @ObservedObject var m: SettingsModel
    var place: Project.Place
    var workspaces: [String]
    var layouts: [LayoutKind]
    var taken: Set<String>
    var change: ((inout Project.Place) -> Void) -> Void
    var remove: () -> Void
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Workspace", selection: Binding(get: { place.workspace }, set: { v in change { $0.workspace = v } })) {
                    ForEach(workspaces, id: \.self) { w in Text(w).tag(w).disabled(taken.contains(w)) }
                    if !workspaces.contains(place.workspace) { Text(place.workspace).tag(place.workspace) }
                }
                .frame(width: 160)
                Picker("Layout", selection: Binding(get: { place.layout?.configName ?? "" },
                                                    set: { v in change { $0.layout = LayoutKind(configName: v) } })) {
                    Text("As it is").tag("")
                    ForEach(layouts, id: \.self) { Text($0.rawValue).tag($0.configName) }
                }
                .frame(width: 200)
                Spacer()
                Menu {
                    ForEach(Project.Run.recipes, id: \.name) { r in
                        Button(r.name) { change { $0.run.append(r.run) } }
                    }
                } label: { Label("Add Command", systemImage: "terminal") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("A shell command of your own, like a browser window with a page: pick one to start from and edit it")
                Button(role: .destructive) { remove() } label: { Label("Remove", systemImage: "minus.circle") }
                    .buttonStyle(.borderless).labelStyle(.iconOnly).help("Take this workspace out of the project")
            }
            HStack(spacing: 6) {
                ForEach(place.open, id: \.self) { app in
                    AppChip(app: app) { change { $0.open.removeAll { $0 == app } } }
                }
                Menu {
                    ForEach(runningApps, id: \.self) { a in
                        Button(a.name) { add(a.id) }
                    }
                } label: { Label("Add App", systemImage: "plus") }
                .menuStyle(.borderlessButton).fixedSize()
                TextField("", text: $typed, prompt: Text("or type a name"))
                    .frame(maxWidth: 140)
                    .onSubmit { add(typed); typed = "" }
            }
            ForEach(Array(place.run.enumerated()), id: \.offset) { i, r in
                CommandRow(run: r, apps: runningApps.map(\.name)) { new in
                    change { if $0.run.indices.contains(i) { $0.run[i] = new } }
                } remove: {
                    change { if $0.run.indices.contains(i) { $0.run.remove(at: i) } }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func add(_ app: String) {
        let a = app.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !place.open.contains(where: { $0.lowercased() == a.lowercased() }) else { return }
        change { $0.open.append(a) }
    }

    private var runningApps: [RunningApp] {
        if let demo = AppChip.demoRunning { return demo }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { RunningApp(id: $0.bundleIdentifier!, name: $0.localizedName ?? $0.bundleIdentifier!) }
            .filter { a in !place.open.contains { Project.same($0, bundleID: a.id, appName: a.name) } }
            .sorted { $0.name < $1.name }
    }

    typealias RunningApp = PlaceRowApp
}

struct PlaceRowApp: Hashable { var id: String; var name: String }

/// A command of a project: what it runs, and whose window it opens.
private struct CommandRow: View {
    var run: Project.Run
    var apps: [String]
    var save: (Project.Run) -> Void
    var remove: () -> Void
    @State private var command = ""

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "terminal").foregroundStyle(.secondary)
            TextField("Command", text: $command, prompt: Text(#"open -na "Google Chrome" --args --new-window https://…"#))
                .labelsHidden()
                .font(.system(.callout, design: .monospaced))
                .commitOnLeave { if command != run.command, !command.isEmpty { save(.init(command, app: run.app)) } }
            Menu {
                Button("No window: just run it") { save(.init(run.command, app: nil)) }
                Divider()
                ForEach(apps, id: \.self) { a in Button(a) { save(.init(run.command, app: a)) } }
            } label: {
                Text(run.app.map { "window of \(AppChip.name($0))" } ?? "no window")
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help("The app whose new window this opens: that window goes on this workspace")
            Button(role: .destructive) { remove() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove this command")
        }
        .onAppear { command = run.command }
        .onChange(of: run.command) { _, c in command = c }
    }
}

/// An app in a project: its icon and name, and a way to take it out.
struct AppChip: View {
    var app: String
    var remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let icon = Self.icon(app) { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
            Text(Self.name(app)).lineLimit(1)
            Button { remove() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Take \(Self.name(app)) out")
        }
        .padding(.leading, 6).padding(.trailing, 4).padding(.vertical, 3)
        .background(Capsule().fill(Color.secondary.opacity(0.15)))
    }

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
