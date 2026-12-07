import Foundation

/// The `kachel` command: talks to the running Kachel over a Unix socket that
/// only your user can open (~/Library/Application Support/Kachel/kachel.sock).
///
///   kachel workspace 2            any command from the config's keys:
///   kachel query windows          JSON for scripts (workspaces, windows, screens)
enum Ctl {
    static let socketPath = Watchdog.dir.appendingPathComponent("kachel.sock").path

    static let usage = """
    Usage: kachel <command>

      kachel <command>              run a command, as in the config's keys:
                                    workspace 2, shift 3, focus-down, next-layout,
                                    toggle-float, scratchpad notes, reload, …
      kachel query workspaces       JSON: every workspace, its layout and windows
      kachel query windows          JSON: every managed window
      kachel query screens          JSON: every display and the workspace on it
      kachel query focused          JSON: the focused window and workspace
      kachel subscribe [events]     a JSON line on every change, until you stop it:
                                    workspace, focus, layout, windows (all if none)
      kachel menu                   open the bar menu (apps, commands, your scripts)
      … | kachel menu [-p prompt]   like dmenu: pick one of the lines in the bar;
                                    it's printed (exit 1 on esc)
      kachel settings               open Kachel's settings
      kachel version                Kachel's version (this command's and the app's)
      kachel dump                   write Kachel's state to ~/Library/Logs/Kachel.log

    All commands: https://jklaiber.github.io/kachel/keys/#all-commands
    """

    // MARK: - client

    /// Runs the command line and exits: 0 done, 1 Kachel said no, 2 not running.
    static func client(_ args: [String]) -> Never {
        if args.first == "menu", stdinHasLines { pickClient(Array(args.dropFirst())) }
        let text = args.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if text.isEmpty || ["help", "-h", "--help"].contains(text) {
            print(usage)
            exit(text.isEmpty ? 1 : 0)
        }
        if text == "version" || text == "--version" {
            print("kachel \(ownVersion)")
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, connect(fd, socketPath) else {
            FileHandle.standardError.write("kachel: Kachel isn't running (no \(socketPath))\n".data(using: .utf8)!)
            exit(2)
        }
        sendAll(fd, text + "\n")
        if text == "subscribe" || text.hasPrefix("subscribe ") { stream(fd) }
        let reply = readAll(fd)
        close(fd)
        // First line: "ok" or "error"; then the output.
        let status = reply.prefix { $0 != "\n" }
        let out = reply.drop { $0 != "\n" }.dropFirst()
        if status == "ok" {
            if !out.isEmpty { print(out, terminator: out.hasSuffix("\n") ? "" : "\n") }
            exit(0)
        }
        FileHandle.standardError.write("kachel: \(out)\n".data(using: .utf8)!)
        exit(1)
    }

    /// Lines piped in or read from a file: `kachel menu` picks from them.
    /// From a terminal (or started by an app) it opens the bar menu.
    private static var stdinHasLines: Bool {
        var st = stat()
        guard fstat(STDIN_FILENO, &st) == 0 else { return false }
        let type = st.st_mode & S_IFMT
        return type == S_IFIFO || type == S_IFREG
    }

    /// `… | kachel menu -p Call`: the lines go to the bar menu, the one you
    /// pick (or type) comes back on standard output; esc exits 1, like dmenu.
    private static func pickClient(_ args: [String]) -> Never {
        var prompt = ""
        var i = 0
        while i < args.count {
            if ["-p", "--prompt"].contains(args[i]), i + 1 < args.count { prompt = args[i + 1]; i += 2; continue }
            FileHandle.standardError.write("kachel: menu takes only -p <prompt>\n".data(using: .utf8)!)
            exit(1)
        }
        let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        guard let request = pickRequest(prompt: prompt, input: input) else { exit(1) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, connect(fd, socketPath) else {
            FileHandle.standardError.write("kachel: Kachel isn't running (no \(socketPath))\n".data(using: .utf8)!)
            exit(2)
        }
        sendAll(fd, request)
        let reply = readAll(fd)
        close(fd)
        switch pickResult(reply) {
        case .picked(let line):
            print(line)
            exit(0)
        case .none(let why):
            if !why.isEmpty { FileHandle.standardError.write("kachel: \(why)\n".data(using: .utf8)!) }
            exit(1)
        }
    }

    // MARK: `kachel menu`, both ends of it

    /// What `kachel menu` sends: its prompt and the lines it was given (empty
    /// ones and spaces around them aside).
    static func pickRequest(prompt: String, input: String) -> String? {
        let lines = input.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let json = try? JSONSerialization.data(withJSONObject: ["prompt": prompt, "lines": lines]) else { return nil }
        return "menu-pick " + json.base64EncodedString() + "\n"
    }

    /// Kachel reading it (what follows "menu-pick ").
    static func pickPayload(_ payload: String) -> (prompt: String, lines: [String])? {
        guard let data = Data(base64Encoded: payload),
              let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let lines = d["lines"] as? [String] else { return nil }
        return (d["prompt"] as? String ?? "", lines)
    }

    /// Kachel's answer: what you picked, or nothing (esc).
    static func pickReply(_ answer: String?) -> String { answer.map { "ok\n" + $0 } ?? "error\n" }

    enum PickResult: Equatable { case picked(String), none(String) }

    /// `kachel menu` reading the answer.
    static func pickResult(_ reply: String) -> PickResult {
        guard reply.hasPrefix("ok\n") else { return .none(String(reply.drop { $0 != "\n" }.dropFirst())) }
        return .picked(String(reply.dropFirst(3)))
    }

    /// Answers `kachel menu` with lines: the prompt, the lines, and what to
    /// call with the one picked (nil: esc). Set by the app.
    static var picker: ((String, [String], @escaping (String?) -> Void) -> Void)?

    /// Is a Kachel already answering on the socket? Asks for its version and
    /// waits for the answer: hanging up early would leave it answering into a
    /// closed connection. (A file left behind by one that's gone doesn't
    /// count: nobody accepts the connection.)
    static func isServed() -> Bool { send("version") != nil }

    /// One line to the running Kachel and its answer; nil when none answers.
    @discardableResult
    static func send(_ text: String) -> (ok: Bool, output: String)? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, connect(fd, socketPath) else { return nil }
        defer { close(fd) }
        sendAll(fd, text + "\n")
        let reply = readAll(fd)
        return (reply.hasPrefix("ok"), String(reply.drop { $0 != "\n" }.dropFirst()))
    }

    /// `kachel subscribe`: after "ok", every line Kachel sends goes straight
    /// to standard output, until Kachel quits (exit 0) or you stop it.
    private static func stream(_ fd: Int32) -> Never {
        let status = readLine(fd)
        guard status == "ok" else {
            let why = readAll(fd).trimmingCharacters(in: .whitespacesAndNewlines)
            FileHandle.standardError.write("kachel: \(status == "error" ? why : "no answer")\n".data(using: .utf8)!)
            exit(1)
        }
        var buf = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { exit(0) }
            var off = 0
            while off < n {
                let w = buf[off..<n].withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }
                if w <= 0 { exit(0) }       // nobody reads any more
                off += w
            }
        }
    }

    /// Homebrew's `kachel` is a symlink, so Bundle.main doesn't know the app:
    /// read the version from the app the link points into.
    private static var ownVersion: String {
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let plist = exe.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        return (NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String) ?? AppVersion.string
    }

    // MARK: - server (in Kachel)

    private static var listener: DispatchSourceRead?

    /// What `kachel subscribe` answers to.
    struct Subscriber {
        var fd: Int32
        var kinds: Set<String>
        var hangup: DispatchSourceRead
    }
    /// Owns the subscribers and writes to them, off the main thread.
    private static let events = DispatchQueue(label: "kachel.events")
    private static var subscribers: [Subscriber] = []
    static let maxSubscribers = 32
    /// How many there are, kept on the main thread for the window manager.
    static private(set) var subscribed = 0

    /// One event to everyone subscribed to its kind. Any thread.
    static func broadcast(kind: String, line: String) {
        events.async {
            for s in subscribers where s.kinds.contains(kind) {
                if !sendAll(s.fd, line + "\n") { drop(s.fd) }
            }
        }
    }

    /// On the events queue.
    private static func drop(_ fd: Int32) {
        guard let i = subscribers.firstIndex(where: { $0.fd == fd }) else { return }
        subscribers.remove(at: i).hangup.cancel()      // closes fd
        DispatchQueue.main.async { subscribed -= 1 }
    }

    /// Answer `kachel` commands. The handlers run on the main thread;
    /// `current` gives a new subscriber where things are now.
    static func listen(_ handle: @escaping (String) -> (ok: Bool, output: String),
                       current: @escaping () -> [(kind: String, line: String)] = { [] }) {
        try? FileManager.default.createDirectory(at: Watchdog.dir, withIntermediateDirectories: true)
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, bind(fd, socketPath), Darwin.listen(fd, 8) == 0 else {
            Log.info("kachel command: could not open \(socketPath): \(String(cString: strerror(errno)))")
            return
        }
        chmod(socketPath, 0o600)          // only you
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .userInitiated))
        src.setEventHandler {
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var nosig: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))
            let text = readLine(c).trimmingCharacters(in: .whitespacesAndNewlines)
            // Connected and hung up without a word: nothing to do or answer.
            if text.isEmpty { close(c); return }
            if text == "subscribe" || text.hasPrefix("subscribe ") {
                subscribe(c, text, current: current)
                return
            }
            if text.hasPrefix("menu-pick ") { pick(c, String(text.dropFirst(10))); return }
            let r = DispatchQueue.main.sync { handle(text) }
            sendAll(c, (r.ok ? "ok" : "error") + "\n" + r.output)
            close(c)
        }
        src.resume()
        listener = src
        Log.info("kachel command listening on \(socketPath)")
    }

    /// The answer waits for you to pick: the connection stays open until then.
    private static func pick(_ c: Int32, _ payload: String) {
        guard let (prompt, lines) = pickPayload(payload), let picker else {
            sendAll(c, "error\nnot a menu this Kachel understands")
            close(c)
            return
        }
        DispatchQueue.main.async {
            picker(prompt, lines) { answer in
                DispatchQueue.global(qos: .userInitiated).async {
                    sendAll(c, pickReply(answer))
                    close(c)
                }
            }
        }
    }

    private static func subscribe(_ c: Int32, _ text: String, current: @escaping () -> [(kind: String, line: String)]) {
        let asked = text.split(separator: " ").dropFirst().map(String.init)
        if let bad = asked.first(where: { !WindowManager.eventKinds.contains($0) }) {
            sendAll(c, "error\nno event \"\(bad)\"; there are \(WindowManager.eventKinds.joined(separator: ", "))")
            close(c)
            return
        }
        let kinds = Set(asked.isEmpty ? WindowManager.eventKinds : asked)
        // A reader that stops reading can hold a write up for a second at most.
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        // The state and the subscription are taken together on the main
        // thread, so no event falls between them or comes twice.
        DispatchQueue.main.sync {
            subscribed += 1                   // counted from now, so no change is missed
            let now = current().filter { kinds.contains($0.kind) }
            events.async {
                func refuse() { close(c); DispatchQueue.main.async { subscribed -= 1 } }
                guard subscribers.count < maxSubscribers else {
                    sendAll(c, "error\ntoo many subscribers (\(maxSubscribers))")
                    refuse()
                    return
                }
                guard sendAll(c, "ok\n" + now.map { $0.line + "\n" }.joined()) else { refuse(); return }
                // The other side closed: read() says 0.
                let hangup = DispatchSource.makeReadSource(fileDescriptor: c, queue: events)
                hangup.setEventHandler {
                    var b = [UInt8](repeating: 0, count: 256)
                    if read(c, &b, b.count) <= 0 { drop(c) }
                }
                hangup.setCancelHandler { close(c) }
                subscribers.append(Subscriber(fd: c, kinds: kinds, hangup: hangup))
                hangup.resume()
            }
        }
    }

    static func stopListening() {
        listener?.cancel()
        listener = nil
        unlink(socketPath)
    }

    // MARK: - socket plumbing

    private static func address(_ path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            let bytes = Array(path.utf8.prefix(buf.count - 1)) + [0]
            buf.copyBytes(from: bytes)
        }
        return addr
    }

    private static func connect(_ fd: Int32, _ path: String) -> Bool {
        var addr = address(path)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    private static func bind(_ fd: Int32, _ path: String) -> Bool {
        var addr = address(path)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    @discardableResult
    private static func sendAll(_ fd: Int32, _ text: String) -> Bool {
        var data = Array(text.utf8)
        while !data.isEmpty {
            let n = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if n <= 0 { return false }
            data.removeFirst(n)
        }
        return true
    }

    private static func readLine(_ fd: Int32) -> String {
        var out: [UInt8] = []
        var byte: UInt8 = 0
        while out.count < 8 * 1024 * 1024, read(fd, &byte, 1) == 1 {
            if byte == UInt8(ascii: "\n") { break }
            out.append(byte)
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func readAll(_ fd: Int32) -> String {
        var out: [UInt8] = []
        var buf = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            out.append(contentsOf: buf[0..<n])
        }
        return String(decoding: out, as: UTF8.self)
    }
}
