---
title: "FAQ"
tableOfContents:
  maxHeadingLevel: 2
description: "Before you install: SIP, Spaces, Stage Manager, several displays, other tools, privacy, battery, uninstalling."
---

Short answers, with a link to the whole story. Something not working? See
[Troubleshooting](/troubleshooting/).

<div class="faq-facts">
<a href="#sip"><b>No SIP changes</b><span>Accessibility only</span></a>
<a href="#macs"><b>macOS 26</b><span>Apple silicon and Intel</span></a>
<a href="#free"><b>Free</b><span>Open source, MIT</span></a>
<a href="#privacy"><b>Nothing collected</b><span>One update check an hour</span></a>
<a href="#battery"><b>Light</b><span>About 0.5 % CPU idle</span></a>
<a href="#spaces"><b>No Spaces</b><span>Instant switching</span></a>
</div>

## Before you install

<details class="faq" id="sip">
<summary>Do I have to turn off System Integrity Protection?</summary>

**No.** Kachel moves windows with the Accessibility permission, like the window
tools you'd find on the App Store. Nothing to turn off, nothing injected into
the Dock or into other apps.

</details>

<details class="faq" id="macs">
<summary>Which Macs and macOS versions?</summary>

macOS 26 Tahoe, on Apple silicon and Intel: one app for both. Older macOS
versions aren't supported.

</details>

<details class="faq" id="free">
<summary>Is it free?</summary>

**Yes**, and open source under the MIT license. The
[source code](https://github.com/jklaiber/kachel) is on GitHub, and every
release is built from it there.

</details>

<details class="faq" id="blocked">
<summary>Why does macOS block it the first time?</summary>

Apple only vouches for apps from its paid developer program, and Kachel isn't
in it. Installed with Homebrew, it opens without the question; from the disk
image, you allow it once: [how](/getting-started/#without-homebrew).

</details>

<details class="faq" id="privacy">
<summary>Does it collect anything about me?</summary>

**No.** The only thing Kachel sends is the update check: once an hour it asks
GitHub for the latest release, with nothing about you or your Mac.
`check-for-updates: false` turns that off too.

</details>

<details class="faq" id="battery">
<summary>Does it slow the Mac down or drain the battery?</summary>

**Not noticeably:** idle, it uses about 0.5 % CPU and 35 MB of memory. It doesn't
redraw or move anything while nothing changes, and
[the tests](/testing/) check that it stays that way.

</details>

<details class="faq" id="name">
<summary>What does "Kachel" mean?</summary>

It's German for a tile: windows side by side, like tiles on a wall. A
*Kachelofen* is a tiled stove, which is where the icon comes from.

</details>

## How it works

<details class="faq" id="spaces">
<summary>Does it use macOS Spaces?</summary>

**No.** Each display keeps one Space, and Kachel's nine workspaces live on it:
switching moves windows in and out of sight, which is why it's instant. Windows
of the workspaces you can't see wait in a screen corner, with one pixel showing
(macOS doesn't allow less). [How hiding works](/workspaces/#how-hiding-works)

</details>

<details class="faq" id="mission-control">
<summary>Do Mission Control and fullscreen apps still work?</summary>

**Yes.** Mission Control shows all your windows, those of other workspaces too.
Apps in macOS fullscreen (the green button) get a Space of their own as usual,
and Kachel leaves them alone until they're back. Kachel also has its own
fullscreen that keeps the bar: [Fullscreen](/workspaces/#fullscreen).

</details>

<details class="faq" id="stage-manager">
<summary>What about Stage Manager and macOS's own tiling?</summary>

**Turn both off:** they move windows on their own, and so does Kachel. The
[welcome window](/getting-started/#the-welcome-window) checks these settings
for you.

</details>

<details class="faq" id="displays">
<summary>How does it work with several displays?</summary>

The nine workspaces are shared: every display shows one of them. Pressing a
workspace's key brings it to the display you're on, and if another display
shows it, the two swap. You can pin a workspace to a display, and have
[setups](/setups/) that arrange things per desk when you plug in or unplug.
[Several displays](/workspaces/#several-displays)

</details>

<details class="faq" id="quit">
<summary>What happens to my windows when I quit Kachel?</summary>

They all come back into sight, at a normal size on the display their workspace
was last on. Start Kachel again and each window goes back to its workspace.

</details>

<details class="faq" id="bar">
<summary>Can I hide the bar, or use SketchyBar instead?</summary>

**Yes:** `bar: enabled: false` turns it off. SketchyBar (or another bar) can show
Kachel's workspaces with a [hook](/api/#hooks) that tells it when anything
changes; [Coming from AeroSpace](/coming-from/#from-aerospace) has the line.

</details>

## With other tools

<details class="faq" id="other-tools">
<summary>Can I keep using Raycast, Alfred, skhd or Karabiner?</summary>

**Yes.** Launchers and skhd can run any Kachel command with the
[`kachel` command](/command-line/) or a [`kachel://` link](/shortcuts/).
When a key is taken twice, macOS and skhd win over Kachel:
[A shortcut doesn't work](/troubleshooting/#a-shortcut-doesnt-work).
Karabiner changes keys before Kachel sees them, so the two get along.

</details>

<details class="faq" id="other-window-managers">
<summary>Can I run it next to Amethyst, yabai or AeroSpace?</summary>

**No:** two window managers fight over the same windows. Quit the other one.
[Coming from…](/coming-from/) shows how your keys and habits carry over.

</details>

<details class="faq" id="dotfiles">
<summary>Can I keep my config in my dotfiles?</summary>

**Yes.** Everything is in `~/.config/kachel/config.yaml`, plain text that keeps
your comments, also when you change things in the Settings window. Kachel
picks up edits as soon as the file is saved. [Settings and config.yaml](/settings/)

</details>

## Uninstalling

<details class="faq" id="uninstall">
<summary>How do I remove it completely?</summary>

With Homebrew, `--zap` also removes your config, what Kachel remembers and its
log:

```bash
brew uninstall --zap --cask kachel
```

Without Homebrew, quit Kachel, move it to the Bin, and delete
`~/.config/kachel`, `~/Library/Application Support/Kachel` and
`~/Library/Logs/Kachel.log`. Either way, three things are left to tidy up by
hand: the small preferences file
`~/Library/Preferences/io.github.jklaiber.kachel.plist`, and Kachel's entries
under System Settings → Privacy & Security → **Accessibility** and General →
**Login Items** (if you had it start at login).

</details>
