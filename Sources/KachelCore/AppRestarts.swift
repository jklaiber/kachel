import Foundation

/// Windows of apps that quit, so their windows go back to their places when
/// the app comes back by itself: an update, a crash, a restart overnight.
///
/// A window only goes back when its app is a new process (an app that keeps
/// running and opens a new window opens it where you are), and only
///  - within `quick` seconds of closing (an update or a crash restarts at once), or
///  - when the Mac slept or locked after it closed (restarted while you were away).
///
/// A window that closed in front of you never goes back: you closed it, or its
/// app was still starting. Its next one opens where you are, in sight.
public struct AppRestarts {
    public struct Closed: Equatable {
        public var window: RememberedWindow
        public var pid: Int32
        public var at: Date
        /// Its workspace was showing, and you were there.
        public var inSight: Bool
    }

    public private(set) var closed: [Closed] = []
    public var quick: TimeInterval = 30
    /// Longer than that away, it's a new day: windows open where you are.
    public var longest: TimeInterval = 16 * 3600
    /// About the most it keeps (up to a quarter more between trims): closing
    /// windows all day without opening any mustn't make it grow. The newest stay.
    public var most = 300

    public init() {}

    public mutating func windowClosed(_ w: RememberedWindow, pid: Int32, at: Date, inSight: Bool = false) {
        closed.append(Closed(window: w, pid: pid, at: at, inSight: inSight))
        // Trimmed now and then, a quarter at a time, not on every close.
        if closed.count > most + most / 4 {
            closed.removeAll { at.timeIntervalSince($0.at) > longest }
            if closed.count > most { closed.removeFirst(closed.count - most) }
        }
    }

    /// You opened the app yourself (from the menu): it opens where you are.
    public mutating func forget(bundleID: String) {
        closed.removeAll { $0.window.bundleID == bundleID }
    }

    /// A new window of a running app.
    public struct Candidate {
        public var window: WindowMemory.Candidate
        public var pid: Int32
        public init(_ window: WindowMemory.Candidate, pid: Int32) {
            self.window = window
            self.pid = pid
        }
    }

    /// Which of these new windows go back where a closed window of their app
    /// was. `away`: when the Mac last went to sleep or locked.
    public mutating func take(_ windows: [Candidate], now: Date, away: Date?) -> [WindowID: RememberedWindow] {
        closed.removeAll { c in
            let age = now.timeIntervalSince(c.at)
            let awaySince = away.map { $0 >= c.at.addingTimeInterval(-quick) } ?? false
            return age > longest || (age > quick && !awaySince)
        }
        guard !closed.isEmpty, !windows.isEmpty else { return [:] }
        var result: [WindowID: RememberedWindow] = [:]
        for (bundleID, group) in Dictionary(grouping: windows, by: \.window.bundleID) {
            let pids = Set(group.map(\.pid))
            // Only what a process that's gone left behind.
            // Those closed in sight are matched too, so that a new window of
            // theirs isn't taken for one that was elsewhere.
            let left = closed.filter { $0.window.bundleID == bundleID && !pids.contains($0.pid) }
            var memory = left.map(\.window)
            guard !memory.isEmpty else { continue }
            let before = memory
            let found = WindowMemory.match(group.map(\.window), in: &memory)
            guard !found.isEmpty else { continue }
            // Take out exactly the ones used.
            var used = before
            for m in memory { if let i = used.firstIndex(of: m) { used.remove(at: i) } }
            for u in used {
                if let i = closed.firstIndex(where: { $0.window == u && !pids.contains($0.pid) }) { closed.remove(at: i) }
            }
            result.merge(found.filter { _, m in !left.contains { $0.inSight && $0.window == m } }) { a, _ in a }
        }
        return result
    }
}
