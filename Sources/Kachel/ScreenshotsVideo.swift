import AppKit
import AVFoundation
import KachelCore

/// `Kachel --render-video <file.mp4>`: a short demo, drawn like the README
/// images: Kachel's real bar, bar menu and layouts, with made-up windows.
/// Windows snap into place, because that's what Kachel does.
extension Screenshots {
    static let videoSize = NSSize(width: 1280, height: 720)     // points; 1920×1080 pixels
    static let videoScale: CGFloat = 1.5
    static let fps = 30
    static let posterTime = 4.8      // three windows, tiled

    enum App: String {
        case terminal = "Terminal", safari = "Safari", notes = "Notes", mail = "Mail", code = "Xcode", music = "Music"
        var title: String {
            switch self {
            case .terminal: return "kachel — zsh"
            case .safari: return "Kachel: tiling for macOS"
            case .notes: return "Ideas for the weekend"
            case .mail: return "Inbox — 3 unread"
            case .code: return "Layout.swift"
            case .music: return "Now Playing"
            }
        }
    }

    /// What one display shows.
    struct Desk {
        var workspace = 1
        var windows: [App]
        var layout: LayoutKind = .tall
        var focus = 0
        /// The workspace on the other display, if there is one.
        var other: Int?
        var current = true
        /// The bar menu is open, with this typed.
        var query: String?
        var occupied: Set<Int> = [1, 2, 3]
        var size = NSSize(width: 1200, height: 675)
    }

    enum Scene {
        case title, end
        case one(Desk)
        /// Close up on the left end of its bar.
        case bar(Desk)
        case two(Desk, Desk)
        /// A single display of its own shape, with its name under it.
        case named(String, Desk, width: CGFloat)
    }

    struct Shot {
        var seconds: Double
        var caption: String
        var keys: [String] = []
        var scene: Scene
    }

    static let story: [Shot] = {
        let three: [App] = [.terminal, .safari, .notes]
        func ws1(_ n: Int, _ l: LayoutKind = .tall, focus: Int? = nil) -> Desk {
            Desk(windows: Array(three.prefix(n)), layout: l, focus: focus ?? n - 1)
        }
        let ws2 = Desk(workspace: 2, windows: [.mail, .music], focus: 0)
        let ws3 = Desk(workspace: 3, windows: [.code, .terminal], layout: .tall, focus: 0)
        func menu(_ q: String) -> Desk { var d = ws1(3, focus: 0); d.query = q; return d }
        func pair(left: Desk, right: Desk) -> Scene {
            var l = left, r = right
            l.other = right.workspace; r.other = left.workspace; r.current = false
            return .two(l, r)
        }
        let four: [App] = [.terminal, .safari, .code, .notes]
        let laptop = Desk(workspace: 9, windows: four, layout: .full, focus: 0, occupied: [1, 2, 3, 9], size: NSSize(width: 960, height: 600))
        let wide = Desk(workspace: 9, windows: four, layout: .column, focus: 0, occupied: [1, 2, 3, 9], size: NSSize(width: 1480, height: 620))
        return [
            Shot(seconds: 2.0, caption: "", scene: .title),
            Shot(seconds: 1.0, caption: "Open a window. It tiles itself.", scene: .one(ws1(1))),
            Shot(seconds: 1.0, caption: "Open a window. It tiles itself.", scene: .one(ws1(2))),
            Shot(seconds: 1.5, caption: "Open a window. It tiles itself.", scene: .one(ws1(3))),
            Shot(seconds: 0.85, caption: "One shortcut, the next layout.", keys: ["⌥", "⇧", "Space"], scene: .one(ws1(3, .mirrorTall))),
            Shot(seconds: 0.85, caption: "One shortcut, the next layout.", keys: ["⌥", "⇧", "Space"], scene: .one(ws1(3, .threeColumn))),
            Shot(seconds: 0.85, caption: "One shortcut, the next layout.", keys: ["⌥", "⇧", "Space"], scene: .one(ws1(3, .column))),
            Shot(seconds: 0.85, caption: "One shortcut, the next layout.", keys: ["⌥", "⇧", "Space"], scene: .one(ws1(3, .full))),
            Shot(seconds: 1.2, caption: "One shortcut, the next layout.", keys: ["⌥", "⇧", "Space"], scene: .one(ws1(3))),
            Shot(seconds: 1.2, caption: "Nine workspaces. Switching is instant.", keys: ["⌥", "2"], scene: .one(ws2)),
            Shot(seconds: 1.2, caption: "Nine workspaces. Switching is instant.", keys: ["⌥", "3"], scene: .one(ws3)),
            Shot(seconds: 1.3, caption: "Nine workspaces. Switching is instant.", keys: ["⌥", "1"], scene: .one(ws1(3, focus: 0))),
            Shot(seconds: 1.0, caption: "The bar is a launcher, too.", keys: ["⌥", "D"], scene: .bar(menu(""))),
            Shot(seconds: 0.25, caption: "The bar is a launcher, too.", scene: .bar(menu("m"))),
            Shot(seconds: 0.2, caption: "The bar is a launcher, too.", scene: .bar(menu("ma"))),
            Shot(seconds: 1.1, caption: "The bar is a launcher, too.", scene: .bar(menu("mai"))),
            Shot(seconds: 1.4, caption: "The bar is a launcher, too.", keys: ["↩"], scene: .one(ws2)),
            Shot(seconds: 1.5, caption: "Two displays swap workspaces.", scene: pair(left: ws1(3, focus: 0), right: ws2)),
            Shot(seconds: 1.5, caption: "Two displays swap workspaces.", keys: ["⌥", "2"], scene: pair(left: ws2, right: ws1(3, focus: 0))),
            Shot(seconds: 1.5, caption: "Two displays swap workspaces.", keys: ["⌥", "1"], scene: pair(left: ws1(3, focus: 0), right: ws2)),
            Shot(seconds: 1.7, caption: "Every desk gets its own layouts.", scene: .named("MacBook", laptop, width: 800)),
            Shot(seconds: 2.0, caption: "Every desk gets its own layouts.", keys: ["Plugged in"], scene: .named("Home office", wide, width: 1180)),
            Shot(seconds: 1.5, caption: "Every desk gets its own layouts.", keys: ["Unplugged"], scene: .named("MacBook", laptop, width: 800)),
            Shot(seconds: 3.0, caption: "", scene: .end),
        ]
    }()

    // MARK: - the file

    static func renderVideo(to url: URL) throws {
        NSApp.appearance = dark
        try? FileManager.default.removeItem(at: url)
        let w = Int(videoSize.width * videoScale), h = Int(videoSize.height * videoScale)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 700_000, AVVideoMaxKeyFrameIntervalKey: fps * 10,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let total = Int((story.reduce(0) { $0 + $1.seconds } * Double(fps)).rounded())
        var scenes: [String: CGImage] = [:]
        for n in 0..<total {
            try autoreleasepool {
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                    Thread.sleep(forTimeInterval: 0.002)
                }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
                guard let buffer else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(buffer, [])
                let cg = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                cg.scaleBy(x: videoScale, y: videoScale)
                inContext(cg) { drawFrame(at: Double(n) / Double(fps), scenes: &scenes) }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) {
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if let e = writer.error { throw e }
        // A still for the player, and one with a play button for pages that
        // can't play it (the README on GitHub).
        let base = url.deletingPathExtension().path
        for (name, button) in [("poster", false), ("play", true)] {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = videoSize
            let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
            inContext(cg) {
                drawFrame(at: posterTime, scenes: &scenes)
                if button { playButton() }
            }
            let still = URL(fileURLWithPath: "\(base)-\(name).jpg")
            try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!.write(to: still)
            print("wrote \(still.path)")
        }
        print("wrote \(url.path): \(total) frames, \(Double(total) / Double(fps)) s")
    }

    private static func inContext(_ cg: CGContext, _ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        dark.performAsCurrentDrawingAppearance(draw)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - a frame

    static func drawFrame(at t: Double, scenes: inout [String: CGImage]) {
        var i = 0, start = 0.0
        while i < story.count - 1, t >= start + story[i].seconds { start += story[i].seconds; i += 1 }
        let shot = story[i], into = t - start
        let full = NSRect(origin: .zero, size: videoSize)

        // The key goes down first, then the screen changes.
        let pressing = !shot.keys.isEmpty && into < 0.2 && i > 0
        func picture(_ k: Int) -> CGImage {
            let id = "\(k)"
            if let p = scenes[id] { return p }
            let w = Int(videoSize.width * videoScale), h = Int(videoSize.height * videoScale)
            let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            cg.scaleBy(x: videoScale, y: videoScale)
            inContext(cg) { drawScene(story[k].scene) }
            let p = cg.makeImage()!
            scenes[id] = p
            return p
        }
        let cg = NSGraphicsContext.current!.cgContext
        cg.draw(picture(pressing ? i - 1 : i), in: full)

        // Title and end card fade; everything else cuts.
        func isCard(_ k: Int) -> Bool { if case .title = story[k].scene { return true }; if case .end = story[k].scene { return true }; return false }
        if i > 0, isCard(i) || isCard(i - 1), into < 0.35 {
            cg.saveGState()
            cg.setAlpha(1 - into / 0.35)
            cg.draw(picture(i - 1), in: full)
            cg.restoreGState()
        }

        if !shot.caption.isEmpty {
            var first = i, since = into
            while first > 0, story[first - 1].caption == shot.caption { first -= 1; since += story[first].seconds }
            write(shot.caption, at: NSPoint(x: 104, y: 720 - 66), size: 32, weight: .bold, color: .white.withAlphaComponent(min(1, since / 0.25)))
        }
        if !shot.keys.isEmpty {
            // Down for a moment, then up again; gone at the end of the shot.
            let alpha = min(1, into / 0.06) * min(1, max(0, (shot.seconds - into) / 0.15))
            keycaps(shot.keys, right: 1176, y: 720 - 72, down: into < 0.28, alpha: alpha)
        }
    }

    static func playButton() {
        let c = NSPoint(x: videoSize.width / 2, y: videoSize.height / 2 - 38), r: CGFloat = 64
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5); shadow.shadowBlurRadius = 30
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let triangle = NSBezierPath()
        triangle.move(to: NSPoint(x: c.x - 18, y: c.y + 30))
        triangle.line(to: NSPoint(x: c.x + 34, y: c.y))
        triangle.line(to: NSPoint(x: c.x - 18, y: c.y - 30))
        triangle.close()
        NSColor(srgbRed: 0x1D / 255, green: 0x7D / 255, blue: 0x5F / 255, alpha: 1).setFill()
        triangle.fill()
    }

    static func backdrop() {
        NSGradient(starting: NSColor(srgbRed: 0.047, green: 0.082, blue: 0.07, alpha: 1),
                   ending: NSColor(srgbRed: 0.08, green: 0.21, blue: 0.17, alpha: 1))!
            .draw(in: NSRect(origin: .zero, size: videoSize), angle: 20)
    }

    static func drawScene(_ scene: Scene) {
        backdrop()
        let green = NSColor(srgbRed: 0.32, green: 0.79, blue: 0.63, alpha: 1)
        let mid = videoSize.width / 2
        func icon(_ side: CGFloat, y: CGFloat) {
            NSImage(contentsOf: URL(fileURLWithPath: "docs/images/icon.svg"))?.draw(in: NSRect(x: mid - side / 2, y: y, width: side, height: side))
        }
        switch scene {
        case .title:
            icon(150, y: 440)
            write("Every window", at: NSPoint(x: mid, y: 318), size: 84, weight: .bold, color: .white, centered: true)
            write("in its place.", at: NSPoint(x: mid, y: 224), size: 84, weight: .bold, color: green, centered: true)
            write("Kachel, a tiling window manager for macOS", at: NSPoint(x: mid, y: 140), size: 30, weight: .medium,
                  color: .white.withAlphaComponent(0.75), centered: true)
        case .end:
            icon(130, y: 500)
            write("Kachel", at: NSPoint(x: mid, y: 400), size: 72, weight: .bold, color: .white, centered: true)
            write("kachel.app", at: NSPoint(x: mid, y: 338), size: 36, weight: .semibold, color: green, centered: true)
            let command = "brew install --cask jklaiber/tap/kachel"
            let font = NSFont.monospacedSystemFont(ofSize: 26, weight: .medium)
            let w = (command as NSString).size(withAttributes: [.font: font]).width + 64
            let box = NSBezierPath(roundedRect: NSRect(x: mid - w / 2, y: 222, width: w, height: 66), xRadius: 18, yRadius: 18)
            NSColor.white.withAlphaComponent(0.09).setFill(); box.fill()
            (command as NSString).draw(at: NSPoint(x: mid - w / 2 + 32, y: 239), withAttributes: [.font: font, .foregroundColor: NSColor.white])
            write("Free and open source · macOS 26", at: NSPoint(x: mid, y: 150), size: 24, weight: .medium,
                  color: .white.withAlphaComponent(0.65), centered: true)
        case .one(let d):
            desk(d, in: NSRect(x: 104, y: 20, width: 1072, height: 603))
        case .bar(let d):
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: NSRect(x: 104, y: 20, width: 1072, height: 603), xRadius: 14, yRadius: 14).addClip()
            desk(d, in: NSRect(x: 104, y: 20, width: 1728, height: 972))
            NSGraphicsContext.restoreGraphicsState()
        case .two(let l, let r):
            for (d, x, name) in [(l, 50.0, "Display 1"), (r, 655.0, "Display 2")] {
                desk(d, in: NSRect(x: x, y: 195, width: 575, height: 575 * d.size.height / d.size.width))
                write(name, at: NSPoint(x: x + 287.5, y: 142), size: 22, weight: .semibold,
                      color: .white.withAlphaComponent(d.current ? 0.95 : 0.55), centered: true)
            }
        case .named(let name, let d, let width):
            let height = width * d.size.height / d.size.width
            desk(d, in: NSRect(x: mid - width / 2, y: 340 - height / 2 + 14, width: width, height: height))
            write(name, at: NSPoint(x: mid, y: 340 - height / 2 - 32), size: 24, weight: .semibold, color: .white, centered: true)
        }
    }

    // MARK: - a display

    /// A whole display, drawn at its own size and scaled into `frame`.
    static func desk(_ d: Desk, in frame: NSRect) {
        let cg = NSGraphicsContext.current!.cgContext
        let outline = NSBezierPath(roundedRect: frame, xRadius: 14, yRadius: 14)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5); shadow.shadowBlurRadius = 45; shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.set(); NSColor.black.setFill(); outline.fill()
        NSGraphicsContext.restoreGraphicsState()

        cg.saveGState()
        outline.addClip()
        cg.translateBy(x: frame.minX, y: frame.minY)
        cg.scaleBy(x: frame.width / d.size.width, y: frame.width / d.size.width)
        cg.saveGState()
        cg.scaleBy(x: d.size.width / 1200, y: d.size.height / 750)
        wallpaper(NSRect(x: 0, y: 0, width: 1200, height: 750))
        cg.restoreGState()

        let barH: CGFloat = 30, menuH: CGFloat = 24
        menuBar(width: d.size.width, top: d.size.height, app: d.windows[d.focus].rawValue)
        // Kachel's own layout; it counts from the top, like the display does.
        let area = CGRect(x: 0, y: menuH, width: d.size.width, height: d.size.height - menuH - barH)
        let rects = Layout.tile(d.layout, count: d.windows.count, in: area, nMaster: 1, ratio: 0.55, gap: 8)
            .map { NSRect(x: $0.minX, y: d.size.height - $0.maxY, width: $0.width, height: $0.height) }
        for (i, app) in d.windows.enumerated() where d.layout != .full || i == d.focus { draw(app, in: rects[i]) }
        if d.current { focusBorder(around: rects[d.focus]) }

        if let q = d.query {
            barMenu(query: q, width: d.size.width, height: barH, y: 0)
        } else {
            var c = Bar.Content()
            c.tags = (1...9).map { i in
                Bar.Tag(name: "\(i)", active: d.current ? i == d.workspace : i == d.other, visible: i == d.workspace || i == d.other,
                        hasWindows: d.occupied.contains(i))
            }
            c.layout = d.layout.rawValue
            c.layoutKind = d.layout
            c.isFullLayout = d.layout == .full
            c.title = d.windows[d.focus].title
            c.isCurrentScreen = d.current
            bar(width: d.size.width, height: barH, at: .zero, content: c, right: [.network, .cpu, .memory, .date, .clock])
        }
        cg.restoreGState()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        outline.lineWidth = 1; outline.stroke()
    }

    // MARK: - made-up apps

    static func draw(_ app: App, in r: NSRect) {
        switch app {
        case .terminal:
            window(r, title: app.title, kind: .terminal([("~/kachel", "swift test"), ("", "Executed 536 tests, with 0 failures"),
                                                        ("~/kachel", "git status --short"), ("~/kachel", "git push"), ("", "Everything up-to-date"), ("~/kachel", "")]))
        case .notes:
            window(r, title: app.title, kind: .notes)
        case .safari:
            window(r, title: app.title, kind: .custom { c in
                NSColor.white.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: NSRect(x: c.minX, y: c.maxY - 22, width: c.width, height: 24), xRadius: 12, yRadius: 12).fill()
                write("kachel.app", at: NSPoint(x: c.midX, y: c.maxY - 19), size: 12, weight: .medium, color: .secondaryLabelColor, centered: true)
                write("Every window", at: NSPoint(x: c.minX, y: c.maxY - 78), size: 30, weight: .bold, color: .white)
                write("in its place.", at: NSPoint(x: c.minX, y: c.maxY - 112), size: 30, weight: .bold,
                      color: NSColor(srgbRed: 0.32, green: 0.79, blue: 0.63, alpha: 1))
                bars(in: NSRect(x: c.minX, y: c.minY, width: c.width, height: c.height - 122), count: 7)
            })
        case .mail:
            window(r, title: app.title, kind: .custom { c in
                for (i, who) in ["Robin", "Build server", "Alex", "Newsletter", "Kim", "Calendar", "Sam"].enumerated() {
                    let y = c.maxY - 26 - CGFloat(i) * 62
                    guard y - 30 > c.minY else { break }
                    if i < 3 { NSColor.systemBlue.setFill(); NSBezierPath(ovalIn: NSRect(x: c.minX, y: y + 4, width: 9, height: 9)).fill() }
                    write(who, at: NSPoint(x: c.minX + 20, y: y), size: 14, weight: .semibold, color: .white)
                    NSColor.white.withAlphaComponent(0.12).setFill()
                    NSBezierPath(roundedRect: NSRect(x: c.minX + 20, y: y - 18, width: (c.width - 20) * [0.8, 0.62, 0.9, 0.7][i % 4], height: 8),
                                 xRadius: 4, yRadius: 4).fill()
                }
            })
        case .music:
            window(r, title: app.title, kind: .custom { c in
                let side = min(c.width * 0.6, c.height * 0.5, 260)
                let art = NSRect(x: c.midX - side / 2, y: c.midY - side / 2 + 40, width: side, height: side)
                NSGradient(starting: .systemPink, ending: .systemPurple)!.draw(in: NSBezierPath(roundedRect: art, xRadius: 16, yRadius: 16), angle: -60)
                let track = NSRect(x: art.minX, y: art.minY - 48, width: side, height: 5)
                NSColor.white.withAlphaComponent(0.18).setFill(); NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
                NSColor.white.setFill()
                NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: side * 0.4, height: 5), xRadius: 2.5, yRadius: 2.5).fill()
            })
        case .code:
            window(r, title: app.title, kind: .custom { c in
                let colors: [NSColor] = [.systemPink, .systemTeal, .white.withAlphaComponent(0.55), .systemPurple, .systemGreen]
                let lines: [(CGFloat, [CGFloat])] = [(0, [50, 90, 60]), (1, [40, 120]), (1, [70, 50, 110]), (2, [60, 140]), (2, [90, 40, 70]), (1, [30]),
                                                     (1, [40, 80, 50]), (2, [120, 60]), (3, [50, 100]), (2, [30]), (1, [60, 130]), (0, [20]),
                                                     (0, [50, 70]), (1, [80, 60, 40]), (1, [110, 50]), (0, [20])]
                for (i, line) in lines.enumerated() {
                    let y = c.maxY - 22 - CGFloat(i) * 25
                    guard y > c.minY else { break }
                    var x = c.minX + line.0 * 24
                    for (j, w) in line.1.enumerated() where x + w < c.maxX {
                        colors[(i + j * 2) % colors.count].withAlphaComponent(0.6).setFill()
                        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: 9), xRadius: 4.5, yRadius: 4.5).fill()
                        x += w + 10
                    }
                }
            })
        }
    }

    // MARK: - text and keys

    static func write(_ s: String, at p: NSPoint, size: CGFloat, weight: NSFont.Weight, color: NSColor, centered: Bool = false) {
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
                                                .kern: size >= 28 ? -size * 0.025 : 0]
        let w = centered ? (s as NSString).size(withAttributes: a).width : 0
        (s as NSString).draw(at: NSPoint(x: p.x - w / 2, y: p.y), withAttributes: a)
    }

    /// Keys as they're pressed, ending at `right`.
    static func keycaps(_ keys: [String], right: CGFloat, y: CGFloat, down: Bool, alpha: Double) {
        let cg = NSGraphicsContext.current!.cgContext
        cg.saveGState()
        cg.setAlpha(alpha)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        let font = NSFont.systemFont(ofSize: 25, weight: .semibold)
        let widths = keys.map { max(52, ($0 as NSString).size(withAttributes: [.font: font]).width + 34) }
        var x = right - widths.reduce(0, +) - CGFloat(keys.count - 1) * 9
        for (k, w) in zip(keys, widths) {
            let lift: CGFloat = down ? 0 : 4
            NSColor(white: 0.55, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: 48), xRadius: 12, yRadius: 12).fill()
            (down ? NSColor(srgbRed: 0.32, green: 0.79, blue: 0.63, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y + lift, width: w, height: 48), xRadius: 12, yRadius: 12).fill()
            let size = (k as NSString).size(withAttributes: [.font: font])
            (k as NSString).draw(at: NSPoint(x: x + (w - size.width) / 2, y: y + lift + (48 - size.height) / 2),
                                 withAttributes: [.font: font, .foregroundColor: NSColor(white: 0.1, alpha: 1)])
            x += w + 9
        }
        cg.endTransparencyLayer()
        cg.restoreGState()
    }
}
