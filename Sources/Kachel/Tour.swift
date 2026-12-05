import AppKit
import KachelCore
import SwiftUI

/// The tour: a card in the corner that asks you to try one thing at a time
/// with your own keys, and moves on when Kachel sees you do it. It runs on
/// an empty workspace, so your other windows stay where they are.
///
/// From Kachel's menu, the welcome window, the `tour` command or
/// kachel://tour.
final class Tour: ObservableObject {
    /// What happened, besides what the state shows.
    enum Event: Equatable { case command(Command), overview, barClick, barDrop }

    enum Step: Int, CaseIterable {
        case windows, focus, master, layout, workspaces, send, search, overview, bar, pause, finish
    }

    /// What a step's card says.
    struct Card: Equatable {
        var title: String
        var text: String
        /// Key combinations to press, as glyphs ("⌥J"); empty when there's no key.
        var keys: [String] = []
        /// Page of the docs, e.g. "workspaces/".
        var docs: String? = nil
    }

    private unowned let wm: WindowManager
    @Published private(set) var isRunning = false
    @Published private(set) var step = Step.windows
    /// You did what the step asked: it shows a check, then the next one comes.
    @Published private(set) var stepDone = false
    /// The workspace the tour runs on, and the one you were on before.
    private(set) var home = 0
    private(set) var startedFrom = 0
    private var leftHome = false
    private var sawPaused = false
    /// The card's window (not in tests).
    var onStart: (() -> Void)?
    var onEnd: (() -> Void)?

    init(wm: WindowManager) { self.wm = wm }

    // MARK: running

    func start() {
        guard wm.managing else { return }
        let ss = wm.ss
        startedFrom = ss.currentWorkspaceIndex
        // An empty workspace nobody looks at; the current one if it's empty
        // or there's no other.
        if ss.current.windows.isEmpty {
            home = startedFrom
        } else if let i = ss.workspaces.indices.first(where: { ss.workspaces[$0].windows.isEmpty && !ss.isVisible(workspace: $0) }) {
            home = i
        } else {
            home = startedFrom
        }
        Log.info("tour: started on workspace \(ss.workspaces[home].tag)")
        isRunning = true
        if home != startedFrom { wm.greedyView(home) }
        onStart?()
        go(.windows)
    }

    func next() {
        guard isRunning else { return }
        if let s = Step(rawValue: step.rawValue + 1) { go(s) } else { end() }
    }

    func back() {
        guard isRunning, let s = Step(rawValue: step.rawValue - 1) else { return }
        go(s)
    }

    func end() {
        guard isRunning else { return }
        Log.info("tour: ended at \(step)")
        isRunning = false
        onEnd?()
    }

    /// Finish, and show the workspace you were on before the tour.
    func endAndGoBack() {
        let back = startedFrom
        end()
        if back != wm.ss.currentWorkspaceIndex, wm.ss.workspaces.indices.contains(back) { wm.greedyView(back) }
    }

    private func go(_ s: Step) {
        step = s
        stepDone = false
        leftHome = false
        sawPaused = wm.tilingPaused
        let c = card
        wm.announce("\(c.title). \(c.text)")
        check()
    }

    private func complete() {
        guard !stepDone else { return }
        stepDone = true
        Haptics.tap(.levelChange)
        let s = step
        wm.clock.after(0.9) { [weak self] in
            guard let self, self.isRunning, self.step == s, self.stepDone else { return }
            self.next()
        }
    }

    // MARK: what finishes a step

    /// A command, a click in the bar, the overview: does it do what the step asks?
    func saw(_ e: Event) {
        guard isRunning, !stepDone, Self.finishes(step, e) else { return }
        complete()
    }

    static func finishes(_ step: Step, _ e: Event) -> Bool {
        switch (step, e) {
        case (.focus, .command(let c)):
            switch c { case .focusDown, .focusUp, .focusMaster, .focusDirection: return true; default: return false }
        case (.master, .command(let c)):
            switch c { case .swapMaster, .swapDown, .swapUp, .swapDirection: return true; default: return false }
        case (.layout, .command(let c)):
            switch c { case .nextLayout, .prevLayout, .setLayout: return true; default: return false }
        case (.send, .command(let c)):
            switch c {
            case .shift, .shiftNext, .shiftPrev, .shiftToScreen, .shiftToNextScreen, .shiftToPrevScreen: return true
            default: return false
            }
        case (.send, .barDrop), (.bar, .barDrop), (.bar, .barClick): return true
        case (.search, .command(.windowSearch)): return true
        case (.overview, .overview), (.overview, .command(.shortcuts)): return true
        default: return false
        }
    }

    /// After every change: steps that are about where things are now.
    func check() {
        guard isRunning, !stepDone else { return }
        let ss = wm.ss
        switch step {
        case .windows:
            if ss.workspaces.indices.contains(home), wm.tiledWindows(ss.workspaces[home]).count >= 2 { complete() }
        case .workspaces:
            if ss.currentWorkspaceIndex != home { leftHome = true } else if leftHome { complete() }
        case .pause:
            if wm.tilingPaused { sawPaused = true } else if sawPaused { complete() }
        default:
            break
        }
    }

    // MARK: what the cards say

    var stepNumber: Int { step.rawValue + 1 }
    /// The workspace you were on before, if the tour moved you away from it.
    var startedFromTag: String? {
        guard home != startedFrom, wm.ss.workspaces.indices.contains(startedFrom) else { return nil }
        return wm.ss.workspaces[startedFrom].tag
    }
    static var stepCount: Int { Step.allCases.count }

    var card: Card {
        let cfg = Config.current
        let ss = wm.ss
        let tag = ss.workspaces.indices.contains(home) ? ss.workspaces[home].tag : "1"
        // Another workspace for the examples: where you came from, or the first other one.
        let other = startedFrom != home ? startedFrom : (home == 0 ? 1 : 0)
        let otherTag = ss.workspaces.indices.contains(other) ? ss.workspaces[other].tag : "2"
        switch step {
        case .windows:
            return Card(title: "Open a few windows",
                        text: home != startedFrom
                            ? "The tour uses workspace \(tag), which was empty: your other windows stay where they are. Open two or three windows here, e.g. new Finder windows with ⌘N. Kachel tiles them side by side."
                            : "Open two or three windows on this workspace, e.g. new Finder windows with ⌘N. Kachel tiles them side by side.",
                        docs: "getting-started/")
        case .focus:
            return Card(title: "Move between windows",
                        text: "Focus goes to the next or the previous window. The frame shows which one has it.",
                        keys: Self.keys(for: [.focusDown, .focusUp], in: cfg), docs: "keys/")
        case .master:
            return Card(title: "Into the big spot",
                        text: "The biggest window is the master. This swaps the focused window into its place.",
                        keys: Self.keys(for: [.swapMaster], in: cfg), docs: "layouts/")
        case .layout:
            return Card(title: "Change the layout",
                        text: "Each press goes to the next layout. The bar shows which one is on.",
                        keys: Self.keys(for: [.nextLayout], in: cfg), docs: "layouts/")
        case .workspaces:
            return Card(title: "Other workspaces",
                        text: "Every workspace has its own windows. Go to workspace \(otherTag), then come back to \(tag).",
                        keys: Self.keys(for: [.greedyView(other), .greedyView(home)], in: cfg), docs: "workspaces/")
        case .send:
            return Card(title: "Send a window away",
                        text: "This moves the focused window to workspace \(otherTag), where it waits for you. Dragging a window onto a workspace in the bar does the same.",
                        keys: Self.keys(for: [.shift(other)], in: cfg), docs: "workspaces/")
        case .search:
            return Card(title: "Find any window",
                        text: "Type part of an app's name or a window's title, then press Return to go there. Escape closes it.",
                        keys: Self.keys(for: [.windowSearch], in: cfg), docs: "window-search-and-rules/")
        case .overview:
            let mod = ShortcutList.glyphs(cfg.mod)
            return cfg.shortcutOverview > 0
                ? Card(title: "Every shortcut",
                       text: "Hold \(mod) on its own for a moment: every shortcut shows up. Let go to close it.",
                       keys: [mod], docs: "keys/")
                : Card(title: "Every shortcut",
                       text: "This shows every shortcut. Press any key to close it.",
                       keys: Self.keys(for: [.shortcuts], in: cfg), docs: "keys/")
        case .bar:
            return Card(title: "The bar",
                        text: "Click a workspace in the bar to show it, or drag a window by its title bar onto one. Right-click the bar for Kachel's menu.",
                        docs: "bar/")
        case .pause:
            return Card(title: "Pause tiling",
                        text: "To arrange windows by hand: Pause Tiling in Kachel's menu (right-click the bar). Windows stay where they are. Then switch it back on.",
                        keys: Self.keys(for: [.toggleTiling], in: cfg), docs: "keys/")
        case .finish:
            return Card(title: "You're all set",
                        text: "Everything else is in Settings and the docs. Kachel's menu has this tour whenever you want it again.",
                        docs: "")
        }
    }

    /// The keys bound to these commands, in this order, as glyphs; a command
    /// without a key is left out.
    static func keys(for commands: [Command], in cfg: KSettings) -> [String] {
        commands.compactMap { c in
            cfg.keys.filter { $0.value == c }.map { ShortcutList.glyphs($0.key) }.sorted { ($0.count, $0) < ($1.count, $1) }.first
        }
    }
}

// MARK: - the card

/// The tour's card: glass, in the bottom-right corner of the display you're
/// on, above the windows but never taking focus from them.
final class TourPanel {
    private let panel: NSPanel

    init(tour: Tour) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 220),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let (root, content) = Glass.make(cornerRadius: 20)
        let host = NSHostingView(rootView: TourView(tour: tour))
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        panel.contentView = root
        host.frame = content.bounds
    }

    /// `area`: the visible frame (Cocoa coordinates) of the display you're on.
    func show(in area: NSRect) {
        let size = NSSize(width: 380, height: 220)
        panel.setFrame(NSRect(x: area.maxX - size.width - 20, y: area.minY + 20, width: size.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

struct TourView: View {
    @ObservedObject var tour: Tour

    var body: some View {
        let card = tour.card
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Kachel tour · \(tour.stepNumber) of \(Tour.stepCount)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { tour.end() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("End the tour")
                    .accessibilityLabel("End the tour")
            }
            HStack(spacing: 8) {
                Text(card.title).font(.title3.bold())
                if tour.stepDone {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .accessibilityLabel("Done")
                }
            }
            Text(card.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            if !card.keys.isEmpty {
                HStack(spacing: 6) {
                    ForEach(card.keys, id: \.self) { k in
                        Text(k).font(.system(.callout, design: .rounded).weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Keys: " + card.keys.joined(separator: ", "))
            }
            Spacer(minLength: 0)
            HStack {
                if let docs = card.docs {
                    Link(tour.step == .finish ? "Open the docs" : "Learn more",
                         destination: URL(string: "https://jklaiber.github.io/kachel/" + docs)!)
                        .font(.callout)
                }
                Spacer()
                if tour.step != .windows { Button("Back") { tour.back() } }
                if tour.step == .finish {
                    if let tag = tour.startedFromTag {
                        Button("Back to \(tag)") { tour.endAndGoBack() }
                    }
                    Button("Done") { tour.end() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(tour.stepDone ? "Next" : "Skip") { tour.next() }
                }
            }
        }
        .padding(18)
        .frame(width: 380, height: 220, alignment: .topLeading)
    }
}
