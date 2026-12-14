import AppKit
import ApplicationServices
import KachelCore

// The `kachel` command (Homebrew links it as `kachel`), or `Kachel --ctl …`.
if (CommandLine.arguments[0] as NSString).lastPathComponent == "kachel" {
    Ctl.client(Array(CommandLine.arguments.dropFirst()))
}
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--ctl" {
    Ctl.client(Array(CommandLine.arguments.dropFirst(2)))
}

// `Kachel --watchdog <pid> <bundle>`: the helper that puts windows back if
// Kachel dies (see Watchdog.swift). Nothing else of the app runs in it.
if let i = CommandLine.arguments.firstIndex(of: "--watchdog"), CommandLine.arguments.count > i + 2,
   let pid = pid_t(CommandLine.arguments[i + 1]) {
    Watchdog.run(parent: pid, bundle: CommandLine.arguments[i + 2])
}

let app = NSApplication.shared

if CommandLine.arguments.contains("--version") {
    print("Kachel \(AppVersion.string)")
    exit(0)
}

// The complete default config with all comments (config.example.yaml in the repo).
if CommandLine.arguments.contains("--print-default-config") {
    print(Settings.defaultYAML)
    exit(0)
}

// Which key combinations macOS and skhd already use (the settings window warns about these).
if CommandLine.arguments.contains("--list-taken-keys") {
    for (title, map) in [("macOS", KeyUse.macOS()), ("skhd", KeyUse.skhd())] {
        print("\(title):")
        for (chord, what) in map.sorted(by: { ShortcutList.glyphs($0.key) < ShortcutList.glyphs($1.key) }) {
            print("  \(ShortcutList.glyphs(chord).padding(toLength: 10, withPad: " ", startingAt: 0)) \(what)")
        }
    }
    exit(0)
}

// README images: `Kachel --render-screenshots assets/screenshots` (see Screenshots.swift).
if let i = CommandLine.arguments.firstIndex(of: "--render-screenshots") {
    let dir = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : "assets/screenshots"
    do { try Screenshots.render(to: URL(fileURLWithPath: dir)) } catch { print("error: \(error)"); exit(1) }
    exit(0)
}
// The demo video: `Kachel --render-video kachel.mp4` (see ScreenshotsVideo.swift).
if let i = CommandLine.arguments.firstIndex(of: "--render-video") {
    let file = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : "kachel.mp4"
    do { try Screenshots.renderVideo(to: URL(fileURLWithPath: file)) } catch { print("error: \(error)"); exit(1) }
    exit(0)
}
// A `kachel` command that hangs up before its answer must not end Kachel
// (writing to a closed connection raises SIGPIPE, which quits by default).
signal(SIGPIPE, SIG_IGN)

// Kachel already runs: this copy was started by a kachel:// link (macOS may
// pick another Kachel.app for it) or by opening the app again. Two would
// fight over the same windows, and this one would take the other's socket:
// hand the links to the running one and quit, before touching anything.
if Ctl.isServed() {
    /// Passes the links on (each checked there like any link), then quits.
    final class HandOver: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ note: Notification) {
            // Links arrive right after launch; without one there's nothing to do.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
        }
        func application(_ application: NSApplication, open urls: [URL]) {
            for url in urls {
                let r = Ctl.send("open-link \(url.absoluteString)")
                if r?.ok != true { NSSound.beep() }
            }
            exit(0)
        }
    }
    Log.info("another Kachel is already running (pid \(getpid()) at \(Bundle.main.bundlePath)): handing over and quitting")
    let handOver = HandOver()
    app.setActivationPolicy(.prohibited)
    app.delegate = handOver
    app.run()
}

app.setActivationPolicy(.accessory)   // no Dock icon, no menu bar item: just our bar

// Restore parked windows on Ctrl-C / kill, not just on mod-shift-q.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { WindowManager.shared.quit() }
    src.resume()
    signalSources.append(src)
}

// If Kachel crashes, don't leave windows parked in a corner: put them back
// on screen first, then crash as usual. The next start restores workspaces
// from the state saved after every change.
for sig in [SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP] {
    signal(sig) { s in
        WindowManager.shared.emergencyRestore()
        signal(s, SIG_DFL)
        raise(s)
    }
}
NSSetUncaughtExceptionHandler { _ in WindowManager.shared.emergencyRestore() }

// The `kachel` command (see Ctl.swift).
Ctl.picker = { WindowManager.shared.pickFromMenu(prompt: $0, lines: $1, done: $2) }
// An error goes back as its code, a line break, and what's wrong (Ctl.errorReply).
Ctl.listen({ WindowManager.shared.socketAnswer($0) }, current: { WindowManager.shared.currentEvents() })
WindowManager.shared.onEvent = { Ctl.broadcast(kind: $0, line: $1) }
WindowManager.shared.eventsWanted = { Ctl.subscribed > 0 }

/// A quit from outside (`brew upgrade` quits Kachel this way, as do logout
/// and AppleScript) goes the same way as mod-shift-q: windows come back first.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Log.info("asked to quit (Apple Event or logout)")
        WindowManager.shared.quit()      // exits
        return .terminateNow
    }

    /// kachel://workspace/3 and friends (see KachelLink).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { WindowManager.shared.openLink(url) }
    }
}
let appDelegate = AppDelegate()
app.delegate = appDelegate

// Bar, config and hotkeys come up right away, so you can see what's going on
// even before Accessibility is granted.
WindowManager.shared.startUI()
CrashPrompt.scheduleChecks()

// startUI shows the welcome window and asks macOS for Accessibility.
if AXIsProcessTrusted() {
    WindowManager.shared.startManaging()
} else {
    Log.info("waiting for Accessibility permission (System Settings → Privacy & Security → Accessibility)")
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
        if AXIsProcessTrusted() {
            timer.invalidate()
            WindowManager.shared.startManaging()
        }
    }
}

app.run()
