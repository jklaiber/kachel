---
title: "Projects"
description: "Open a set of apps on their workspaces with one key: your work setup after a restart, in place in seconds."
---

After a restart, or on Monday morning, the same apps go back to the same
workspaces: the terminal and editor on 1, the browser on 2, mail and chat on 3.
A project does that with one key. What isn't running starts, what is moves to
its workspace, and each workspace gets its layout. You stay where you are, and
the windows arrive in the background.

![Settings → Projects: an on-call project with a new iTerm window on workspace 7, and Slack, a Grafana page in a new Chrome window and a Do Not Disturb shortcut on 8](images/screenshots/settings/projects.png)

## Make a project

The easiest way is **Settings → Projects**.

1. Arrange your apps the way you like them, then click **New Project**. It starts
   as what you have open now: every workspace with windows, the apps on it, and
   its layout.
2. Take out what doesn't belong (the **×** on an app) and add what's missing:
   **Add App** lists the apps that are running, or type an app's name and press
   Return. **Add Workspace** adds another, the bin takes one out.
3. Put the entries in order with the arrows. The one marked **Master** gets the
   [big spot](#which-window-is-the-master).
4. Give it a name and a **Shortcut**.

**Add Command** adds a [command of your own](#commands-of-your-own), like a
web page in a new browser window. **Take from Now** replaces a project's
workspaces with what's open now, keeping its commands. **Open Now** opens it,
to try it.

## Open it

Any of these:

- the **shortcut** you gave it;
- `kachel up work` in a terminal (or `kachel project work`);
- *Project work* in [the bar menu](/menu/);
- a `kachel://` link, also from the Shortcuts app: see [Shortcuts and links](/shortcuts/).

The bar says what happens: *work: opening Slack, Mail*, or *work: in place*
when everything already was.

## What happens

- **An app that isn't running** starts, without coming to the front. Its
  windows go to the project's workspace as they appear, for a minute. After
  that, its new windows open where you are again.
- **An app that is running**: all of its windows move to the project's
  workspace.
- **A command** runs, and the new window it opens goes on the project's
  workspace: see below.
- **A layout** set for a workspace is applied; *As it is* leaves it alone.
- Workspaces and apps the project doesn't name aren't touched, and you stay on
  the workspace you're on.

### Which window is the master

The windows line up in the order of the project's list, apps and commands alike,
whichever appears first: in Tall, the first entry is the master on the left and
the others stack on the right. When a later entry is faster, it has the
workspace to itself for a moment and moves over when the first one arrives.

- Windows that were on the workspace already and aren't in the project keep
  their place, and the project's come after them. With
  `new-windows: master` they come before them.
- Swap windows afterwards as you like: the order is set only while a project opens.
- Two commands for the **same app** (two Chrome pages, say) both open at once,
  and Kachel can't tell which window came from which. The first to appear takes
  the first place.

A project never closes or quits anything. Opening it again puts its
apps back in place and in order, and its [commands](#commands-of-your-own) run again: another
browser window, another terminal. A project wins over an [app rule](/window-search-and-rules/#app-rules)
for the windows it opens; afterwards the rules apply again.

## Commands of your own

A project can also run commands: a dashboard in a new browser window, a fresh
terminal, a Shortcut that turns on Do Not Disturb. Kachel runs the command and
waits for the **next new window of the app you name**: that window goes on the
project's workspace, and the app's other windows stay where they are. That's
what you want for a browser or a terminal you already use for other things.

```yaml
projects:
  on-call:
    - workspace: 7
      open:
        - run: osascript -e 'tell application "iTerm" to create window with default profile'
          app: iTerm
    - workspace: 8
      open:
        - Slack
        - run: open -na "Google Chrome" --args --new-window https://grafana.example.com/d/on-call
          app: Google Chrome
        - run: shortcuts run "Do Not Disturb on"     # no app: it just runs
```

- `run` is any shell command, as in a terminal. A script of your own works too.
- `app` is the app whose window the command opens: its name as in Finder or
  as it calls itself (`iTerm` or `iTerm2`), or its bundle ID. Kachel
  waits 10 seconds for it, or a minute when the app has to start first. Each
  command places one window.
- Without `app`, the command just runs.

The command has to open a **new window**: asked to open a page, most browsers
add a tab to the window you have, and then there's nothing to place. These
open a new window (in Settings, **Add Command** starts from them):

| | Command | `app` |
|---|---|---|
| A page in a new Chrome window | `open -na "Google Chrome" --args --new-window https://…` | `Google Chrome` |
| … Edge, Brave, Vivaldi | the same with their name: `open -na "Brave Browser" --args --new-window https://…` | its name |
| A page in a new Firefox window | `open -na Firefox --args -new-window https://…` | `Firefox` |
| A page in a new Safari window | `osascript -e 'tell application "Safari" to make new document with properties {URL:"https://…"}'` | `Safari` |
| A new iTerm window | `osascript -e 'tell application "iTerm" to create window with default profile'` | `iTerm` |
| A new Terminal window | `osascript -e 'tell application "Terminal" to do script ""'` | `Terminal` |
| … running something | `osascript -e 'tell application "Terminal" to do script "ssh on-call-box"'` | `Terminal` |

Good to know:

- The first time a command uses `osascript` to control an app, macOS asks
  whether **Kachel** may control it, as the command runs from Kachel.
  Allow it once in that dialog; it's under System Settings → Privacy &
  Security → Automation afterwards.
- A command that fails says so in the bar, and the log has what it printed.
  Commands that run longer than 30 seconds are stopped.
- If no new window of `app` comes in time, the bar says so. Usually the command
  opened a tab instead, or a window of another app; that one opens where you
  are, as any other.
- **Apps installed with Nix** (Home Manager, nix-darwin) are often started
  through a small launcher app, a "trampoline", that drops `--args`: Chrome
  then opens no window at all. Name the app itself instead:
  `open -na "$HOME/Applications/Home Manager Apps/Google Chrome.app" --args --new-window https://…`
  (or `/Applications/Nix Apps/…` with nix-darwin).
- A terminal or browser that isn't running may open a window of its own at
  start as well; the command's window goes on the workspace, that one opens
  where you are.

## In config.yaml

```yaml
projects:
  work:
    - workspace: 1
      open: [Terminal, Visual Studio Code]
      layout: tall
    - workspace: 2
      open: [Safari]
      layout: full
    - workspace: 3
      open: [Mail, Calendar, com.tinyspeck.slackmacgap]   # names or bundle IDs
      layout: column
  writing:
    - workspace: 9
      open: [Music]

keys:
  mod-shift-w: project work
```

- A project's name is one word: `kachel up` takes it as written, in any case.
- `workspace` is a workspace's number or name, `open` the apps, by name as in
  Finder or by bundle ID, like [app rules](/window-search-and-rules/#app-rules).
- `layout` is optional, and must be one of your `layouts:`.

## Projects and other features

- **[Display setups](/setups/)** decide where a workspace is shown and its
  layout for each desk; a project decides what's on it. A project's layout
  wins until the next time you plug in or unplug.
- **[Restarted apps](/workspaces/#when-an-app-restarts)** go back to their
  workspace by themselves; a project is for the apps that aren't open at all.
- **[Scratchpads](/scratchpads/)** aren't part of projects: they have their own key.
