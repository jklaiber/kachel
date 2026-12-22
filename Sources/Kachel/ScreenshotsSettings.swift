import AppKit
import KachelCore
import SwiftUI

/// The website's look at Settings: the window with each of a few panes, drawn
/// by the app's own pane views. The sidebar is drawn here: the real one is a
/// material, which comes out blank offscreen. Writes `<dir>/settings/<pane>.png`.
extension Screenshots {
    static let settingsPanes: [SettingsPane] = [.general, .setups, .bar, .shortcuts, .rules, .scratchpads, .projects, .scripting]

    /// Icons for the apps in the demo projects, the same on every Mac.
    static let projectIcons: [String: NSImage] = [
        "Terminal": appIcon("terminal", .darkGray), "Safari": appIcon("safari", .systemBlue),
        "Mail": appIcon("envelope.fill", .systemBlue), "Calendar": appIcon("calendar", .systemRed),
        "Slack": appIcon("number", .systemPurple), "Music": appIcon("music.note", .systemPink),
        "Visual Studio Code": appIcon("chevron.left.forwardslash.chevron.right", .systemBlue),
        "iTerm": appIcon("apple.terminal", .black), "Google Chrome": appIcon("globe", .systemGreen),
    ]

    @MainActor static func renderSettings(to dir: URL) throws {
        let out = dir.appendingPathComponent("settings")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        RowBackground.plain = true
        let before = Config.current
        defer { Config.use(before) }
        Config.use(try Settings.parse(demoSettings))
        SetupsPane.Now.demo = .init(screens: [ScreenInfo(name: "LG ULTRAWIDE", builtin: false, main: false),
                                              ScreenInfo(name: "DELL U2723QE", builtin: false, main: true)],
                                    active: "Home office")
        defer { SetupsPane.Now.demo = nil }
        AppChip.demoIcons = projectIcons
        defer { AppChip.demoIcons = [:] }
        let m = SettingsModel()
        for pane in settingsPanes {
            m.pane = pane
            let view = SettingsPicture(m: m, pane: pane)
            let size = CGSize(width: SettingsPicture.size.width + 2 * SettingsPicture.margin,
                              height: SettingsPicture.size.height + 2 * SettingsPicture.margin)
            let file = out.appendingPathComponent("\(pane.fileName).png")
            try hosted(AnyView(view), size: size).write(to: file)
            print("wrote \(file.path)")
        }
    }

    /// The defaults, with rules like someone's who uses them.
    static let demoSettings = """
        rules:
          - app: com.apple.mail
            workspace: 3
          - app: com.apple.iCal
            workspace: 3
          - app: com.apple.Music
            workspace: 9
          - app: com.apple.calculator
            float: true
          - app: com.microsoft.teams2
            title-not: ["Microsoft Teams", teams.microsoft.com]
            hide: minimize
        setups:
          - name: Home office
            displays: [LG ULTRAWIDE, DELL U2723QE]
            workspace-layouts: {"1": tall, "3": column, "9": three-column}
            workspace-screens: {"8": DELL U2723QE, "9": LG ULTRAWIDE}
            remember: true
          - name: MacBook
            displays: [builtin]
            workspace-layouts: {"9": full}
        projects:
          work:
            - workspace: "1"
              open: [Terminal, Visual Studio Code]
              layout: tall
            - workspace: "2"
              open: [Safari]
              layout: full
            - workspace: "3"
              open: [Mail, Calendar, Slack]
              layout: column
          on-call:
            - workspace: "7"
              open:
                - run: osascript -e 'tell application "iTerm" to create window with default profile'
                  app: iTerm
            - workspace: "8"
              open:
                - Slack
                - run: open -na "Google Chrome" --args --new-window https://grafana.example.com/d/on-call
                  app: Google Chrome
                - run: shortcuts run "Do Not Disturb on"
        hooks:
          workspace: sketchybar --trigger kachel_workspace
          window-opened: ~/bin/place-window.sh
          config: osascript -e 'display notification "Config reloaded" with title "Kachel"'
        """

    /// Like `hosted(_:)`, at a fixed size (forms scroll, so they have no size of their own).
    @MainActor static func hosted(_ view: AnyView, size: CGSize) throws -> Data {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.frame = NSRect(origin: .zero, size: size)
        let window = ActiveWindow(contentRect: NSRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = dark
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        host.effectiveAppearance.performAsCurrentDrawingAppearance { host.cacheDisplay(in: host.bounds, to: rep) }
        window.contentView = nil
        return rep.representation(using: .png, properties: [:])!
    }
}

extension SettingsPane {
    /// For file names and the website: "app-rules", "focus-border".
    var fileName: String { rawValue.lowercased().replacingOccurrences(of: " ", with: "-") }
}

/// The settings window as it looks on screen, with `pane` chosen.
private struct SettingsPicture: View {
    static let size = CGSize(width: 1000, height: 740)
    /// Room around the window for its shadow.
    static let margin: CGFloat = 24
    @ObservedObject var m: SettingsModel
    var pane: SettingsPane

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                HStack(spacing: 18) {
                    Text(pane.rawValue).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    ForEach(["arrow.uturn.backward", "arrow.uturn.forward", "doc.text"], id: \.self) {
                        Image(systemName: $0).font(.system(size: 14)).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 52)
                content
                    .formStyle(.grouped)
                    .toggleStyle(PictureSwitch())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(Self.margin)
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: GeneralPane(m: m)
        case .bar: BarPane(m: m)
        case .border: BorderPane(m: m)
        case .trackpad: TrackpadPane(m: m)
        case .shortcuts: ShortcutsPane(m: m)
        case .rules: RulesPane(m: m, open: [4])
        case .scratchpads: ScratchpadsPane(m: m)
        case .projects: ProjectsPane(m: m)
        case .setups: SetupsPane(m: m)
        case .scripting: ScriptingPane(m: m)
        case .about: AboutPane(m: m)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                         Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) }
            }
            .padding(.leading, 10)
            .frame(height: 52)
            ForEach(SettingsPane.allCases) { p in
                HStack(spacing: 8) {
                    Image(systemName: p.icon)
                        .font(.system(size: 13))
                        .foregroundStyle(p == pane ? Color.white : Color.accentColor)
                        .frame(width: 20)
                    Text(p.rawValue).font(.system(size: 13))
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(p == pane ? Color.accentColor : .clear))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(width: 210)
        .background(Color.white.opacity(0.06))
        .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.4)).frame(width: 1) }
    }
}


/// Controls in a window that isn't the key one are drawn grey (switches lose
/// their blue): the picture is of the window you're using.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// A switch as macOS draws it: the real one's blue fill is a layer that
/// offscreen pictures leave out. The label is laid out by the form, as usual.
private struct PictureSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            Capsule()
                .fill(configuration.isOn ? Color.accentColor : Color.white.opacity(0.16))
                .frame(width: 32, height: 19)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 17, height: 17).padding(1)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                }
        } label: {
            configuration.label
        }
    }
}
