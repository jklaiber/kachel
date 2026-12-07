import AppKit
import KachelCore
import SwiftUI

/// The website's widget tour: the bar with every built-in widget, and what a
/// click on each opens, drawn by the app's own views with made-up content.
/// Writes `<dir>/widgets/*.png` and `widgets.json` (where each widget sits).
extension Screenshots {
    static let widgetOrder: [BarWidget] = [.cpu, .memory, .network, .disk, .keyboard, .microphone, .sound, .keepAwake,
                                           .battery, .date, .clock]

    static func renderWidgets(to dir: URL) throws {
        let out = dir.appendingPathComponent("widgets")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        // The bar, on a transparent strip.
        let size = NSSize(width: 1200, height: 40)
        var rects: [(BarWidget, CGRect)] = []
        let data = png(size) {
            dark.performAsCurrentDrawingAppearance {
                // No wallpaper: the page draws it, so the bar sits on the same one.
                var s = BarSettings()
                s.height = 34
                s.fontSize = 14
                s.right = widgetOrder
                let v = Bar.demoView(width: size.width, height: 34, settings: s, content: demoContent(), now: demoNow,
                                     cpu: 0.23, memory: 10_100_000_000, down: 1_240_000, up: 84_000,
                                     keyboard: [.init(id: "com.apple.keylayout.SwissGerman", name: "Swiss German"),
                                                .init(id: "com.apple.keylayout.US", name: "U.S.")],
                                     micInUse: true)
                v.appearance = dark
                place(v, at: NSPoint(x: 0, y: 3))
                rects = Bar.demoWidgetRects(v)
            }
        }
        try data.write(to: out.appendingPathComponent("bar.png"))

        var entries: [[String: Any]] = []
        for (w, r) in rects {
            let file = "\(w.rawValue).png"
            if let view = picture(for: w) {
                try MainActor.assumeIsolated { try hosted(view).write(to: out.appendingPathComponent(file)) }
            }
            entries.append(["widget": w.rawValue, "x": r.minX / size.width, "width": r.width / size.width,
                            "image": picture(for: w) == nil ? NSNull() : file as Any])
        }
        let json = try JSONSerialization.data(withJSONObject: entries, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: out.appendingPathComponent("widgets.json"))
        print("wrote \(out.path) (\(rects.count) widgets)")
    }

    /// What a click on `w` shows; nil when it only does something (the microphone mutes).
    static func picture(for w: BarWidget) -> AnyView? {
        switch w {
        case .keyboard:
            return AnyView(MenuPicture(items: [.check("Swiss German", false), .check("U.S.", true), .separator,
                                               .plain("Open Keyboard Settings…")]))
        case .keepAwake:
            return AnyView(MenuPicture(items: [.header("Keep Awake"), .indented("For 15 Minutes"), .indented("For 1 Hour"),
                                               .indented("For 2 Hours"), .indented("For 5 Hours"),
                                               .indented("Until I Turn It Off")]))
        case .microphone:
            return nil
        default:
            return AnyView(DetailsView(model: demoModel(w), close: {}, plain: true))
        }
    }

    static func demoModel(_ w: BarWidget) -> DetailsModel {
        let m = DetailsModel()
        m.widget = w
        func wave(_ base: Double, _ amp: Double, _ k: Double) -> [Double] {
            (0..<Stats.historyLength).map { i in max(0, base + amp * sin(Double(i) / k) + amp * 0.4 * sin(Double(i) / (k / 3.1))) }
        }
        var pid: pid_t = 400
        func app(_ name: String, _ bundle: String, cpu: Double, mem: UInt64) -> ProcessSampler.Item {
            pid += 1
            return ProcessSampler.Item(pid: pid, name: name, cpu: cpu, memory: mem,
                                       appPath: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.path)
        }
        let apps = [app("Safari", "com.apple.Safari", cpu: 18.4, mem: 2_400_000_000),
                    app("Music", "com.apple.Music", cpu: 6.2, mem: 610_000_000),
                    app("Photos", "com.apple.Photos", cpu: 3.9, mem: 1_150_000_000),
                    app("Mail", "com.apple.mail", cpu: 1.7, mem: 840_000_000),
                    app("Notes", "com.apple.Notes", cpu: 0.8, mem: 390_000_000)]
        m.cpu = 0.23
        m.cpuHistory = wave(0.2, 0.08, 5)
        m.memoryUsed = 10_100_000_000
        m.memoryTotal = 16 * 1 << 30
        m.memoryHistory = wave(0.62, 0.02, 9)
        m.swap = 310_000_000
        m.topCPU = apps
        m.topMemory = apps.sorted { $0.memory > $1.memory }
        m.down = 1_240_000
        m.up = 84_000
        m.downHistory = wave(900_000, 500_000, 4)
        m.upHistory = wave(90_000, 50_000, 6)
        m.network = .init(interface: "en0", name: "Wi-Fi", address: "192.168.1.24", router: "192.168.1.1")
        m.battery = .init(percent: 82, charging: false, onPower: false, minutesLeft: 372, health: "Good", maximumCapacity: 97,
                          cycles: 184, adapterWatts: nil, lowPowerMode: false)
        m.volumes = [
            .init(url: URL(fileURLWithPath: "/"), name: "Macintosh HD", total: 494_000_000_000, free: 245_000_000_000,
                  isStartup: true, isInternal: true, ejectable: false),
            .init(url: URL(fileURLWithPath: "/Volumes/Kachel-Demo-Backup"), name: "Backup", total: 2_000_000_000_000,
                  free: 1_210_000_000_000, isStartup: false, isInternal: false, ejectable: true),
        ]
        m.outputs = [.init(id: 1, name: "MacBook Pro Speakers"), .init(id: 2, name: "AirPods Pro"), .init(id: 3, name: "Studio Display")]
        m.output = 2
        m.volume = 0.6
        m.canSetVolume = true
        m.now = demoNow
        m.today = demoNow
        m.day = demoNow
        m.month = demoNow
        m.eventsAllowed = .fullAccess
        let cal = Calendar.current
        func at(_ h: Int, _ min: Int) -> Date { cal.date(bySettingHour: h, minute: min, second: 0, of: demoNow) ?? demoNow }
        m.events = [
            .init(id: "1", title: "Design review", start: at(10, 30), end: at(11, 30), allDay: false, color: .systemBlue),
            .init(id: "2", title: "Lunch with Sam", start: at(12, 15), end: at(13, 15), allDay: false, color: .systemGreen),
            .init(id: "3", title: "Run", start: at(18, 0), end: at(19, 0), allDay: false, color: .systemOrange),
        ]
        let first = cal.dateInterval(of: .month, for: demoNow)?.start ?? demoNow
        m.busyDays = Set([3, 6, 11, 14, 17, 20, 24, 27].compactMap { cal.date(byAdding: .day, value: $0 - 1, to: first) })
        return m
    }

    /// A SwiftUI view drawn as on screen (sliders and all) at 2×, sized to fit.
    @MainActor static func hosted(_ view: AnyView) throws -> Data {
        let host = NSHostingView(rootView: view.fixedSize().environment(\.colorScheme, .dark))
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20_000, y: -20_000), size: host.frame.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = dark
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width * scale),
                                   pixelsHigh: Int(host.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = host.bounds.size
        host.effectiveAppearance.performAsCurrentDrawingAppearance { host.cacheDisplay(in: host.bounds, to: rep) }
        window.contentView = nil
        return rep.representation(using: .png, properties: [:])!
    }
}

/// A menu as macOS draws it, for pictures (real menus can't be drawn offscreen).
private struct MenuPicture: View {
    enum Item { case check(String, Bool), plain(String), header(String), indented(String), separator }
    var items: [Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                switch items[i] {
                case .separator:
                    Divider().padding(.vertical, 5).padding(.horizontal, 10)
                case .check(let t, let on):
                    row(t, check: on, indent: 0)
                case .plain(let t):
                    row(t, check: false, indent: 0)
                case .indented(let t):
                    row(t, check: false, indent: 14)
                case .header(let t):
                    row(t, check: false, indent: 0).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 5)
        .frame(width: 230, alignment: .leading)
    }

    private func row(_ t: String, check: Bool, indent: CGFloat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).opacity(check ? 1 : 0)
            Text(t)
        }
        .font(.system(size: 13))
        .padding(.leading, 10 + indent)
        .padding(.vertical, 3.5)
    }
}
