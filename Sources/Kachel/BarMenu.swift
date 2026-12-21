import AppKit
import KachelCore

/// dmenu in the bar: the bar of the display you're on turns into a prompt,
/// with what matches beside it on the same line. Nothing opens over your
/// windows.
///
///   🔍 saf   [Safari  Kachel docs 1]  Open Safari  Safari Technology Preview   1 of 3
///
/// ←/→ or tab choose, ↩ runs, esc closes. A script that takes an argument
/// ("call sam") gets it typed after its name: the prompt becomes `call ›`.
final class BarMenu: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    enum Outcome {
        case run(Launcher.Item, arguments: [String])
        /// ⌘↩ on a window: bring it to the workspace you're on.
        case bring(Launcher.Item)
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
    /// mark / jump-to-mark: the first key typed is the answer.
    private var oneKey = false
    private var placeholder: String?
    /// The script waiting for its argument, and the word that named it.
    private var argumentFor: (item: Launcher.Item, keyword: String)?
    private(set) var shown: [Launcher.Item] = []
    /// ⇥ or ↓ with nothing typed: show what you used lately and your windows.
    /// Until then the menu is only the prompt.
    private var browsing = false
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
        panel.onKey = { [weak self] in self?.key($0) ?? false }
        panel.onModifiers = { [weak self] flags in
            guard let self, self.argumentFor == nil else { return }
            self.strip.showNumbers = flags.contains(.command)
        }
        strip.onPick = { [weak self] i in self?.choose(i) }
        panel.contentView = root
    }

    // MARK: open / close

    /// `done` hears how it ends. A menu that was open already ends first,
    /// cancelled, and its own `done` hears that (a `kachel menu` waiting on
    /// it gets its answer instead of waiting for ever).
    func open(items: [Launcher.Item], prompt: String, recent: [String], picking: Bool, oneKey: Bool = false,
              placeholder: String? = nil, host: Host, done: @escaping (Outcome) -> Void) {
        if isOpen { finish(.cancelled) }
        onDone = done
        message.hide()
        loadedChoices = [:]
        self.items = items
        self.recent = recent
        self.prompt = prompt
        self.picking = picking
        self.oneKey = oneKey
        self.placeholder = placeholder
        self.host = host
        argumentFor = nil
        browsing = false
        field.stringValue = ""
        let font = NSFont.menuBarFont(ofSize: host.fontSize)
        field.font = font
        strip.font = font
        field.textColor = .labelColor
        panel.appearance = host.appearance
        // Frosted also over a transparent bar: what you read here is longer and
        // dimmer than the bar's own text, and the wallpaper gets in its way.
        effect.isHidden = host.fill == .solid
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
        strip.completion = ""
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
                strip.set(prompt: a.keyword, items: shown, query: pos.part, hint: false, icon: { _ in nil }, empty: "↩ \(s.title)")
            } else {
                shown = [a.item]
                strip.set(prompt: a.keyword, items: shown, query: "", hint: true, icon: icon)
            }
        } else {
            let nothingTyped = text.allSatisfy(\.isWhitespace)
            if !nothingTyped { browsing = false }
            let quiet = nothingTyped && !picking && !browsing
            shown = quiet ? [] : Launcher.results(text, in: items, recent: recent)
            // "caffeinate 3h": that time first, even if it isn't one of the usual ones.
            if !picking, let k = Launcher.keepAwake(text) {
                shown.removeAll { $0.key == k.key }
                shown.insert(k, at: 0)
            }
            if !picking, let v = Calculator.evaluate(text) {
                let r = Calculator.format(v)
                shown.insert(Launcher.Item(title: "= " + r, kind: .result(r)), at: 0)
            }
            // Nothing for it: look it up, or run it.
            if !picking, shown.isEmpty, !nothingTyped { shown = Launcher.fallbacks(text) }
            strip.completion = picking ? "" : Launcher.completion(text, first: shown.first)
            strip.typed = text
            field.placeholderString = text.isEmpty ? placeholder : nil
            strip.set(prompt: prompt, items: shown, query: text, hint: false, icon: icon,
                      empty: quiet ? "" : picking && !text.isEmpty ? "↩ \(text)" : "no match")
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
        strip.makeRoom(for: field.stringValue.isEmpty ? field.placeholderString ?? "" : field.stringValue + strip.completion)
        let h = ceil((field.font?.ascender ?? 12) - (field.font?.descender ?? -3)) + 2
        field.frame = NSRect(x: strip.fieldX, y: ((strip.bounds.height - h) / 2).rounded(), width: strip.fieldWidth, height: h)
    }

    private func speak() {
        if let a = argumentFor, shownValues.isEmpty { Access.announce("\(a.item.title), type the \(a.item.script?.arguments.first?.placeholder ?? "argument")"); return }
        guard strip.selected < shown.count else {
            Access.announce(field.stringValue.isEmpty ? "Type to search" : "No match")
            return
        }
        Access.announce("\(strip.looks[strip.selected].spoken), \(strip.selected + 1) of \(shown.count)")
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

    /// ⌘↩ brings the chosen window here; ⌘1…⌘9 run the match with that number.
    func key(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard mods == .command, argumentFor == nil else { return false }
        if event.keyCode == 36 || event.keyCode == 76 {               // return, enter
            guard !picking, strip.selected < shown.count, case .window = shown[strip.selected].kind else {
                NSSound.beep(); return true
            }
            Log.info("bar menu: bring \(Self.logLine(shown[strip.selected]).dropFirst("bar menu: ".count)) here")
            finish(.bring(shown[strip.selected]))
            return true
        }
        if let c = event.charactersIgnoringModifiers, let n = Int(c), (1...9).contains(n) {
            let i = strip.firstVisible + n - 1
            guard i < shown.count else { NSSound.beep(); return true }
            strip.showNumbers = false
            choose(i)
            return true
        }
        return false
    }

    /// As if typed (tests).
    func type(_ text: String) {
        field.stringValue = text
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    func controlTextDidChange(_ obj: Notification) {
        if oneKey, let c = field.stringValue.first { finish(.text(String(c))); return }
        refilter()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.insertTab(_:)), #selector(NSResponder.moveDown(_:)):
            // Typing an argument: ← → move the caret; tab and ↓ go through its choices.
            if argumentFor != nil, sel == #selector(NSResponder.moveRight(_:)) || shownValues.isEmpty { return sel == #selector(NSResponder.insertTab(_:)) }
            if argumentFor == nil, !picking, shown.isEmpty, field.stringValue.allSatisfy(\.isWhitespace) {
                browsing = true; refilter(); return true
            }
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
    var onKey: ((NSEvent) -> Bool)?
    var onModifiers: ((NSEvent.ModifierFlags) -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey?(event) == true || super.performKeyEquivalent(with: event)
    }
    override func flagsChanged(with event: NSEvent) {
        onModifiers?(event.modifierFlags)
        super.flagsChanged(with: event)
    }
    override func orderOut(_ sender: Any?) {
        onModifiers?([])
        super.orderOut(sender)
    }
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

/// The prompt and the matches, drawn like the bar's own text: the chosen one
/// in the pill the bar gives the workspace you're in.
final class MenuStrip: NSView {
    var font = NSFont.menuBarFont(ofSize: 13)
    var solid = false
    var onPick: ((Int) -> Void)?
    private(set) var selected = 0
    private(set) var looks: [Launcher.Look] = []
    private var prompt = ""
    private var items: [Launcher.Item] = []
    private var hint = false
    private var empty = ""
    private var first = 0
    /// The first match in sight: ⌘1 runs it.
    var firstVisible: Int { first }
    /// While ⌘ is down: 1…9 on the matches in sight.
    var showNumbers = false { didSet { if showNumbers != oldValue { needsDisplay = true } } }
    /// What you typed, and the grey rest of the first match's name after it.
    var typed = ""
    var completion = ""
    private var icon: (Launcher.Item) -> NSImage? = { _ in nil }
    private(set) var hits: [(CGRect, Int)] = []

    private let edge: CGFloat = 8
    private let pad: CGFloat = 8
    /// Between the parts of a match.
    private let part: CGFloat = 6
    private let between: CGFloat = 4
    var fieldX: CGFloat { edge + promptWidth + 6 }
    private(set) var fieldWidth: CGFloat = 0
    private var promptWidth: CGFloat { prompt.isEmpty ? ceil(font.pointSize) : textWidth(prompt + " ›") }
    private var badgeFont: NSFont { .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2.5), weight: .medium) }
    private var countFont: NSFont { .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 1.5), weight: .regular) }

    private func textWidth(_ s: String, _ f: NSFont? = nil) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f ?? font]).width) }

    /// The field is as wide as what's in it needs, in steps: the matches stand
    /// right beside it and don't move at every letter.
    func makeRoom(for text: String) {
        let step = (font.pointSize * 4).rounded()
        let wanted = max(1, ((textWidth(text) + 8) / step).rounded(.up)) * step
        fieldWidth = min(wanted, max(step, (bounds.width * 0.4).rounded()))
        needsDisplay = true
    }

    func set(prompt: String, items: [Launcher.Item], query: String, hint: Bool,
             icon: @escaping (Launcher.Item) -> NSImage?, empty: String = "no match") {
        self.prompt = prompt; self.items = items; self.selected = 0
        self.hint = hint; self.icon = icon; self.empty = empty
        looks = Launcher.looks(items, query: query)
        if hint { looks = looks.map { .init(name: "↩ " + $0.name) } }
        first = 0
        needsDisplay = true
    }

    func move(_ by: Int) {
        guard !items.isEmpty else { return }
        selected = (selected + by + items.count) % items.count
        needsDisplay = true
    }

    private func badgeWidth(_ s: String) -> CGFloat { max(textWidth(s, badgeFont) + 7, font.pointSize + 2) }

    private func width(_ i: Int) -> CGFloat {
        let l = looks[i]
        var w = 2 * pad + textWidth(l.name)
        if icon(items[i]) != nil { w += font.pointSize + 1 + part }
        if let v = l.verb { w += textWidth(v + " ") }
        if let t = l.title { w += part + textWidth(t) }
        if let b = l.badge { w += part + badgeWidth(b) }
        return w
    }

    override func draw(_ dirtyRect: NSRect) {
        if solid { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
        hits = []
        let midY = bounds.midY
        func text(_ s: String, at x: CGFloat, _ color: NSColor, _ f: NSFont? = nil, letters: [Int] = []) {
            let f = f ?? font
            let a = NSMutableAttributedString(string: s, attributes: [.font: f, .foregroundColor: color])
            let chars = Array(s)
            for i in letters where i < chars.count {
                let at = (String(chars[..<i]) as NSString).length
                a.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: color],
                                range: NSRange(location: at, length: (String(chars[i]) as NSString).length))
            }
            a.draw(at: CGPoint(x: x, y: (midY - (f.ascender - f.descender) / 2).rounded()))
        }
        func symbol(_ img: NSImage, in r: CGRect, _ color: NSColor) {
            let tinted = NSImage(size: img.size, flipped: false) { r in
                img.draw(in: r); color.set(); r.fill(using: .sourceIn); return true
            }
            tinted.draw(in: r)
        }
        if prompt.isEmpty {
            let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
            if let img = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")?.withSymbolConfiguration(config) {
                let s = img.size
                symbol(img, in: CGRect(x: edge + (promptWidth - s.width) / 2, y: (midY - s.height / 2).rounded(), width: s.width, height: s.height),
                       .secondaryLabelColor)
            }
        } else {
            text(prompt + " ›", at: edge, .secondaryLabelColor)
        }

        if !completion.isEmpty, selected == 0 {
            // Inside the field, after what you typed: the rest of the first match.
            text(completion, at: fieldX + 2 + textWidth(typed) - 0.5, .tertiaryLabelColor)
        }
        let start = fieldX + fieldWidth + 4
        var end = bounds.width - edge
        guard !items.isEmpty else { text(empty, at: start + pad, .secondaryLabelColor); return }
        if items.count > 1 {
            // Where you are in them; room for the widest number, so nothing moves.
            let count = "\(selected + 1) of \(items.count)"
            text(count, at: end - textWidth(count, countFont), .secondaryLabelColor, countFont)
            end -= textWidth("\(items.count) of \(items.count)", countFont) + 12
        }

        // Like dmenu: the matches page along so the chosen one is always in sight.
        if selected < first { first = selected }
        while first < selected {
            if start + (first...selected).reduce(-between, { $0 + width($1) + between }) <= end { break }
            first += 1
        }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        var x = start
        for i in first..<items.count {
            var w = width(i)
            if x + w > end {
                guard i == first, end - x > 40 else { break }      // the chosen one shows, cut off if need be
                w = end - x
            }
            let r = CGRect(x: x, y: 3, width: w, height: bounds.height - 6)
            let on = i == selected
            if on {
                NSColor.labelColor.withAlphaComponent(0.9).setFill()
                NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            }
            let cutOut: NSColor = dark ? .black : .white
            let main = on ? cutOut.withAlphaComponent(dark ? 0.85 : 1) : NSColor.labelColor
            let dim = on ? cutOut.withAlphaComponent(dark ? 0.6 : 0.75) : NSColor.secondaryLabelColor
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: r.insetBy(dx: w < width(i) ? pad / 2 : 0, dy: 0)).addClip()
            let l = looks[i]
            var tx = x + pad
            if let img = icon(items[i]) {
                let s = font.pointSize + 1
                let ir = CGRect(x: tx, y: (midY - s / 2).rounded(), width: s, height: s)
                if img.isTemplate { symbol(img, in: ir, dim) } else { img.draw(in: ir) }
                tx += s + part
            }
            if let v = l.verb { text(v, at: tx, dim); tx += textWidth(v + " ") }
            text(l.name, at: tx, main, letters: l.nameLetters)
            tx += textWidth(l.name)
            if let t = l.title { text(t, at: tx + part, dim, letters: l.titleLetters); tx += part + textWidth(t) }
            if let b = l.badge {
                let bw = badgeWidth(b), bh = font.pointSize + 2
                let box = CGRect(x: tx + part, y: (midY - bh / 2).rounded(), width: bw, height: bh)
                let outline = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5)
                outline.lineWidth = 1
                dim.withAlphaComponent(dim.alphaComponent * 0.6).setStroke()
                outline.stroke()
                text(b, at: box.midX - textWidth(b, badgeFont) / 2, dim, badgeFont)
            }
            NSGraphicsContext.restoreGraphicsState()
            if showNumbers, i - first < 9 {
                // ⌘ held: which number runs it.
                let n = "\(i - first + 1)" as NSString
                let f = NSFont.monospacedDigitSystemFont(ofSize: max(8, font.pointSize * 0.62), weight: .semibold)
                n.draw(at: CGPoint(x: r.minX + 1.5, y: r.maxY - f.ascender + 1), withAttributes: [.font: f, .foregroundColor: dim])
            }
            hits.append((r, i))
            x += w + between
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
        view.solid = host.fill == .solid
        effect.isHidden = host.fill == .solid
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
    var solid = false
    var onClick: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        if solid { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
        let a: [NSAttributedString.Key: Any] = [.font: font]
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
