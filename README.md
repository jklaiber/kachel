<p align="center"><img src="docs/images/icon.svg" width="128" alt="Kachel icon: a green tiled stove"></p>

# Kachel

[![CI](https://github.com/jklaiber/kachel/actions/workflows/ci.yml/badge.svg)](https://github.com/jklaiber/kachel/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/jklaiber/kachel)](https://github.com/jklaiber/kachel/releases/latest)
[![Docs](https://img.shields.io/badge/docs-kachel.app-blue)](https://kachel.app/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**The workflow of a Linux tiling window manager. The feel of a Mac app.**

Tiling windows for macOS, ready in a minute. Windows arrange themselves
side by side as you open them, nine workspaces switch instantly, and a bar,
window search and scratchpads come built in. Set it up in a Settings window
like System Settings, or in a YAML file. No turning off SIP, no fighting with
Spaces. New to tiling? **A built-in tour** has you try each thing once, with
your own keys and windows.

[![Watch Kachel in 30 seconds: windows tiling, layouts, workspaces and two displays swapping](docs/images/video.jpg)](https://kachel.app/#video)

If you know xmonad: the same workspace model. Nine workspaces are shared by all
displays, each display shows one of them, and `greedyView` decides what
happens when you ask for one that's already on the other display: the two
displays swap.

<p align="center"><img src="docs/images/display-swap.svg" width="760" alt="Before: display A shows workspace 1 and has focus, display B shows workspace 2. After mod-2 on A: A shows 2, B shows 1."></p>

**📖 Documentation: [kachel.app](https://kachel.app/)**

## Install

Kachel runs on macOS 26 (Tahoe) or newer, on Apple Silicon and Intel Macs.

```bash
brew install --cask jklaiber/tap/kachel
```

No Homebrew? Download
[Kachel.dmg](https://github.com/jklaiber/kachel/releases/latest/download/Kachel.dmg).
Kachel isn't notarized by Apple, so macOS blocks the first start:
[how to open it](https://kachel.app/getting-started/#without-homebrew).

Open Kachel and grant Accessibility; the welcome window walks you through it and
checks the macOS settings that get in the way. Quit Amethyst, yabai or AeroSpace
first. Upgrades keep the permission.

Then click **Take the Tour**: a card in the corner asks you to try one thing at
a time (focus, layouts, workspaces, window search, the bar) and moves on when
you've done it. It's in Kachel's menu whenever you want it again.

## What it does

- **Workspaces shared by all displays**, switched instantly, without macOS
  Spaces and without disabling SIP.
- **Eleven layouts**, from Tall and Three-column to BSP, a starting layout per
  workspace; drag edges to resize.
- **Display setups**: layouts and pinned workspaces for each desk, applied
  when you plug in or unplug.
- **A bar along the bottom** of every display, in the style of the menu bar.
- **The bar menu** (`mod-d`): the bar turns into a prompt, like dmenu, to go
  to a window, open an app, run a command, work out a sum, or run
  [your own scripts](https://kachel.app/scripts/) with
  arguments and choices.
- **A scripting API**: `kachel` commands for any window or workspace, JSON
  queries, a stream of events, and hooks in the config that run on them. It's
  versioned, with a [JSON Schema](schemas/kachel-api-v1.json) the tests hold
  it to. See [Scripting API](https://kachel.app/api/).
- **Window search** (`mod-p`), **app rules** (`mod-shift-p`) and **scratchpads**
  (`mod-s`); **marks** to jump to a window by its letter, and back to the last one.
- **[Projects](https://kachel.app/projects/)**: your apps on their workspaces with
  one key (`kachel up work`). Apps that restart by themselves go back to their
  workspace.
- **Trackpad swipes** between workspaces, mouse drag-to-swap, focus border.
- **A settings window** like System Settings, a shortcut overview when you
  hold `mod`, and a **tour** that has you try each thing with your own keys.
- **A `kachel` command** for scripts, launchers and other bars: run any
  command, ask where everything is as JSON, or follow every change.
- **`kachel://` links** for Shortcuts, Focus automations, launchers and
  Stream Deck, and a bar VoiceOver can read that follows Reduce
  Transparency and Increase Contrast.
- **Dependable**: workspaces survive a restart, a crash puts windows back and
  starts Kachel again, a hung app doesn't hold it up.
- Everything lives in `~/.config/kachel/config.yaml`; the settings window
  writes into it with your comments kept.

## Kachel and the others

| | Kachel | AeroSpace | yabai | Amethyst |
|---|---|---|---|---|
| Turn off SIP | never | never | for some features | never |
| Workspaces | its own, instant | its own, instant | macOS Spaces | macOS Spaces |
| Tiling | master and stack, 11 layouts | i3's tree | BSP, stack, float | master and stack |
| Bar | built in | bring your own | bring your own | none |
| Launcher, your scripts | built in, in the bar | no | no | no |
| Set up in | a settings window or YAML | a TOML file | a shell script | a preferences window or YAML |
| Command line, events | yes | yes | yes | no |

Each is good at what it sets out to do. Kachel is for you if you like
xmonad's master-and-stack tiling and want everything in one app that you can
set up without a config file. Switching? See
[Coming from…](https://kachel.app/coming-from/).

## What Kachel does with its permission

Kachel needs Accessibility, the permission that lets an app move other apps'
windows. Here's what it does with it, and what it doesn't:

- **Windows**: it reads where your windows are, their size and their title,
  and moves and resizes them. From the Dock it reads the red numbers on app
  icons, for the bar's badges. Nothing else in your apps.
- **Keys**: shortcuts go through macOS's hotkey system, which tells Kachel
  only about its own key combinations. Otherwise Kachel notices *that* you
  pressed a key, not which one: that's how it tells a focus change of yours
  from one an app makes. Only with `mod` set to just the left (or right)
  Option key does it look at each keypress, to see whether it's one of your
  shortcuts. Keys are never written down or sent anywhere.
- **Titles stay private**: window titles never reach the log, only a tag
  that changes every time Kachel starts. Your user name is written as `~`. To
  put windows back after a restart, Kachel keeps a hash of each title, never
  the title itself. After a crash, Kachel offers to open a GitHub issue with
  the details filled in, for you to read before you send it: no titles, no
  files.
- **Network**: one request an hour to GitHub for the latest version, with
  nothing about you or your Mac. Off in Settings → About. No tracking, no
  analytics.
- **Your windows are safe**: quitting puts every window back on screen. If
  Kachel crashes, a small helper does the same and starts Kachel again.
- **Gone without a trace**: `brew uninstall --zap kachel` also removes the
  config, the saved state and the log.

The name: *Kachel* is German for tile, as in a *Kachelofen*, the tiled stove
in the icon: nine glazed tiles for nine workspaces.

## A few keys

`mod` is Option by default.

| Key | Action |
|---|---|
| `mod-1` … `mod-9` | show workspace N here (swap displays if needed) |
| `mod-shift-1` … `9` | move the window to workspace N |
| `mod-j` / `mod-k` | focus next / previous window |
| `mod-shift-j` / `mod-shift-k` | swap with next / previous window |
| `mod-h` / `mod-l` | narrower / wider master |
| `mod-shift-space` | next layout |
| `mod-p` | search windows |
| `mod-d` | the bar menu: windows, apps, commands, your scripts |
| `mod-tab` | back to the previous workspace |

All of them are in the [keys page](https://kachel.app/keys/).
Coming from xmonad, Amethyst or AeroSpace? See
[Coming from…](https://kachel.app/coming-from/).

## Build

Requires macOS 26+ and Xcode 26 (or its Command Line Tools).

```bash
swift test
./scripts/bundle.sh && open build/Kachel.app
```

More in [Development](https://kachel.app/development/); how the
code fits together is in [Architecture](https://kachel.app/architecture/),
and how it's tested against a made-up macOS in
[Testing](https://kachel.app/testing/).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Contributing

Bug reports, ideas and pull requests are welcome; see
[CONTRIBUTING.md](CONTRIBUTING.md). Questions go to
[Discussions](https://github.com/jklaiber/kachel/discussions), security problems
to [private reporting](SECURITY.md).

## Licence

[MIT](LICENSE) © Julian Klaiber
