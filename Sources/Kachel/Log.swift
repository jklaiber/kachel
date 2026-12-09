import CryptoKit
import Foundation

/// Appends to ~/Library/Logs/Kachel.log (and the unified log), so there is
/// always something to look at when "nothing works".
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Kachel.log")
    /// The log before: past `maxSize` the log starts over, and the old one
    /// is kept here (one only), so it never grows without end.
    static var oldURL: URL { url.deletingLastPathComponent().appendingPathComponent("Kachel.old.log") }
    static let maxSize = 5_000_000

    /// `log: verbose`: `detail` lines are written too.
    static var verbose = false

    private static let lock = NSLock()
    private static var handle: FileHandle?
    private static var opened = false
    private static var writes = 0

    // Append mode: Kachel, its watchdog and a second copy handing a link
    // over all write here; each line goes to the end, none overwrites another.
    private static func openFile() -> FileHandle? {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        return fd >= 0 ? FileHandle(fileDescriptor: fd, closeOnDealloc: true) : nil
    }

    /// Moves `file` to `old` (replacing it) once it's bigger than `limit`.
    @discardableResult
    static func rotate(_ file: URL, to old: URL, over limit: Int) -> Bool {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int,
              size > limit else { return false }
        try? FileManager.default.removeItem(at: old)
        return (try? FileManager.default.moveItem(at: file, to: old)) != nil
    }

    /// Is `handle` still the file at `url`? (Another Kachel process, like the
    /// watchdog, may have started a new log.)
    private static func stillCurrent(_ handle: FileHandle) -> Bool {
        var a = stat(), b = stat()
        guard fstat(handle.fileDescriptor, &a) == 0, stat(url.path, &b) == 0 else { return false }
        return a.st_ino == b.st_ino && a.st_dev == b.st_dev
    }

    private static func write(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        if !opened {
            opened = true
            rotate(url, to: oldURL, over: maxSize)
            handle = openFile()
        } else {
            writes += 1
            if writes % 500 == 0, rotate(url, to: oldURL, over: maxSize) || handle.map(stillCurrent) == false {
                handle = openFile()
            }
        }
        handle?.write(line.data(using: .utf8)!)
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// A window title as it may appear in the log: never the text itself
    /// (mail subjects, document and customer names), but a tag that's the
    /// same for the same title during this run, so a window can be followed:
    /// `title #3fa2 (23 chars)`. The tag comes from a key made at launch, so
    /// it can't be traced back to the title by trying titles.
    static func title(_ t: String) -> String {
        guard !t.isEmpty else { return "no title" }
        let digest = HMAC<SHA256>.authenticationCode(for: Data(t.utf8), using: titleKey)
        return "title #" + digest.prefix(2).map { String(format: "%02x", $0) }.joined() + " (\(t.count) chars)"
    }
    private static let titleKey = SymmetricKey(size: .bits256)

    /// A frame for the log: "600×400 at (100, 100)".
    static func frame(_ r: CGRect?) -> String {
        guard let r else { return "no frame" }
        return "\(Int(r.width))×\(Int(r.height)) at (\(Int(r.minX)), \(Int(r.minY)))"
    }

    /// Tests turn it off: they must not write into your log.
    static var enabled = true

    /// Tests: lines go here instead of the file.
    static var sink: ((String) -> Void)?

    static func info(_ message: String) {
        // Your user name is in every path: write ~ instead.
        let message = message.replacingOccurrences(of: home, with: "~")
        if let sink { sink(message); return }
        guard enabled else { return }
        NSLog("Kachel: %@", message)
        write("\(stamp.string(from: Date()))  \(message)\n")
    }

    /// What Kachel does itself, in detail: only with `log: verbose`.
    static func detail(_ message: @autoclosure () -> String) {
        guard verbose else { return }
        info(message())
    }
}
