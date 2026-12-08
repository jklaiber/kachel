---
title: "Shortcuts and links"
description: "Run Kachel's commands from kachel:// links: in the Shortcuts app, Focus automations, Siri, launchers and Stream Deck."
---

Every Kachel command is also a **`kachel://` link**. Anything that can open
a link can switch workspaces or layouts: the Shortcuts app (and with it Focus
automations, Siri and Spotlight), launchers like Raycast and Alfred, a Stream
Deck key, BetterTouchTool, or a link in a note.

## kachel:// links

The command, then each argument after a `/`:

| Link | Runs |
|---|---|
| `kachel://workspace/3` | `workspace 3` |
| `kachel://shift/2` | `shift 2`: the focused window to workspace 2 |
| `kachel://layout/three-column` | `layout three-column` |
| `kachel://scratchpad/notes` | `scratchpad notes` |
| `kachel://focus/left` | `focus left` |
| `kachel://toggle-tiling` | pause or resume tiling |
| `kachel://window-search` | `window-search` |
| `kachel://tour` | the tour |

Every command from [Keys](/kachel/keys/#all-commands) works. Try one from
Terminal:

```bash
open kachel://workspace/3
```

A link that doesn't work makes the alert sound; the reason is in the log.

:::note[What a link can't do]
Any web page can link to `kachel://`. So links run window manager commands
only: never `spawn` (a shell command) or `send-key` (keystrokes). Those work
from your config and the `kachel` command, which only you control.
:::

## In the Shortcuts app

Add the **Open URLs** action and give it a link, e.g.
`kachel://workspace/2`. Several in a row do several things:

1. Open URLs `kachel://workspace/2`
2. Open URLs `kachel://layout/full`

To get information back, use **Run Shell Script** with the
[`kachel` command](/kachel/command-line/) instead, e.g.
`/opt/homebrew/bin/kachel query focused` (`/usr/local/bin/kachel` on an
Intel Mac; Shortcuts needs the full path), and **Get Dictionary from Input**
to read its JSON.

### When a Focus turns on

Shortcuts → Automation → **+** → *Focus*: pick a Focus and *When Turning On*,
then the actions. For example, when **Work** turns on, show the "mail"
workspace in Three Columns; when **Do Not Disturb** turns on, show your
writing workspace in Full.

### Siri and Spotlight

A shortcut's name is how you start it: name one "Mail workspace" and say
*"Hey Siri, mail workspace"*, or type its name in Spotlight.

## Launchers and buttons

- **Raycast, Alfred**: a quicklink or a custom web search with the link.
- **Stream Deck**: the *Website* action with the link (turn off "GET request
  in background" so it opens the link).
- **BetterTouchTool, Keyboard Maestro**: their *Open URL* action.

## Which one to use

- **Keys**: everything you do often.
- **Links**: launchers, buttons, Shortcuts and Focus automations.
- **[The `kachel` command](/kachel/command-line/)**: scripts, other bars,
  answers as JSON, and following every change with `kachel subscribe`.
- **[Hooks](/kachel/api/#hooks)**: Kachel runs a command of yours when
  something happens, like switching workspaces or a window opening.
