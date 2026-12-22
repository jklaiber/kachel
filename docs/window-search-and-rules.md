---
title: "Window search and app rules"
description: "Find any open window by typing, and decide where each app's windows open and whether they float."
---

## Window search

`mod-p` opens a search over every open window, on every workspace and display.

![Window search listing all windows grouped by workspace](images/screenshots/window-search.png)
![Window search filtered by typing term](images/screenshots/window-search-query.png)

- Before you type, it lists everything by workspace, with the window you used
  before already selected: `mod-p` then ↩ jumps back.
- Typing filters by app and title, forgiving typos of order: `vsh` finds
  "VS Code — home-stack".
- **↩** goes to the window (its workspace comes to this display), **⇧↩** brings
  the window to you, **esc** closes.

## Back and marks

- **`mod-shift-tab`** (`window-back`) goes to the window you were in before,
  wherever it is, and again to come back: `mod-tab` does the same for workspaces.
- **`mod-shift-'`** (`mark`) marks the focused window: the bar asks for a
  letter, and you type one. **`mod-'`** (`jump-to-mark`) asks for the letter
  and takes you to that window, on whatever workspace it is now. The bar shows
  the marks you have. A window has one letter; giving a letter to another
  window takes it away from the first.

![The bar asking "Go to mark": e for Visual Studio Code, m for Mail and s for Safari](images/screenshots/bar-menu-marks.png)

To skip the question, bind a key straight to a letter:

```yaml
keys:
  mod-e: jump-to-mark e     # the window you marked e, say your editor
```

Marks last until the window closes or Kachel quits.

## App rules

Like xmonad's `manageHook`: where an app's windows open, and whether they float.

`mod-shift-p` on any window opens a picker: press **1–9** for the workspace,
**F** to float, **⌫** to remove the rule. Or in **Settings… → App Rules**, where
every rule can be changed, including its window title, or by hand:

```yaml
rules:
  - app: com.tinyspeck.slackmacgap   # bundle ID or app name
    workspace: 9
  - app: Calculator
    float: true
  - app: com.google.Chrome
    title: Meet                      # only windows whose title contains this
    workspace: 5
  - app: Mail
    title-not: Inbox                 # every window except ones with this in the title
    float: true
```

`title-not` takes one text or a list: `[Inbox, Drafts]`.

Rules apply when a window appears; you can still move it afterwards.

### Calls: minimize instead of hiding

Teams, Zoom and Webex show a small call window when the meeting window is out
of sight, but only if it's minimized or on another Space. Kachel normally moves
windows of hidden workspaces into a corner, which these apps don't notice.
`hide: minimize` minimizes the window instead while its workspace is out of
sight, and restores it, in its old place and size, when you come back:

```yaml
rules:
  - app: com.microsoft.teams2        # Microsoft Teams: every meeting window,
    title-not: [Microsoft Teams, teams.microsoft.com]   # whatever it's called
    hide: minimize
  - app: us.zoom.xos                 # Zoom (title not verified yet)
    title: Zoom Meeting
    hide: minimize
  - app: Cisco-Systems.Spark         # Webex: without a title, every Webex window
    hide: minimize
```

- The app's small window stays on screen on every workspace.
- Clicking it (or the window in the Dock) takes you back to the meeting's workspace.
- Windows you minimize yourself stay minimized.
- Teams names a meeting window after the meeting ("Daily stand-up"), and its
  main window "Microsoft Teams" or "teams.microsoft.com/…". So the rule above
  takes every Teams window except the main one, whatever the meeting is called.
- `title` and `title-not` are matched each time, so a window that only becomes
  a meeting later is covered. See window titles with `kachel query windows`.

The default config includes the Teams rule; add the others if you use Zoom or
Webex. Outlook's meeting reminder needs no rule: it floats above other windows
on its own, and Kachel leaves such windows alone.

In **Settings → App Rules** this is the
**Minimize when out of sight** switch: click the app's rule to open its settings.

![App rule picker: Music, always open on workspace 9](images/screenshots/app-rule.png)

## Floating windows

These float instead of being tiled:

- windows matched by a rule with `float: true` (System Settings, Calculator and
  Archive Utility by default)
- dialogs: windows without a fullscreen button (`float-dialogs: true`)
- windows smaller than `float-small-windows` points (off by default)
- windows that can't be resized

`mod-t` floats or tiles the focused window by hand.
