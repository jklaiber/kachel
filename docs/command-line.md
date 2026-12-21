---
title: "Command line"
description: "The kachel command: switch workspaces, run any command and ask what's where, from scripts, launchers and other bars."
---

Homebrew installs a `kachel` command next to the app. It talks to the running
Kachel, so scripts, launchers (Raycast, Alfred, Shortcuts) and other bars can
switch workspaces or ask what's where.

```bash
kachel workspace 3          # any command from the config's keys
kachel shift 2
kachel next-layout
kachel scratchpad notes
kachel up work              # open a project: its apps on their workspaces
kachel query focused        # JSON
```

Every command from [Keys](/keys/#all-commands) works: write it just like in
`keys:`. Also `kachel settings` opens Kachel's settings; `kachel help` lists the rest.

Add `--window <id>` or `--workspace <name>` to act on a window or workspace
you're not on, and separate several commands with `;`:

```bash
kachel shift 3 --window 4127
kachel layout bsp --workspace 3
kachel "shift 3; workspace 3"
```

For scripts that react to Kachel, and what stays stable from one version to
the next, see the [Scripting API](/api/).

Without a terminal, the same commands work as `kachel://` links, also in the
Shortcuts app: see [Shortcuts and links](/shortcuts/).

## Queries

`kachel query …` prints JSON, for scripts and tools like `jq`:

| Query | What you get |
|---|---|
| `kachel query workspaces` | every workspace: name, layout, which screen shows it, its window IDs |
| `kachel query windows` | every managed window: app, title, workspace, floating, frame |
| `kachel query screens` | every display: name, built-in or not, the workspace on it |
| `kachel query focused` | the workspace you're on and its focused window |
| `kachel query setup` | the display setup that applies now, and the displays connected |

Narrow them down with `--app`, `--workspace` or `--floating` (windows) and
`--visible` (workspaces); all the fields are in the [Scripting API](/api/#queries).

```bash
# The name of the workspace you're on, e.g. for another bar:
kachel query focused | jq -r .workspace.name

# Every Safari window and where it is:
kachel query windows --app Safari | jq '.[] | {title, workspace}'
```

## Picking from a list

`kachel menu` is dmenu for your scripts: it shows the lines it's given in
the bar and prints the one you pick (exit 1 on esc). See
[The bar menu](/menu/#from-your-own-scripts-kachel-menu).

```bash
printf "one\ntwo\n" | kachel menu -p Pick
```

## Events

`kachel subscribe` stays connected and prints a line of JSON each time
something changes, until you stop it or Kachel quits. Other bars and scripts
can follow along without asking every second:

```bash
kachel subscribe workspace focus
# {"event":"workspace","previous":"1","screen":1,"version":1,"visible":["2"],"workspace":"2"}
# {"event":"focus","version":1,"window":{"app":"Safari","bundle-id":"com.apple.Safari","id":4127,"title":"Kachel"},"workspace":"2"}
```

There are events for workspaces, focus, layouts, windows opening and
closing, floating, fullscreen, scratchpads, displays, display setups and the config. Or let
Kachel run a command on any of them with `hooks:` in the config. Both are in
the [Scripting API](/api/#events).

## Good to know

- Exit codes: `0` done, `1` Kachel refused the command (the reason is printed),
  `2` Kachel isn't running. `kachel --json …` prints errors as JSON with a
  code: see [Errors](/api/#errors-and-exit-codes).
- The command reaches Kachel through a socket in
  `~/Library/Application Support/Kachel` that only your user can open.
- Without Homebrew, the command is the app itself:
  `/Applications/Kachel.app/Contents/MacOS/Kachel --ctl workspace 3`.
