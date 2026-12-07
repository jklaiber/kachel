import AppKit
import CoreAudio
import EventKit
import KachelCore
import SwiftUI
import UniformTypeIdentifiers

/// What a click on a bar widget opens: a native popover above it, like
/// Control Center's modules (CPU, memory, network, battery, the calendar),
/// or for the keyboard layout a menu like the menu bar's.
final class BarDetails: NSObject, NSPopoverDelegate {
    private unowned let bar: Bar
    private var popover: NSPopover?
    private(set) var shown: BarWidget?
    private var timer: Timer?
    private var monitors: [Any] = []
    /// Closed by a click on the bar a moment ago: that same click mustn't open it again.
    private var closedAt: (widget: BarWidget, at: Date)?
    let model = DetailsModel()
    private let processes = ProcessSampler()

    init(bar: Bar) { self.bar = bar }

    /// Open the details for `w` pointing at `rect` in `view`; again closes them.
    func toggle(_ w: BarWidget, at rect: CGRect, in view: NSView) {
        if shown == w { close(); return }
        if let c = closedAt, c.widget == w, Date().timeIntervalSince(c.at) < 0.4 { return }
        close()
        shown = w
        model.widget = w
        model.ejectError = nil
        model.eventsAllowed = DetailsModel.calendarStatus()
        if w == .date || w == .clock { model.resetDay() }
        refresh()
        let p = NSPopover()
        p.behavior = .applicationDefined
        // Light or dark like the system, not like the bar: the bar follows the
        // wallpaper, and white text on glass over a white window can't be read.
        p.appearance = NSApp.effectiveAppearance
        p.animates = !Access.reduceMotion
        p.contentViewController = NSHostingController(rootView: DetailsView(model: model, close: { [weak self] in self?.close() }))
        p.delegate = self
        p.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        popover = p
        Log.info("bar: \(w.rawValue) details")
        // Processes need two samples for their CPU: the second one soon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Kachel isn't the active app, so the popover doesn't close by itself:
        // a click anywhere else, or Escape, closes it.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) {
            monitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            if e.keyCode == 53 { self?.close() }                 // Escape
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            if let self, e.window !== self.popover?.contentViewController?.view.window {
                if let w = self.shown { self.closedAt = (w, Date()) }
                self.close()
            }
            return e
        }) { monitors.append(m) }
    }

    func close() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        popover?.close()
        popover = nil
        shown = nil
    }

    func popoverDidClose(_ notification: Notification) {
        if popover != nil { close() }
    }

    /// New numbers for what's shown.
    func refresh() {
        guard let w = shown else { return }
        model.load(w, bar: bar, processes: [.cpu, .memory].contains(w) ? processes.sample() : nil)
    }
}

// MARK: - what the details show

final class DetailsModel: ObservableObject {
    @Published var widget = BarWidget.cpu
    @Published var cpu = 0.0
    @Published var cpuHistory: [Double] = []
    @Published var memoryUsed: UInt64 = 0
    @Published var memoryTotal: UInt64 = 0
    @Published var memoryHistory: [Double] = []
    @Published var pressure = MemoryDetails.Pressure.normal
    @Published var swap: UInt64 = 0
    @Published var topCPU: [ProcessSampler.Item] = []
    @Published var topMemory: [ProcessSampler.Item] = []
    @Published var down = 0.0
    @Published var up = 0.0
    @Published var downHistory: [Double] = []
    @Published var upHistory: [Double] = []
    @Published var network: NetworkDetails.Snapshot?
    @Published var battery: Battery.Details?
    @Published var volumes: [Disks.Volume] = []
    @Published var ejectError: String?
    @Published var outputs: [Audio.Device] = []
    @Published var output: AudioObjectID?
    @Published var volume: Double?
    @Published var muted = false
    @Published var canSetVolume = false
    @Published var now = Date()
    @Published var day = Date()
    /// The month the calendar shows (any day in it), and its days with events.
    @Published var month = Date()
    /// Today, for the red circle (a fixed day in screenshots).
    @Published var today = Date()
    @Published var busyDays: Set<Date> = []
    @Published var eventsAllowed = EKAuthorizationStatus.notDetermined
    @Published var events: [Event] = []

    struct Event: Identifiable, Equatable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var allDay: Bool
        var color: NSColor
    }

    private let store = EKEventStore()

    func load(_ w: BarWidget, bar: Bar, processes: [ProcessSampler.Item]?) {
        let s = bar.stats
        switch w {
        case .cpu, .memory:
            cpu = s.cpu; cpuHistory = s.cpuHistory
            memoryUsed = s.memoryUsed; memoryTotal = s.memoryTotal; memoryHistory = s.memoryHistory
            if w == .memory { pressure = MemoryDetails.pressure(); swap = MemoryDetails.swapUsed() }
            if let processes {
                topCPU = ProcessSampler.top(processes, by: \.cpu)
                topMemory = ProcessSampler.topMemory(processes)
            }
        case .network:
            down = s.down; up = s.up; downHistory = s.downHistory; upHistory = s.upHistory
            network = NetworkDetails.current()
        case .battery:
            battery = Battery.details()
        case .sound:
            loadSound()
        case .disk:
            volumes = Disks.volumes()
        default:
            now = bar.fixedNow ?? Date()
            loadEvents()
        }
    }

    func eject(_ v: Disks.Volume) {
        do { try Disks.eject(v); ejectError = nil } catch { ejectError = "Couldn't eject \(v.name): \(error.localizedDescription)" }
        volumes = Disks.volumes()
    }

    func loadSound() {
        outputs = Audio.outputs()
        output = Audio.defaultOutput()
        volume = output.flatMap { Audio.volume($0) }
        muted = output.flatMap { Audio.muted($0) } ?? false
        canSetVolume = output.map(Audio.canSetVolume) ?? false
    }

    func setVolume(_ v: Double) {
        guard let o = output else { return }
        Audio.setVolume(o, v)
        volume = v
        muted = Audio.muted(o) ?? false
    }

    func toggleMute() {
        guard let o = output else { return }
        Audio.setMuted(o, !muted)
        loadSound()
    }

    func choose(_ d: Audio.Device) {
        Audio.setDefaultOutput(d.id)
        loadSound()
    }

    static func calendarStatus() -> EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    /// Back to today, as the calendar opens.
    func resetDay() {
        day = Date()
        month = day
        today = day
    }

    /// Which days of the shown month have something on, for the dots.
    func loadBusyDays() {
        let cal = Calendar.current
        guard let range = cal.dateInterval(of: .month, for: month) else { return }
        var days = Set<Date>()
        for e in store.events(matching: store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil)) {
            var d = cal.startOfDay(for: max(e.startDate, range.start))
            let last = min(e.endDate.addingTimeInterval(-1), range.end)
            while d <= last { days.insert(d); d = cal.date(byAdding: .day, value: 1, to: d) ?? last.addingTimeInterval(1) }
        }
        busyDays = days
    }

    func askForCalendar() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.eventsAllowed = Self.calendarStatus()
                self?.loadEvents()
            }
        }
    }

    /// The chosen day's events, from Calendar (only with your permission).
    func loadEvents() {
        guard eventsAllowed == .fullAccess else { events = []; busyDays = []; return }
        loadBusyDays()
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return }
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        events = found.sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }.prefix(8).map {
            Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "", start: $0.startDate, end: $0.endDate,
                  allDay: $0.isAllDay, color: $0.calendar.color)
        }
    }
}

// MARK: - the views

struct DetailsView: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void
    /// For the website's pictures: no material behind (the page draws the popover).
    var plain = false

    var body: some View {
        Group {
            switch model.widget {
            case .cpu: CPUDetails(model: model, close: close)
            case .memory: MemoryDetailsView(model: model, close: close)
            case .network: NetworkDetailsView(model: model, close: close)
            case .battery: BatteryDetailsView(model: model, close: close)
            case .sound: SoundDetails(model: model, close: close)
            case .disk: DiskDetails(model: model, close: close)
            default: CalendarDetails(model: model, close: close)
            }
        }
        .padding(16)
        .frame(width: 320)
        // Solid enough to read over any window, like Control Center's modules.
        .background(plain ? AnyShapeStyle(.clear) : AnyShapeStyle(.regularMaterial))
    }
}

/// Title on the left, the number that matters on the right.
private struct Header: View {
    var title: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The last two minutes as a line with a soft fill.
struct Sparkline: View {
    var values: [Double]
    var top: Double
    var color: Color = .accentColor

    var body: some View {
        GeometryReader { g in
            let pts = points(in: g.size)
            ZStack {
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: g.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(pts) }
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let n = Stats.historyLength
        let step = size.width / CGFloat(max(1, n - 1))
        let offset = CGFloat(n - values.count) * step         // fewer samples: they start further right
        let t = max(top, 0.000_001)
        return values.enumerated().map { i, v in
            CGPoint(x: offset + CGFloat(i) * step, y: size.height - CGFloat(min(v / t, 1)) * (size.height - 2) - 1)
        }
    }
}

private struct Graph: View {
    var lines: [(values: [Double], color: Color)]
    var top: Double
    var body: some View {
        ZStack { ForEach(lines.indices, id: \.self) { Sparkline(values: lines[$0].values, top: top, color: lines[$0].color) } }
            .frame(height: 56)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }
}

/// One line of facts: name on the left, value on the right.
private struct Fact: View {
    var name: String
    var value: String
    var dot: Color? = nil
    var body: some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

private struct ProcessRow: View {
    var item: ProcessSampler.Item
    var value: String
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: ProcessIcons.icon(item.appPath)).resizable().frame(width: 16, height: 16)
            Text(item.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// A row that does something, like a menu item at the bottom of Control Center.
private struct Action: View {
    var title: String
    var run: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: run) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private func open(_ bundleID: String) {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

private func openURL(_ s: String) {
    if let u = URL(string: s) { NSWorkspace.shared.open(u) }
}

private struct CPUDetails: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "CPU", value: "\(Int((model.cpu * 100).rounded()))%")
            Graph(lines: [(model.cpuHistory, .accentColor)], top: 1)
            Text("Busiest of your apps").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                ForEach(model.topCPU) { ProcessRow(item: $0, value: String(format: "%.1f%%", $0.cpu)) }
            }
            Divider()
            Action(title: "Open Activity Monitor") { close(); open("com.apple.ActivityMonitor") }
        }
    }
}

private struct MemoryDetailsView: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "Memory", value: "\(Stats.gigabytes(model.memoryUsed)) of \(Stats.gigabytes(model.memoryTotal))")
            Graph(lines: [(model.memoryHistory, .accentColor)], top: 1)
            VStack(spacing: 6) {
                Fact(name: "Memory pressure", value: model.pressure.rawValue,
                     dot: model.pressure == .normal ? .green : model.pressure == .warning ? .yellow : .red)
                Fact(name: "Swap used", value: DetailsFormat.bytes(model.swap))
            }
            Text("Biggest of your apps").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                ForEach(model.topMemory) { ProcessRow(item: $0, value: DetailsFormat.bytes($0.memory)) }
            }
            Divider()
            Action(title: "Open Activity Monitor") { close(); open("com.apple.ActivityMonitor") }
        }
    }
}

private struct NetworkDetailsView: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "Network", value: model.network?.name ?? "Not connected")
            Graph(lines: [(model.downHistory, .accentColor), (model.upHistory, .orange)],
                  top: max(model.downHistory.max() ?? 0, model.upHistory.max() ?? 0, 1024))
            VStack(spacing: 6) {
                Fact(name: "Download", value: Stats.rate(model.down), dot: .accentColor)
                Fact(name: "Upload", value: Stats.rate(model.up), dot: .orange)
                if let n = model.network {
                    if let a = n.address { Fact(name: "IP address", value: a) }
                    if let r = n.router { Fact(name: "Router", value: r) }
                }
            }
            Divider()
            VStack(spacing: 0) {
                Action(title: "Network Settings…") { close(); openURL("x-apple.systempreferences:com.apple.Network-Settings.extension") }
                Action(title: "Open Activity Monitor") { close(); open("com.apple.ActivityMonitor") }
            }
        }
    }
}

private struct BatteryDetailsView: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let b = model.battery {
                Header(title: "Battery", value: "\(b.percent)%")
                Text(DetailsFormat.batteryStatus(b)).font(.callout).foregroundStyle(.secondary)
                VStack(spacing: 6) {
                    Fact(name: "Power source", value: b.onPower ? (b.adapterWatts.map { "Power adapter, \($0) W" } ?? "Power adapter") : "Battery")
                    if let h = b.health { Fact(name: "Condition", value: h == "Good" ? "Normal" : h) }
                    if let m = b.maximumCapacity { Fact(name: "Maximum capacity", value: "\(m)%") }
                    if let c = b.cycles { Fact(name: "Cycle count", value: "\(c)") }
                    Fact(name: "Low Power Mode", value: b.lowPowerMode ? "On" : "Off")
                }
            } else {
                Header(title: "Battery", value: "")
                Text("This Mac has no battery.").foregroundStyle(.secondary)
            }
            Divider()
            Action(title: "Battery Settings…") { close(); openURL(Battery.settingsURL) }
        }
    }
}

private struct DiskDetails: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "Disks", value: model.volumes.first(where: \.isStartup).map { "\(Disks.size($0.free)) free" } ?? "")
            VStack(spacing: 14) {
                ForEach(model.volumes) { v in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(nsImage: FileManager.default.fileExists(atPath: v.url.path)
                                  ? NSWorkspace.shared.icon(forFile: v.url.path)
                                  : NSImage(contentsOfFile: "/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/External.icns")
                                    ?? NSWorkspace.shared.icon(for: .volume))
                                .resizable().frame(width: 20, height: 20)
                            Text(v.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if v.ejectable, !v.isStartup {
                                Button { model.eject(v) } label: {
                                    Image(systemName: "eject.fill").frame(width: 20, height: 20).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .help("Eject \(v.name)")
                                .accessibilityLabel("Eject \(v.name)")
                            }
                        }
                        // How full, like Finder's bar under a disk.
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.12))
                                Capsule().fill(v.used > 0.9 ? Color.red : v.used > 0.75 ? Color.orange : Color.accentColor)
                                    .frame(width: max(6, g.size.width * v.used))
                            }
                        }
                        .frame(height: 6)
                        .accessibilityHidden(true)
                        Text("\(Disks.size(v.free)) free of \(Disks.size(v.total))")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let e = model.ejectError {
                Text(e).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(spacing: 0) {
                Action(title: "Storage Settings…") { close(); openURL("x-apple.systempreferences:com.apple.settings.Storage") }
                Action(title: "Open Disk Utility") { close(); open("com.apple.DiskUtility") }
            }
        }
    }
}

private struct SoundDetails: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "Sound", value: model.muted ? "Muted" : model.volume.map { "\(Int(($0 * 100).rounded()))%" } ?? "")
            if model.volume != nil {
                HStack(spacing: 10) {
                    Button { model.toggleMute() } label: {
                        Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.fill")
                            .frame(width: 20, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(model.muted ? "Unmute" : "Mute")
                    .accessibilityLabel(model.muted ? "Unmute" : "Mute")
                    Slider(value: Binding(get: { model.muted ? 0 : model.volume ?? 0 }, set: { model.setVolume($0) }), in: 0...1)
                        .disabled(!model.canSetVolume)
                        .accessibilityLabel("Volume")
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            } else {
                Text("This output sets its volume itself.").font(.callout).foregroundStyle(.secondary)
            }
            Text("Output").font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 2) {
                ForEach(model.outputs) { d in
                    Button { model.choose(d) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: Self.icon(d.name))
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(d.id == model.output ? Color.accentColor : Color.primary.opacity(0.1)))
                                .foregroundStyle(d.id == model.output ? .white : .primary)
                            Text(d.name).lineLimit(1)
                            Spacer()
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(d.id == model.output ? .isSelected : [])
                }
            }
            Divider()
            Action(title: "Sound Settings…") { close(); openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension") }
        }
    }

    /// A picture for the kind of device, from its name.
    static func icon(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("headphone") || n.contains("kopfhörer") { return "headphones" }
        if n.contains("display") || n.contains("monitor") || n.contains("tv") || n.contains("hdmi") { return "display" }
        if n.contains("airplay") { return "airplayaudio" }
        if n.contains("teams") || n.contains("zoom") || n.contains("virtual") || n.contains("blackhole") { return "waveform" }
        return "speaker.wave.2.fill"
    }
}

private struct CalendarDetails: View {
    @ObservedObject var model: DetailsModel
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.now.formatted(date: .omitted, time: .shortened)).font(.title.weight(.semibold)).monospacedDigit()
                Text(model.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year())).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            MonthView(model: model)
            events
            Divider()
            Action(title: "Open Calendar") { close(); open("com.apple.iCal") }
        }
    }

    @ViewBuilder private var events: some View {
        switch model.eventsAllowed {
        case .fullAccess:
            Text(Calendar.current.isDate(model.day, inSameDayAs: model.today) ? "Today" : model.day.formatted(.dateTime.weekday(.wide).day().month()))
                .font(.caption).foregroundStyle(.secondary)
            if model.events.isEmpty {
                Text("No events").font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.events) { e in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.color)).frame(width: 4, height: 16)
                            Text(e.title).lineLimit(1)
                            Spacer()
                            Text(e.allDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        case .notDetermined:
            Action(title: "Show Events from Calendar…") { model.askForCalendar() }
        default:
            Text("Kachel can't see your calendars. Allow it in Privacy & Security → Calendars.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Action(title: "Open Privacy Settings…") {
                close(); openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
            }
        }
    }
}

enum DetailsFormat {
    static func bytes(_ b: UInt64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .memory
        f.allowedUnits = b >= 1 << 30 ? [.useGB] : [.useMB]
        return f.string(fromByteCount: Int64(b))
    }

    static func batteryStatus(_ b: Battery.Details) -> String {
        func hm(_ m: Int) -> String { "\(m / 60):\(String(format: "%02d", m % 60))" }
        if b.charging { return b.minutesLeft.map { "Charging, full in \(hm($0))" } ?? "Charging" }
        if b.onPower { return b.percent >= 99 ? "Fully charged" : "Not charging" }
        return b.minutesLeft.map { "On battery, \(hm($0)) left" } ?? "On battery"
    }
}

/// App icons for the process lists, read once per app.
enum ProcessIcons {
    private static var cache: [String: NSImage] = [:]
    private static let generic = NSWorkspace.shared.icon(for: .unixExecutable)

    static func icon(_ appPath: String?) -> NSImage {
        guard let appPath else { return generic }
        if let i = cache[appPath] { return i }
        let i = NSWorkspace.shared.icon(forFile: appPath)
        cache[appPath] = i
        return i
    }
}

/// A month like Calendar's and Notification Center's: today in red, the chosen
/// day highlighted, a dot under days with events.
struct MonthView: View {
    @ObservedObject var model: DetailsModel
    private var cal: Calendar { Calendar.current }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(model.month.formatted(.dateTime.month(.wide))).font(.title3.weight(.semibold))
                Text(model.month.formatted(.dateTime.year())).font(.title3).foregroundStyle(.secondary)
                Spacer()
                step("chevron.left", "Previous month", -1)
                Button {
                    model.resetDay(); model.loadEvents()
                } label: {
                    Circle().fill(.secondary).frame(width: 7, height: 7).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Today")
                .accessibilityLabel("Today")
                step("chevron.right", "Next month", 1)
            }
            .padding(.bottom, 4)
            Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                GridRow {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { _, d in
                        Text(d).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 20)
                    }
                }
                let all = days
                ForEach(0..<(all.count / 7), id: \.self) { w in
                    GridRow { ForEach(all[(w * 7)..<(w * 7 + 7)], id: \.self) { cell($0) } }
                }
            }
        }
    }

    private func step(_ icon: String, _ label: String, _ by: Int) -> some View {
        Button {
            if let m = cal.date(byAdding: .month, value: by, to: model.month) { model.month = m; model.loadBusyDays() }
        } label: {
            Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(label)
        .accessibilityLabel(label)
    }

    /// "M T W T F S S", starting on your first weekday.
    private var weekdays: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    /// Whole weeks around the month.
    private var days: [Date] {
        guard let m = cal.dateInterval(of: .month, for: model.month),
              let start = cal.dateInterval(of: .weekOfYear, for: m.start)?.start,
              let lastWeek = cal.dateInterval(of: .weekOfYear, for: m.end.addingTimeInterval(-1)) else { return [] }
        var out: [Date] = []
        var d = start
        while d < lastWeek.end { out.append(d); d = cal.date(byAdding: .day, value: 1, to: d) ?? lastWeek.end }
        return out
    }

    private func cell(_ d: Date) -> some View {
        let inMonth = cal.isDate(d, equalTo: model.month, toGranularity: .month)
        let today = cal.isDate(d, inSameDayAs: model.today)
        let chosen = cal.isDate(d, inSameDayAs: model.day)
        let busy = model.busyDays.contains(cal.startOfDay(for: d))
        return Button {
            model.day = d
            if !inMonth { model.month = d }
            model.loadEvents()
        } label: {
            VStack(spacing: 1) {
                Text("\(cal.component(.day, from: d))")
                    .font(.callout.weight(today ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(today ? AnyShapeStyle(.white) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .frame(width: 28, height: 28)
                    .background {
                        if today { Circle().fill(Color.red) }
                        else if chosen { Circle().fill(Color.primary.opacity(0.12)) }
                    }
                Circle().fill(busy ? AnyShapeStyle(.secondary) : AnyShapeStyle(.clear)).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(date: .complete, time: .omitted) + (busy ? ", has events" : ""))
    }
}
