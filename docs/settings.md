---
title: "Settings and config.yaml"
description: "Set Kachel up in its settings window or in config.yaml. Changes apply as soon as you save."
---

Everything Kachel does is set in **`~/.config/kachel/config.yaml`**. Kachel writes
it with every option and an explanation on first launch, and applies changes
as soon as you save. You can edit it by hand, use the settings window, or both.

## The settings window

**Settings…** is in the bar's right-click menu (or the `settings` command, also
`kachel settings` in a terminal). It
looks and works like System Settings: General, Setups, Bar, Focus Border, Trackpad,
Shortcuts, App Rules, Scratchpads, Projects, Scripting and About.

![Kachel's settings window on the General pane: the modifier key, which keys, the shortcut overview and the workspaces](images/screenshots/settings/general.png)

- Every change is written into `config.yaml` straight away, **comments
  included**, and applies at once. Edits in the file show up in the window.
- **What's what**: you can type in the outlined boxes (Return, or leaving the
  box, applies it), the filled buttons with arrows are menus, and greyed ones are
  still on their default.
- **Shortcuts**: find one by what it does or by its keys, click its keys and press
  new ones, and pick what it does from menus. Kachel asks before taking keys that are already in use.
- **App Rules**: a line per rule with what it does; click it to change
  [what happens to the app's windows](/window-search-and-rules/#app-rules). The
  arrows move it: the first rule that matches a window counts.
- **Scratchpads**: add, rename, resize, and fill in app and title from the
  focused window.
- **Projects**: [projects](/projects/), started from what you have open now;
  per workspace its apps and layout, and a shortcut for each.
- **Setups**: [display setups](/setups/), made from
  the displays connected now; a layout and a display per workspace.
- **Scripting**: the folders your [bar menu scripts](/scripts/) come
  from, and [hooks](/api/#hooks): pick an event, type the command.
- **About**: the version, whether there's a newer one (**Check Now**), links
  to these docs, the changelog and to report a problem, where your config
  and log are, and the [detailed log](/troubleshooting/#the-log).
- **⌘Z / ⇧⌘Z** undo and redo changes made in the Settings window. Once the
  file is changed elsewhere (in an editor, from the bar's menu), Settings
  forgets them, so an undo never brings back an old file over your edit.
- A change that wouldn't load is rolled back and shown at the top of the window.

![The Shortcuts pane: every shortcut with its keys and what it does](images/screenshots/settings/shortcuts.png "Shortcuts")
![The App Rules pane: a line per rule, and the Teams rule open with its settings](images/screenshots/settings/app-rules.png "App Rules")
![The Scratchpads pane: each scratchpad's app, command, size and position](images/screenshots/settings/scratchpads.png "Scratchpads")
![The Projects pane: each project's workspaces, their apps and layout, and its shortcut](images/screenshots/settings/projects.png "Projects")
![The Scripting pane: script folders and hooks](images/screenshots/settings/scripting.png "Scripting")

## Editing the file

```yaml
mod: ctrl+alt
workspaces: [web, code, chat, 4, 5]
gap: 8
terminal: open -na Ghostty
keys:
  mod-1: workspace 1
  cmd-shift-b: spawn open -a Safari
```

- Anything you leave out uses the default.
- **`keys:` replaces the default keymap as a whole**; leave it out to keep it.
- If the file has an error (a value that doesn't fit, like `gap: banana`), the
  bar shows it in orange and the previous settings stay in effect.
- A setting Kachel doesn't know (a typo, or one from a newer version) is
  ignored with a note in the bar and at the top of Settings ("unknown setting
  'gapp' ignored (did you mean 'gap'?)"); everything else applies.

The [configuration reference](/configuration/) lists every option.
After an upgrade, compare your config with the new defaults:

```bash
diff ~/.config/kachel/config.yaml <(/Applications/Kachel.app/Contents/MacOS/Kachel --print-default-config)
```

## Focus border

A frame around the focused window, sitting on its edge:

```yaml
border:
  enabled: true
  width: 3
  color: accent        # your accent colour, or "#RRGGBB"
  radius: auto         # follows each window's corners, or a number
  smart: false         # true: no frame when a window is alone on its display
```

## Other settings

```yaml
start-at-login: false
menubar-icon: false          # top menu bar icon: true (Kachel), workspace (its number)
shortcut-overview: 0.8       # hold mod this long to see all shortcuts; 0 = off
haptics: true
float-dialogs: true
float-small-windows: 0
check-for-updates: true      # once an hour, look up the latest release on GitHub
```

With `check-for-updates`, Kachel looks once an hour and after your Mac wakes.
A newer version shows up at the top of the bar's menu and in Settings → About,
with the command to upgrade (Homebrew has it as soon as the release is out), or
a download if you installed Kachel without Homebrew. It only
asks GitHub which release is the latest; nothing about you or your Mac is sent. **Check for Updates…** in the menus (or **Check Now** in Settings →
About) looks right away, also with the automatic check off.
