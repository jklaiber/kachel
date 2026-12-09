import Foundation
import KachelCore

/// How you left a setup with `remember: true`: each workspace's layout and
/// which workspace each display showed. No window IDs, so it stays good
/// after a restart.
struct SetupMemory: Codable, Equatable {
    /// The setup's definition then (`Setup.definition`): change the setup,
    /// and its definition applies again.
    var definition: String
    /// Workspace number (from 1) → layout, as in the config.
    var layouts: [String: String]
    /// Display (`displayKeys`) → workspace index.
    var shown: [String: Int]
}

extension WindowManager {
    /// Leaving `setup`: if it remembers, keep how it is now. `old` are the
    /// displays it had (the workspaces haven't moved to the new ones yet).
    func rememberSetup(_ setup: Setup?, shownOn old: [Screen]) {
        guard let setup, setup.remember else { return }
        var layouts: [String: String] = [:]
        for (i, ws) in ss.workspaces.enumerated() { layouts[String(i + 1)] = ws.effectiveLayout.configName }
        var shown: [String: Int] = [:]
        for (key, ws) in zip(Self.displayKeys(old), ss.screenWorkspace) { shown[key] = ws }
        setupMemory[setup.name] = SetupMemory(definition: setup.definition, layouts: layouts, shown: shown)
        Log.info("setup \(setup.name): remembering how you left it: "
                 + shown.sorted { $0.key < $1.key }.map { "\($0.key) shows \(ss.workspaces[$0.value].tag)" }.joined(separator: ", "))
        scheduleSave()
    }

    /// Coming into a setup that remembers, and was left before (and not
    /// changed since): how it was left.
    func rememberedArrangement() -> SetupMemory? {
        guard let setup = activeSetup, setup.remember, let m = setupMemory[setup.name] else { return nil }
        guard m.definition == setup.definition else {
            Log.info("setup \(setup.name) changed since you left it: its own layouts and pins apply")
            setupMemory[setup.name] = nil
            return nil
        }
        Log.info("setup \(setup.name): back the way you left it")
        return m
    }

    /// The layouts of how a setup was left (those still in `layouts:`).
    func restoreLayouts(_ m: SetupMemory) {
        let allowed = Config.current.layouts
        for (key, name) in m.layouts {
            guard let n = Int(key), ss.workspaces.indices.contains(n - 1),
                  let kind = LayoutKind(configName: name), allowed.contains(kind) else { continue }
            ss.setLayout(kind, workspace: n - 1)
        }
    }
}
