---
title: "Development"
description: "Build, test and run Kachel from source: a Swift package that needs macOS 26 and Xcode 26 or its Command Line Tools."
---

Kachel is a Swift package: one app, one library with the model, and tests for
both. You need macOS 26 or newer and Xcode 26, or just its Command Line Tools
(`xcode-select --install`).

<ol class="kc-steps kc-quick not-content">
<li><b>Get the code</b><code>git clone https://github.com/jklaiber/kachel && cd kachel</code></li>
<li><b>Run the tests</b><code>swift test</code><span>About 20 seconds. Nothing moves on your screen: the window manager runs against a made-up macOS.</span></li>
<li><b>Build and start the app</b><code>./scripts/bundle.sh && open build/Kachel.app</code><span>Quit your installed Kachel first, so only one runs.</span></li>
</ol>

<div class="kc-links not-content">
<a class="kc-link" href="/architecture/"><b>Architecture</b><span>How the model, the window manager and macOS fit together, and every place a new command, setting or layout touches.</span></a>
<a class="kc-link" href="/testing/"><b>Testing</b><span>The made-up macOS the tests run against, and how a bug becomes a test.</span></a>
<a class="kc-link" href="#releasing"><b>Releasing</b><span>From the changelog to a signed app and an updated Homebrew cask.</span></a>
</div>

## Signing your builds

macOS ties the Accessibility permission to the app's signature. Releases are
signed with the project's own self-signed "Kachel Signing" certificate, so
upgrades keep the permission. Locally, `bundle.sh` signs with it too when it's
in your keychain. Without it, each build gets a new ad-hoc signature and macOS
asks for Accessibility again (`bundle.sh` removes the stale entry). To keep
the permission across your own rebuilds, use any certificate of yours:
`SIGN_IDENTITY="Apple Development: …" ./scripts/bundle.sh`.

## Layout of the code

How the parts work together, and what to touch for a new command, setting,
layout or bar widget: [Architecture](/architecture/).

| Path | |
|---|---|
| `Sources/KachelCore/` | the pure model, fully unit-tested: `StackSet` (workspaces, displays, greedyView), `Layout`, `Settings` (parsing, the default config, careful edits of the YAML), `WindowSearch`, `Navigation`, `ShortcutList` |
| `Sources/Kachel/WindowManager.swift` | the window manager's state and lifecycle; its parts are in `WindowManager+….swift`: `Discovery` (new, closed and returning windows), `Rendering` (tiling, parking), `Actions` (commands), `Focus`, `Mouse`, `Scratchpads`, `Search`, `State`, `Command`, `Overlays` |
| `Sources/Kachel/WindowSystem.swift`, `AX.swift` | everything WindowManager asks macOS about windows, behind the `WindowSystem` and `AppWindow` protocols |
| `Sources/Kachel/Watchdog.swift`, `CrashPrompt.swift`, `Ctl.swift`, `UpdateCheck.swift` | crash recovery, crash reports, the `kachel` command, the update notice |
| `Sources/Kachel/Bar.swift`, `WindowSwitcher.swift`, `RulePicker.swift`, `ShortcutOverview.swift` | the panels |
| `Sources/Kachel/SettingsWindow.swift`, `WelcomeWindow.swift` | the SwiftUI windows |
| `Sources/Kachel/Gestures.swift` | trackpad swipes |
| `config.example.yaml` | the default config; a test keeps it equal to the built-in one |

## Tests

```bash
swift test
```

The model is tested on its own; the window manager runs against fake windows,
displays, apps and time; Kachel's own views are compared pixel by pixel with
reference pictures. All of it is on its own page: [Testing](/testing/).

CI runs on GitHub's macOS 26 machines, Apple Silicon and Intel: the build (an
API newer than Kachel's minimum macOS fails it), `swift test`, and
`scripts/smoke-test.sh`, which starts the built app and checks that it runs,
answers the `kachel` command, opens Settings and quits cleanly. GitHub's Intel
Macs have no usable graphics, so the picture tests and the app start run on
Apple Silicon only.

After changing the default config:

```bash
swift run Kachel --print-default-config > config.example.yaml
```

## CPU and memory

Kachel runs all day, so while nothing happens it should do close to nothing.
The targets, measured on an idle Mac with the bar showing the clock, CPU,
memory and badges:

| | Target | Kachel 0.1.25 |
|---|---|---|
| CPU while idle | under 0.5 % | 0.5 to 0.7 % |
| Memory | under 100 MB | about 35 MB |

Measure the running app the same way each time (leave the Mac alone meanwhile):

```bash
scripts/measure.sh            # CPU and memory over 60 s
SAMPLE=1 scripts/measure.sh   # and which of Kachel's functions take the time
```

Memory briefly goes up by about 100 MB when the bar redraws: Metal's working
buffers for drawing the window, which macOS marks reclaimable a second later.
That's why the bar redraws only when what it shows changes.

`PerformanceTests` keep it that way in CI. They count instead of timing, so
they're exact on any Mac:

- while nothing on screen changes, the 2-second poll doesn't ask every app for
  its windows (only every 10 s), and no window is moved;
- focus changes and workspace switches send no window a place it already has.

## Images

The images in these docs are drawn by Kachel itself, with made-up windows and
our own wallpaper: `./scripts/screenshots.sh` renders them into
`docs/images/screenshots/`.

The demo video on the home page and its picture in the README are drawn the
same way: change the scenes in `Sources/Kachel/ScreenshotsVideo.swift`, then
run `./scripts/video.sh`.

## Documentation

These pages live in `docs/` as Markdown. The website around them is in
`website/`: [Astro](https://astro.build) with
[Starlight](https://starlight.astro.build) for the documentation, and a home
page of its own (`website/src/pages/index.astro`). Every push to `main`
publishes it. To preview locally (needs Node.js):

```bash
cd website && npm ci && npm run dev
```

`npm run build` fails on broken links between pages, also to a heading;
CI runs it on every push and pull request. The configuration reference is
made from `config.example.yaml` at build time.

The pages stay plain Markdown; `website/src/plugins/kachel-markdown.mjs`
dresses them up on the website. Shortcuts in inline code (`` `mod-shift-1` ``)
become keycaps, and the table in Layouts becomes cards with a picture of each
layout. A new layout needs its picture there.

## Releasing

1. Move the `[Unreleased]` notes in `CHANGELOG.md` under a new version heading,
   with its compare link at the bottom.
2. `git tag -a v0.1.8 -m "Kachel 0.1.8" && git push origin v0.1.8`

The release workflow tests, builds the universal app, publishes the GitHub
release with that changelog section as its notes, a zip (for Homebrew) and
`Kachel.dmg` (`./scripts/make-dmg.sh`), and updates the Homebrew cask
in `jklaiber/homebrew-tap`. A version without a changelog entry isn't released.
The [Changelog](/changelog/) page on the website is made from
`CHANGELOG.md` at every build, so it follows by itself.
