---
title: "Getting started"
description: "Install Kachel, a tiling window manager for macOS, with Homebrew or as a download, allow Accessibility, and learn the first keys."
---

## Install

```bash
brew install --cask jklaiber/tap/kachel
open -a Kachel
```

Requires macOS 26 (Tahoe) or newer, on Apple Silicon or Intel: Kachel is built
around its Liquid Glass.

### Without Homebrew

1. Download [Kachel.dmg](https://github.com/jklaiber/kachel/releases/latest/download/Kachel.dmg),
   open it and drag **Kachel** to **Applications**.
2. Open Kachel. macOS says it couldn't verify the app and doesn't open it:
   click **Done**.
3. Open **System Settings → Privacy & Security**, scroll down to the message
   about Kachel, click **Open Anyway** and confirm.

:::note[Why macOS blocks it]
Apple only vouches for apps from its paid developer program, and Kachel isn't
in it. Kachel is signed with its own certificate, the
[source code](https://github.com/jklaiber/kachel) is public, and every release
is built from it on GitHub. With Homebrew you skip these steps: it opens
Kachel without the question.
:::

The [`kachel` command](/command-line/) comes with Homebrew only; without it,
the app does the same with `--ctl`.

## Upgrade

With Homebrew:

```bash
brew update && brew upgrade --cask kachel
```

`brew update` first: without it, Homebrew may not know about a release from the
last day yet and says the latest version is already installed. Which version you
have: **About Kachel** in the bar's right-click menu (Settings → About), or
`/Applications/Kachel.app/Contents/MacOS/Kachel --version`.

Without Homebrew: quit Kachel, download the new
[Kachel.dmg](https://github.com/jklaiber/kachel/releases/latest/download/Kachel.dmg)
and drag it over the old one. macOS may ask for **Open Anyway** again.

:::note[Accessibility and upgrades]
Since 0.1.18 every release is signed with the same certificate, so upgrades
keep the Accessibility permission. Coming from an older version, macOS asks
one last time; if an old entry is listed but doesn't work, remove it with
**–** and add Kachel again.
:::

## The welcome window

On first launch, Kachel opens a welcome window:

![Welcome window with the setup check](images/screenshots/welcome.png)

1. **Accessibility**: click *Open Settings* and switch Kachel on. Kachel starts
   managing windows the moment it's granted.
2. **The setup check** looks at the macOS settings that matter for a tiling
   window manager. Fix what's orange:
    - **Other window managers**: quit Amethyst, AeroSpace, yabai or Rectangle;
      two tilers fight over the same windows.
    - **One Space per display**: remove extra desktops in Mission Control.
    - **Automatically rearrange Spaces**: off.
    - **Mission Control: group windows by app**: on, so parked windows don't
      look tiny there.
    - **Hide the Dock automatically** (when the Dock is at the bottom): the
      bar gets the bottom edge to itself, and the Dock appears when you move
      the pointer down.
    - **macOS window tiling** and **Stage Manager**: off.
    - **Trackpad swipes**: if you use Kachel's swipes, turn macOS's horizontal
      swipe between full-screen apps off.
3. **Start Kachel at login**, if you like.
4. **Take the Tour** (once Accessibility is on): see below.

You can open it again any time: right-click the bar → *Welcome and Setup Check…*.

## The tour

*Take the Tour* shows you Kachel one thing at a time, with your own keys and
windows. A card in the bottom-right corner says what to try (move focus,
change the layout, switch workspaces, send a window away, search, the bar,
pausing tiling) and moves on by itself once you've done it. Skip and Back
take you through it at your own pace.

The tour runs on an empty workspace, so your other windows stay where they
are, and its last card takes you back to the workspace you came from.

Start it from the welcome window, from Kachel's menu (right-click the bar, or
the menu bar icon) → *Take the Tour…*, with the `tour` command, or
`kachel://tour`. VoiceOver reads each card.

## The first five minutes

The default modifier, `mod`, is **Option** (⌥). The tour goes through
these too.

| Try | What happens |
|---|---|
| Hold **⌥** for a moment | every shortcut, grouped |
| **⌥1** … **⌥9** | show a workspace |
| **⌥⇧1** … **⌥⇧9** | send the focused window to a workspace |
| **⌥J** / **⌥K** | focus the next / previous window |
| **⌥⇧Space** | next layout |
| **⌥P** | search all open windows |
| **⌥S** | a terminal scratchpad |

Then open **Settings…** from the bar's right-click menu, or edit
`~/.config/kachel/config.yaml` directly; both apply immediately. See
[Settings and config.yaml](/settings/).

:::tip[Swiss, German and French keyboards]
With `mod: alt`, ⌥+digit no longer types characters like `# [ ] | { }`.
Use `mod: left-alt` to keep the right Option key for typing (Settings →
General → Which keys), or `mod: ctrl+alt`. See [Keys](/keys/#only-the-left-or-right-key).
:::
