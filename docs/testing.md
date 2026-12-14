---
title: "Testing"
description: "How Kachel is tested: the real window manager against a made-up macOS, without touching your screen."
---

A window manager is hard to test: it lives on your screen, inside other
people's apps, at the mercy of macOS. Kachel's answer is a **made-up macOS**.
The real window manager runs against fake windows, displays, apps and time, so
almost everything it does can be tested in milliseconds, on any Mac, without
touching your screen.

<div class="kc-stats not-content">
<div class="kc-stat"><b data-stat="tests">330+</b><span>tests</span></div>
<div class="kc-stat"><b>~20 s</b><span>for all of them</span></div>
<div class="kc-stat"><b>0</b><span>windows moved on your screen</span></div>
<div class="kc-stat"><b>1</b><span>fake macOS, with time travel</span></div>
</div>

```bash
swift test                              # everything
swift test --filter MouseTests          # one group
```

## A made-up macOS

`WindowManager` never talks to macOS directly. Everything it needs from the
outside comes through four doors, and a test swaps each one:

<div class="kc-swap not-content">
<div class="kc-swap-head"><span>In the app</span><span></span><span>In a test</span></div>
<div class="kc-swap-row"><div class="kc-real"><code>AXWindowSystem</code><small>Accessibility and the window server</small></div><div class="kc-door"><code>WindowSystem</code></div><div class="kc-fake"><code>FakeWindowSystem</code><small>windows, apps and displays the test makes up</small></div></div>
<div class="kc-swap-row"><div class="kc-real"><code>SystemClock</code><small>real time, real timers</small></div><div class="kc-door"><code>Clock</code></div><div class="kc-fake"><code>FakeClock</code><small>moves only when told: a minute takes no time</small></div></div>
<div class="kc-swap-row"><div class="kc-real"><code>state.json</code><small>saved workspaces in Application Support</small></div><div class="kc-door"><code>StateStore</code></div><div class="kc-fake"><code>MemoryStateStore</code><small>a restart of Kachel, or of the Mac, in memory</small></div></div>
<div class="kc-swap-row"><div class="kc-real"><code>~/.config/kachel</code><small>your config file</small></div><div class="kc-door"><code>Config.url</code></div><div class="kc-fake"><code>a temporary file</code><small>per test, removed afterwards</small></div></div>
</div>

Started with `headless: true`, the window manager registers no keys, draws no
bar or focus border, never moves your pointer and tells the watchdog nothing;
the tests turn the log off too. Everything else is the code that runs on your
Mac.

### What the fake can do

Each of these is a line or two in a test, and most of them were a bug first.

<div class="kc-caps not-content">
<div class="kc-cap"><b>Windows</b><span>open, close, minimize, go fullscreen, refuse to shrink below a minimum size</span></div>
<div class="kc-cap"><b>Displays</b><span>any name, size and arrangement, plugged in and out at any moment</span></div>
<div class="kc-cap"><b>Busy apps</b><span>stop answering: moves sent to them get lost, new windows stay unseen</span></div>
<div class="kc-cap"><b>Tabs and handles</b><span>a tab switch, a window coming back with a new Accessibility handle</span></div>
<div class="kc-cap"><b>Sleep and lock</b><span>the lock screen hiding every window, waking up to it, unlocking</span></div>
<div class="kc-cap"><b>Mouse</b><span>the pointer, the buttons, which window is in front: drags, resizes, focus follows mouse</span></div>
<div class="kc-cap"><b>Time</b><span><code>clock.advance(by: 61)</code> is a minute later at once, with every check Kachel scheduled run on the way, in order</span></div>
<div class="kc-cap"><b>Restarts</b><span>of Kachel or of the whole Mac (window IDs start over), with the saved state in memory</span></div>
</div>

## Anatomy of a test

Dragging a window onto another one swaps them. Here is the test, a little
shortened:

```swift
func testDropOntoAnotherWindowSwapsThem() throws {
    try start()                                    // ①
    let (a, b) = try twoWindows()                  // ②
    let aPlace = a.frame, bPlace = b.frame
    drag(a, by: CGVector(dx: 400, dy: 20),         // ③
         dropAt: centre(bPlace!))
    XCTAssertEqual(a.frame, bPlace)                // ④
    XCTAssertEqual(b.frame, aPlace)
    XCTAssertEqual(wm.ss.current.focused, a.id)
}
```

<ol class="kc-anatomy not-content">
<li><b>Start</b> a real <code>WindowManager</code> on fake displays, with a config of the test's own.</li>
<li><b>Set the scene</b>: apps open windows, and <code>refresh()</code> lets Kachel find them, like the poll would.</li>
<li><b>Act like a user or like macOS</b>: press a key with <code>run("workspace 2")</code>, move the pointer, plug in a display, make an app hang.</li>
<li><b>Check the outcome</b>, not the steps: where each window is, which one has focus, what was saved.</li>
</ol>

## From a bug to a test

Every bug from real use gets a test before it gets a fix. This is how
[#22](https://github.com/jklaiber/kachel/issues/22) went: clicking a workspace
in the bar swapped two windows.

<ol class="kc-steps not-content">
<li><b>Write down what happened.</b> Hold the button down, switch workspaces, and let macOS report the window moves Kachel made itself.</li>
<li><b>Watch it fail.</b> Without a fix the test swaps the windows, just like on the real screen.</li>
<li><b>Fix it.</b> Kachel's own moves aren't a drag, and bar clicks act when the button comes up.</li>
<li><b>Make sure the test can fail.</b> Take the fix out again for a moment: the test must go red. A test that passes either way protects nothing.</li>
</ol>

<div class="kc-note not-content"><b>Tip</b><span>The last step catches more than you'd think. While writing the tests for the mouse, two of them passed without the code they were meant to check: the drop point was over the very window being dragged, and the history of what got focus wasn't recorded. Both were fixed before they went in.</span></div>

## Three kinds of tests

<div class="kc-kinds not-content">
<div class="kc-kind"><span class="kc-kind-tag">Tests/KachelCoreTests</span><b>The model</b><p>Workspaces, layouts, config parsing and careful edits of your YAML, rules, window search. Plain Swift, no macOS at all. A test of 200 random seeds checks the workspace model never breaks its own rules.</p></div>
<div class="kc-kind"><span class="kc-kind-tag">Tests/KachelTests</span><b>The window manager</b><p>The real <code>WindowManager</code> against the made-up macOS above: workspaces and displays, focus, mouse, sleep and lock, hung apps, crash recovery, the <code>kachel</code> command and its JSON.</p></div>
<div class="kc-kind"><span class="kc-kind-tag">UITests.swift</span><b>What you see</b><p>The bar, Settings, window search and the welcome window, drawn with made-up content and compared pixel by pixel with reference pictures.</p></div>
</div>

### Pictures

Kachel's own views are drawn with made-up content and compared with
references in `Tests/KachelTests/__Snapshots__/macOS-<version>/`. Drawing is
exactly the same every time on one macOS version, so any change shows: the
test writes `….actual.png` and a `….diff.png` with the changes in red. After
a change you meant, look at the new picture, then record it:

```bash
KACHEL_RECORD_SNAPSHOTS=1 swift test --filter UITests
```

Pictures are compared on your Mac only: another Mac (CI's virtual one) smooths
text a little differently. CI still checks what holds everywhere: nothing is
blank, the crash alert's text isn't cut off, config warnings show.

### Counting instead of timing

Kachel runs all day, so it must do close to nothing while nothing happens.
`PerformanceTests` don't time anything, which would be flaky. They count, which
is exact on any Mac:

- while nothing on screen changes, the 2-second poll asks no app for its
  windows (only every 10 seconds);
- a minute of idle polls moves, resizes or minimizes no window;
- switching workspaces touches each window once; a focus change touches none.

## What isn't tested here

Some code only does what macOS does, and a test of it would only test the
fake. It's kept thin and checked another way:

| Part | How it's checked |
|---|---|
| Accessibility calls (`AX.swift`, `AXWindowSystem`) | by hand on real apps; kept to reading and writing, no decisions |
| Hotkeys, trackpad gestures, Dock badges | by hand |
| Starting, quitting, the `kachel` command's socket, Settings opening | `scripts/smoke-test.sh` on every push, with the built app |
| The watchdog process after a crash | by hand: `kill -9` the app |

CI runs on GitHub's macOS 26 machines, Apple Silicon and Intel. Accessibility
can't be granted there, so moving real windows is left to the fake; that's
what it's for.

## Writing a good test

- **Start from the user's view.** "Two windows swap", not "`swap()` was
  called". The test should still pass after a rewrite that keeps the behaviour.
- **Use the clock, not sleeps.** Anything Kachel does "a bit later" that a
  test should see goes through `clock.after`, and `clock.advance(by:)` runs
  it. A `Timer` or `DispatchQueue.main.asyncAfter` never fires in a test.
- **Put new macOS input behind `WindowSystem`.** If the window manager needs
  something new from macOS, add it to the protocol and to the fake. That's
  how the pointer and the mouse buttons became testable.
- **Name it as a sentence.** `testWakingToTheLockScreenWaitsForTheUnlock` is
  its own documentation when it fails.
- **Make it fail once.** See above.
