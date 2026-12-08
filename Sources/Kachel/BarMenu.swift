import AppKit
import KachelCore

/// dmenu in the bar: the bar of the display you're on turns into a prompt,
/// with what matches beside it on the same line. Nothing opens over your
/// windows.
///
///   🔍 saf     Safari   Safari Technology Preview
///
/// ←/→ or tab choose, ↩ runs, esc closes. A script that takes an argument
/// ("call sam") gets it typed after its name: the prompt becomes `call ›`.
final class BarMenu: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    enum Outcome {
        case run(Launcher.Item, arguments: [String])
        /// `kachel menu`: the line picked, or what you typed.
        case text(String)
        case cancelled
    }

    /// Where the bar is and how it looks.
    struct Host {
        var frame: NSRect
        var appearance: NSAppearance?
        var fill: Bar.Look.Fill
        var fontSize: CGFloat
        /// Hide (true) or show the bar's own content underneath.
        var hideBar: (Bool) -> Void
    }

    /// Who hears how the menu that's open ended.
    private var onDone: ((Outcome) -> Void)?
    /// An item's picture: an app's icon, or a symbol.
    var icon: (Launcher.Item) -> NSImage? = { _ in nil }
    /// Bring Kachel forward to type into it (tests leave your apps alone).
    var activates = true

    private let panel = MenuPanel()
    private let field = MenuField()
    private let strip = MenuStrip()
    private let effect = NSVisualEffectView()
    private var host: Host?
    private var items: [Launcher.Item] = []
    private var recent: [String] = []
    /// Empty: a magnifying glass.
    private var prompt = ""
    /// `kachel menu`: lines to pick from; what you typed counts too.
    private var picking = false
    /// The script waiting for its argument, and the word that named it.
    private var argumentFor: (item: Launcher.Item, keyword: String)?
    private var shown: [Launcher.Item] = []
    /// While a script's argument has choices: what each shown one passes on.
    private var shownValues: [String] = []
    /// Choices printed by a script's `argumentN-choices` command, by
    /// "path#N", for as long as the menu is open (nil while it runs).
    private var loadedChoices: [String: [Launcher.Choice]?] = [:]
    private var closing = false
    private let message = BarMessage()

    var isOpen: Bool { panel.isVisible }

    override init() {
        super.init()
        panel.delegate = self
        let root = NSView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        strip.autoresizingMask = [.width, .height]
        root.addSubview(effect)
        root.addSubview(strip)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byClipping
        field.setAccessibilityLabel("Menu")
        strip.addSubview(field)
        strip.onPick = { [weak self] i in self?.choose(i) }
        panel.contentView = root
    }

    // MARK: open / close

    /// `done` hears how it ends. A menu that was open already ends first,
    /// cancelled, and its own `done` hears that (a `kachel menu` waiting on
    /// it gets its answer instead of waiting for ever).
    func open(items: [Launcher.Item], prompt: String, recent: [String], picking: Bool, host: Host,
              done: @escaping (Outcome) -> Void) {
        if isOpen { finish(.cancelled) }
        onDone = done
        message.hide()
        loadedChoices = [:]
        self.items = items
        self.recent = recent
        self.prompt = prompt
        self.picking = picking
        self.host = host
        argumentFor = nil
        field.stringValue = ""
        let font = NSFont.menuBarFont(ofSize: host.fontSize)
        field.font = font
        strip.font = font
        strip.transparent = host.fill == .none
        field.textColor = .labelColor
        panel.appearance = host.appearance
        effect.isHidden = host.fill != .blur
        strip.solid = host.fill == .solid
        panel.setFrame(host.frame, display: false)
        effect.frame = panel.contentView?.bounds ?? .zero
        strip.frame = panel.contentView?.bounds ?? .zero
        host.hideBar(true)
        refilter()
        if activates { NSApp.comeForward() }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        Log.info("bar menu opened: \(items.count) items\(picking ? " (kachel menu)" : "")")
    }

    func close() { finish(.cancelled) }

    /// A line in the bar for a few seconds: what a script printed, a result
    /// copied. Click it to make it go.
    func show(message text: String, from title: String, host: Host) {
        guard !isOpen else { return }
        message.show(text, from: title, host: host)
    }

    private func finish(_ outcome: Outcome) {
        guard panel.isVisible, !closing else { return }
        closing = true
        panel.orderOut(nil)
        host?.hideBar(false)
        closing = false
        let done = onDone
        onDone = nil
        done?(outcome)
    }

    func windowDidResignKey(_ notification: Notification) { finish(.cancelled) }     // clicked elsewhere

    // MARK: what shows

    private func refilter() {
        let text = field.stringValue
        if !picking, argumentFor == nil, let (item, rest) = Launcher.argumentMode(text, in: items) {
            // "call " typed: the prompt takes the name, the field the argument.
            let keyword = String(text.prefix(text.count - rest.count - 1))
            enterArgument(item, keyword: keyword, text: rest)
            return
        }
        shownValues = []
        if let a = argumentFor, let s = a.item.script {
            let pos = Launcher.argumentPosition(text, count: s.arguments.count)
            let arg = pos.index < s.arguments.count ? s.arguments[pos.index] : nil
            field.placeholderString = text.isEmpty ? arg.map { $0.placeholder.isEmpty ? "argument" : $0.placeholder } : nil
            let choices = choices(for: s, pos.index)
            if !choices.isEmpty {
                // "call s": the names that match, ↩ takes the chosen one.
                let matched = Launcher.results(pos.part, in: choices.map { Launcher.Item(title: $0.title, kind: .choice) })
                shown = matched
                shownValues = matched.map { m in choices.first { $0.title == m.title }?.value ?? m.title }
                strip.set(prompt: a.keyword, items: shown, selected: 0, hint: false, icon: { _ in nil }, empty: "↩ \(s.title)")
            } else {
                shown = [a.item]
                strip.set(prompt: a.keyword, items: shown, selected: 0, hint: true, icon: icon)
            }
        } else {
            shown = Launcher.results(text, in: items, recent: recent)
            // "caffeinate 3h": that time first, even if it isn't one of the usual ones.
            if !picking, let k = Launcher.keepAwake(text) {
                shown.removeAll { $0.key == k.key }
                shown.insert(k, at: 0)
            }
            if !picking, let v = Calculator.evaluate(text) {
                let r = Calculator.format(v)
                shown.insert(Launcher.Item(title: "= " + r, kind: .result(r)), at: 0)
            }
            field.placeholderString = nil
            strip.set(prompt: prompt, items: shown, selected: 0, hint: false, icon: icon,
                      empty: picking && !text.isEmpty ? "↩ \(text)" : "no match")
        }
        layoutField()
        speak()
    }

    /// An argument's choices: its own list, or what its command printed
    /// (started the first time you get there; the menu updates when it's done).
    private func choices(for s: Launcher.Script, _ index: Int) -> [Launcher.Choice] {
        guard index < s.arguments.count else { return [] }
        let arg = s.arguments[index]
        if !arg.choices.isEmpty { return arg.choices }
        guard let command = arg.choicesCommand else { return [] }
        let key = "\(s.path)#\(index)"
        if let loaded = loadedChoices[key] { return loaded ?? [] }
        loadedChoices[key] = .some(nil)
        MenuShell.run(Launcher.choicesLine(s, command: command), timeout: 10) { [weak self] status, out, err in
            guard let self, self.isOpen else { return }
            if status != 0 { Log.info("bar menu: choices for \(s.title) exited with \(status): \(err.prefix(200))") }
            self.loadedChoices[key] = .some(Launcher.choices(fromOutput: out))
            if self.argumentFor?.item.script?.path == s.path {
                let sel = self.field.currentEditor()?.selectedRange
                self.refilter()
                if let sel { self.field.currentEditor()?.selectedRange = sel }
            }
        }
        return []
    }

    private func enterArgument(_ item: Launcher.Item, keyword: String, text: String) {
        argumentFor = (item, keyword)
        field.stringValue = text
        refilter()
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }

    private func leaveArgument() {
        guard let a = argumentFor else { return }
        argumentFor = nil
        field.stringValue = a.keyword
        refilter()
        field.currentEditor()?.selectedRange = NSRange(location: (a.keyword as NSString).length, length: 0)
    }

    private func layoutField() {
        let h = ceil((field.font?.ascender ?? 12) - (field.font?.descender ?? -3)) + 2
        field.frame = NSRect(x: strip.fieldX, y: ((strip.bounds.height - h) / 2).rounded(), width: strip.fieldWidth, height: h)
    }

    private func speak() {
        if let a = argumentFor, shownValues.isEmpty { Access.announce("\(a.item.title), type the \(a.item.script?.arguments.first?.placeholder ?? "argument")"); return }
        guard strip.selected < shown.count else { Access.announce("No match"); return }
        Access.announce("\(shown[strip.selected].title), \(strip.selected + 1) of \(shown.count)")
    }

    // MARK: choosing

    private func choose(_ i: Int) {
        if let a = argumentFor {
            let s = a.item.script!
            let choice = !shownValues.isEmpty && i < shownValues.count ? shownValues[i] : nil
            switch Launcher.enter(field.stringValue, choice: choice, arguments: s.arguments) {
            case .typeMore(let text):
                field.stringValue = text
                refilter()
                field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            case .missing:
                NSSound.beep()
            case .run(let args):
                Log.info("bar menu: \(s.title) with \(args.count) argument(s)")
                finish(.run(a.item, arguments: args))
            }
            return
        }
        guard i < shown.count else {
            if picking, !field.stringValue.isEmpty { finish(.text(field.stringValue)) } else { NSSound.beep() }
            return
        }
        let item = shown[i]
        if picking { finish(.text(item.title)); return }
        if let s = item.script, !s.arguments.isEmpty {
            enterArgument(item, keyword: s.keywords.first ?? s.title.lowercased(), text: "")
            return
        }
        Log.info(Self.logLine(item))
        finish(.run(item, arguments: []))
    }

    /// What the log says you picked. A window's title stays out of it, as
    /// everywhere in Kachel: its app and a tag.
    static func logLine(_ item: Launcher.Item) -> String {
        if case .window(_, _, let app, let title, _) = item.kind { return "bar menu: a window of \(app), \(Log.title(title))" }
        return "bar menu: \(item.title)"
    }

    func controlTextDidChange(_ obj: Notification) { refilter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.moveDown(_:)):
            // Typing an argument: ← → move the caret; tab and ↓ go through its choices.
            if argumentFor != nil, sel == #selector(NSResponder.moveRight(_:)) || shownValues.isEmpty { return sel == #selector(NSResponder.insertTab(_:)) }
            strip.move(+1); speak(); return true
        case #selector(NSResponder.moveLeft(_:)), #selector(NSResponder.insertBacktab(_:)), #selector(NSResponder.moveUp(_:)):
            if argumentFor != nil, sel == #selector(NSResponder.moveLeft(_:)) || shownValues.isEmpty { return sel == #selector(NSResponder.insertBacktab(_:)) }
            strip.move(-1); speak(); return true
        case #selector(NSResponder.insertNewline(_:)):
            // ⇧↩ in `kachel menu`: exactly what you typed, like dmenu.
            if picking, NSApp.currentEvent?.modifierFlags.contains(.shift) == true, !field.stringValue.isEmpty {
                finish(.text(field.stringValue)); return true
            }
            choose(strip.selected); return true
        case #selector(NSResponder.cancelOperation(_:)):
            finish(.cancelled); return true
        case #selector(NSResponder.deleteBackward(_:)):
            if argumentFor != nil, field.stringValue.isEmpty { leaveArgument(); return true }
            return false
        default:
            return false
        }
    }
}

private final class MenuPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        isFloatingPanel = true
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }
    override var canBecomeKey: Bool { true }
}

private final class MenuField: NSTextField {
    /// Keep the caret the colour of the text (the bar may sit on a wallpaper).
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        (currentEditor() as? NSTextView)?.insertionPointColor = .labelColor
        return ok
    }
}

/// The prompt and the matches, drawn like the bar's own text.
final class MenuStrip: NSView {
    var font = NSFont.menuBarFont(ofSize: 13)
    var transparent = true
    var solid = false
    var onPick: ((Int) -> Void)?
    private(set) var selected = 0
    private var prompt = ""
    private var items: [Launcher.Item] = []
    private var hint = false
    private var empty = ""
    private var first = 0
    private var icon: (Launcher.Item) -> NSImage? = { _ in nil }
    private var hits: [(CGRect, Int)] = []

    private let edge: CGFloat = 8
    var fieldX: CGFloat { edge + promptWidth + 6 }
    var fieldWidth: CGFloat { min(260, max(140, bounds.width * 0.16)) }
    private var promptWidth: CGFloat {
        prompt.isEmpty ? ceil(font.pointSize) : ((prompt + " ›") as NSString).size(withAttributes: [.font: font]).width
    }

    /// The main menu's prompt: a magnifying glass the size and colour of the
    /// prompt's text.
    private func drawGlass(midY: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
            .applying(.init(paletteColors: [.secondaryLabelColor]))
        guard let img = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")?
            .withSymbolConfiguration(config) else { return }
        let s = img.size
        let r = CGRect(x: edge + (promptWidth - s.width) / 2, y: (midY - s.height / 2).rounded(), width: s.width, height: s.height)
        if transparent {
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow()
            sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
            sh.shadowBlurRadius = 2
            sh.shadowOffset = NSSize(width: 0, height: -0.5)
            sh.set()
            img.draw(in: r)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            img.draw(in: r)
        }
    }

    func set(prompt: String, items: [Launcher.Item], selected: Int, hint: Bool,
             icon: @escaping (Launcher.Item) -> NSImage?, empty: String = "no match") {
        self.prompt = prompt; self.items = items; self.selected = selected
        self.hint = hint; self.icon = icon; self.empty = empty
        first = 0
        needsDisplay = true
    }

    func move(_ by: Int) {
        guard !items.isEmpty else { return }
        selected = (selected + by + items.count) % items.count
        needsDisplay = true
    }

    private func attrs(_ color: NSColor) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if transparent {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.35)
            s.shadowBlurRadius = 2
            s.shadowOffset = NSSize(width: 0, height: -0.5)
            a[.shadow] = s
        }
        return a
    }

    private func label(_ item: Launcher.Item) -> String {
        guard hint, let s = item.script else { return MenuText.short(item.title, 48) }
        return "↩ " + s.title
    }

    private func detail(_ item: Launcher.Item) -> String? { item.detail.map { "  " + $0 } }

    private func width(_ i: Int) -> CGFloat {
        let t = (label(items[i]) as NSString).size(withAttributes: [.font: font]).width
        let d = detail(items[i]).map { ($0 as NSString).size(withAttributes: [.font: font]).width } ?? 0
        return ceil(t + d) + 16 + (icon(items[i]) == nil ? 0 : font.pointSize + 4)
    }

    override func draw(_ dirtyRect: NSRect) {
        if solid { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
        hits = []
        let midY = bounds.midY
        let lineH = font.ascender - font.descender
        func text(_ s: String, at x: CGFloat, _ color: NSColor) {
            (s as NSString).draw(at: CGPoint(x: x, y: (midY - lineH / 2).rounded()), withAttributes: attrs(color))
        }
        if prompt.isEmpty { drawGlass(midY: midY) } else { text(prompt + " ›", at: edge, .secondaryLabelColor) }

        let start = fieldX + fieldWidth + 10
        let end = bounds.width - edge
        guard !items.isEmpty else { text(empty, at: start + 8, .tertiaryLabelColor); return }

        // Like dmenu: the matches page along so the chosen one is always in sight.
        if selected < first { first = selected }
        while first < selected {
            let w = (first...selected).reduce(CGFloat(0)) { $0 + width($1) + 4 }
            if start + 14 + w <= end - 14 { break }
            first += 1
        }
        var x = start + (first > 0 ? 14 : 0)
        if first > 0 { text("‹", at: start, .tertiaryLabelColor) }
        var i = first
        while i < items.count {
            let w = width(i)
            if x + w > end - (i < items.count - 1 ? 14 : 0) { text("›", at: end - 8, .tertiaryLabelColor); break }
            let r = CGRect(x: x, y: (midY - (lineH + 4) / 2).rounded(), width: w, height: lineH + 4)
            let on = i == selected
            if on {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            }
            var tx = x + 8
            if let img = icon(items[i]) {
                let s = font.pointSize + 1
                let ir = CGRect(x: tx, y: (midY - s / 2).rounded(), width: s, height: s)
                if img.isTemplate {
                    let tinted = img.copy() as! NSImage
                    tinted.lockFocus()
                    (on ? NSColor.white : NSColor.secondaryLabelColor).set()
                    NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
                    tinted.unlockFocus()
                    tinted.draw(in: ir)
                } else {
                    img.draw(in: ir)
                }
                tx += s + 4
            }
            let l = label(items[i])
            text(l, at: tx, on ? .white : .labelColor)
            if let d = detail(items[i]) {
                let lw = (l as NSString).size(withAttributes: [.font: font]).width
                text(d, at: tx + lw, on ? NSColor.white.withAlphaComponent(0.7) : .secondaryLabelColor)
            }
            hits.append((r, i))
            x += w + 4
            i += 1
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = hits.first(where: { $0.0.contains(p) }) {
            selected = hit.1
            needsDisplay = true
            onPick?(hit.1)
        }
    }
}

enum MenuText {
    /// "A very long window title…" within `n` characters.
    static func short(_ s: String, _ n: Int) -> String { s.count <= n ? s : String(s.prefix(n - 1)) + "…" }
}

/// Runs a shell line for the menu, keeping what it prints (stdout and
/// stderr, up to 64 KB each); gives up after `timeout` seconds.
enum MenuShell {
    static func run(_ line: String, timeout: Double? = nil, done: @escaping (Int32, String, String) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", line]
        p.environment = Launcher.toolEnvironment()
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let o = Buffer(), e = Buffer()
        out.fileHandleForReading.readabilityHandler = { o.add($0.availableData) }
        err.fileHandleForReading.readabilityHandler = { e.add($0.availableData) }
        p.terminationHandler = { proc in
            // What it printed last may still be on its way; a program it left
            // running may keep the pipe open, so don't wait for the end of it.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                let so = o.text, se = e.text
                DispatchQueue.main.async { done(proc.terminationStatus, so, se) }
            }
        }
        do { try p.run() } catch { done(127, "", "\(error)"); return }
        if let timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        }
    }
}

private final class Buffer {
    private var data = Data()
    private let lock = NSLock()
    func add(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        if data.count < 65536 { data.append(chunk.prefix(65536 - data.count)) }
    }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}

/// A line of text over the bar for a few seconds ("hello › Said hello to Sam").
private final class BarMessage {
    private let panel = MessagePanel()
    private let effect = NSVisualEffectView()
    private let view = MessageView()
    private var host: BarMenu.Host?
    private var timer: Timer?

    init() {
        let root = NSView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        view.autoresizingMask = [.width, .height]
        root.addSubview(effect)
        root.addSubview(view)
        panel.contentView = root
        view.onClick = { [weak self] in self?.hide() }
    }

    func show(_ text: String, from title: String, host: BarMenu.Host) {
        hide()
        self.host = host
        let font = NSFont.menuBarFont(ofSize: host.fontSize)
        view.font = font
        view.prompt = title
        view.text = text
        view.transparent = host.fill == .none
        view.solid = host.fill == .solid
        effect.isHidden = host.fill != .blur
        panel.appearance = host.appearance
        panel.setFrame(host.frame, display: false)
        effect.frame = panel.contentView?.bounds ?? .zero
        view.frame = panel.contentView?.bounds ?? .zero
        view.needsDisplay = true
        host.hideBar(true)
        panel.orderFrontRegardless()
        Access.announce("\(title): \(text)")
        let seconds = min(10, 3 + Double(text.count) / 25)
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hide() }
    }

    func hide() {
        timer?.invalidate(); timer = nil
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        host?.hideBar(false)
        host = nil
    }
}

private final class MessagePanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }
    override var canBecomeKey: Bool { false }
}

private final class MessageView: NSView {
    var font = NSFont.menuBarFont(ofSize: 13)
    var prompt = ""
    var text = ""
    var transparent = true
    var solid = false
    var onClick: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        if solid { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
        var a: [NSAttributedString.Key: Any] = [.font: font]
        if transparent {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.35)
            s.shadowBlurRadius = 2
            s.shadowOffset = NSSize(width: 0, height: -0.5)
            a[.shadow] = s
        }
        let lineH = font.ascender - font.descender
        let y = (bounds.midY - lineH / 2).rounded()
        var p = a; p[.foregroundColor] = NSColor.secondaryLabelColor
        let head = prompt + " ›  " as NSString
        head.draw(at: CGPoint(x: 8, y: y), withAttributes: p)
        let x = 8 + ceil(head.size(withAttributes: p).width)
        var t = a; t[.foregroundColor] = NSColor.labelColor
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        t[.paragraphStyle] = style
        (text as NSString).draw(in: CGRect(x: x, y: y, width: max(0, bounds.width - x - 8), height: lineH), withAttributes: t)
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}
