---
title: "Scripting API"
description: "Program Kachel from any language: commands for any window or workspace, JSON queries, events, hooks, and a versioned contract."
---

Everything Kachel does, a script can do too, from the shell or any language
that can start a process. The `kachel` command is the API: commands, JSON
queries, a stream of events, and hooks that run when something happens.

What it prints is a contract. It has a version, it is described in a
[JSON Schema](https://github.com/jklaiber/kachel/blob/main/schemas/kachel-api-v1.json),
and the tests check every query and every event against that schema.

## The promise

- **Version 1** is what you see on this page. `kachel version --json` prints it
  as `api`, and every event carries `"version": 1`.
- Within a version, fields are **only added**: none is renamed, removed or
  changes its type, and no error code changes its meaning. Ignore fields you
  don't know.
- Anything that would break a script gets a new version, announced in the
  [changelog](/kachel/changelog/).

```bash
kachel version --json
# {"api":1,"app":"0.1.38"}
```

## Commands for any window or workspace

Every command from [Keys](/kachel/keys/#all-commands) works as `kachel <command>`,
on the window and workspace you're on. Add `--window <id>` or
`--workspace <name>` to act somewhere else. You stay where you are.

```bash
kachel shift 3 --window 4127          # that window to workspace 3
kachel toggle-float --window 4127
kachel close --window 4127
kachel focus --window 4127            # go to it, wherever it is
kachel layout bsp --workspace 3       # a workspace you're not on
kachel inc-master --workspace web     # by name, or by number
```

Window IDs come from `kachel query windows` or from an event.

| With | These commands |
|---|---|
| `--window <id>` | `focus`, `shift`, `shift-to-screen`, `shift-to-next-screen`, `shift-to-prev-screen`, `toggle-float`, `close`, `swap-master`, `swap-down`, `swap-up`, `taller`, `shorter` |
| `--workspace <name>` | `layout`, `next-layout`, `prev-layout`, `reset-sizes`, `inc-master`, `dec-master`, `shrink`, `expand`, `toggle-fullscreen` |

### Several at once

Separate commands with `;` and they run in order, up to the first that fails.
`spawn` takes the rest of the line, since that's shell.

```bash
kachel "shift 3; workspace 3"
kachel "workspace 2; layout tall; spawn open -a Safari"
```

## Queries

`kachel query <what>` prints JSON:

| Query | What you get | Filters |
|---|---|---|
| `windows` | every managed window: `id`, `app`, `bundle-id`, `title`, `pid`, `workspace`, `floating`, `visible`, `focused`, `frame` | `--app <name or bundle ID>`, `--workspace <name>`, `--floating` |
| `workspaces` | every workspace: `index`, `name`, `layout`, `screen`, `visible`, `focused`, `windows`, `focused-window` | `--visible` |
| `screens` | every display: `index`, `name`, `builtin`, `focused`, `workspace`, `frame` | |
| `focused` | `workspace` and `window` (`null` on an empty workspace) | |
| `setup` | the [display setup](/kachel/setups/) that applies: `setup` (`null` if none), `displays` (connected now, as a setup names them), `setups` (every setup's name) | |

```bash
kachel query windows --app Safari | jq -r '.[].title'
kachel query windows --workspace 3 | jq length
kachel query workspaces --visible | jq -r '.[].name'
```

## Events

`kachel subscribe [events…]` stays connected and prints a line of JSON each
time something changes. Name the events you want, or none for all of them.
Right away you get where things are now: `workspace`, `layout` and `focus`.

| Event | When | Fields |
|---|---|---|
| `workspace` | you switch workspace, or a display shows another one | `workspace`, `previous`, `screen`, `visible` (the workspace on each display) |
| `focus` | another window gets focus, or its title changes | `workspace`, `window` (`id`, `app`, `bundle-id`, `title`; `null` on an empty workspace) |
| `layout` | a workspace changes layout | `workspace`, `layout` (`paused` while tiling is paused) |
| `windows` | a workspace's windows change | `workspace`, `windows` (its window IDs) |
| `window-opened` | Kachel manages a new window | `window` (`id`, `app`, `bundle-id`, `title`, `workspace`, `floating`) |
| `window-closed` | a window is gone | `window` (`id`, `app`, `bundle-id`, `workspace`) |
| `floating` | a window floats, or is tiled again | `window` (its ID), `floating` |
| `fullscreen` | a workspace goes fullscreen, or back | `workspace`, `fullscreen` |
| `scratchpad` | a scratchpad is shown or put away | `name`, `visible` |
| `tiling` | tiling is paused or resumed | `paused` |
| `screens` | a display is connected or disconnected | `screens` (`index`, `name`, `workspace` each) |
| `setup` | another [display setup](/kachel/setups/) applies, or none | `setup`, `previous` (names or `null`), `displays` |
| `config` | the config was read again | `reloaded`, `error` (why it was refused, or `null`) |

Every event also has `event` (its name) and `version`. `window-opened` comes
before the `focus` and `windows` events of the same change.

```bash
kachel subscribe window-opened
# {"event":"window-opened","version":1,"window":{"app":"Safari","bundle-id":"com.apple.Safari","floating":false,"id":4127,"title":"Start Page","workspace":"1"}}
```

## Hooks

A hook is a shell command Kachel runs on an event, so nothing has to keep
running in the background. Add them in Settings → Scripting, or under
`hooks:` in the config: one command or a list per event.

```yaml
hooks:
  workspace: sketchybar --trigger kachel_workspace
  window-opened:
    - ~/bin/place-window.sh
  config: osascript -e 'display notification "Config reloaded" with title "Kachel"'
```

The event is in the environment:

| Variable | What |
|---|---|
| `KACHEL_EVENT` | the event's name |
| `KACHEL_JSON` | the whole event, as `kachel subscribe` prints it |
| `KACHEL_<FIELD>` | each field: `KACHEL_WORKSPACE`, `KACHEL_PREVIOUS`, `KACHEL_LAYOUT` |
| `KACHEL_<FIELD>_<FIELD>` | nested ones: `KACHEL_WINDOW_ID`, `KACHEL_WINDOW_APP`, `KACHEL_WINDOW_BUNDLE_ID` |

Names are upper case with `-` as `_`. Lists are joined with spaces
(`KACHEL_VISIBLE="1 4"`), `true` and `false` stay words, and `null` is empty.

Hooks run in the background, like `spawn`, with Homebrew's and Nix's tools
on the `PATH` (so `kachel`, `jq` and `sketchybar` are found). If one fails,
the log says so: `~/Library/Logs/Kachel.log`.

### A hook that places windows

Your own rules, in any language. This one sends Zoom's small windows to
workspace 9, floating, and leaves the main window where it is
([examples/hooks](https://github.com/jklaiber/kachel/tree/main/examples/hooks)):

```bash
#!/bin/sh
# ~/bin/zoom-to-9.sh, as a hook:  window-opened: ~/bin/zoom-to-9.sh
[ "$KACHEL_WINDOW_BUNDLE_ID" = us.zoom.xos ] || exit 0
[ "$KACHEL_WINDOW_TITLE" = "Zoom Workplace" ] && exit 0
id=$KACHEL_WINDOW_ID
kachel "shift 9 --window $id; toggle-float --window $id"
```

## Errors and exit codes

| Exit code | Means |
|---|---|
| `0` | done |
| `1` | Kachel refused it (the reason is printed on standard error) |
| `2` | Kachel isn't running |

With `kachel --json …` the error is printed as JSON on standard output, with
a code to check instead of the message:

```bash
kachel --json close --window 99999
# {"error":"no-window","message":"there's no window 99999 (kachel query windows)"}
```

| Code | Means |
|---|---|
| `not-running` | Kachel isn't running |
| `not-managing` | Kachel can't manage windows yet (Accessibility permission) |
| `bad-command` | no such command, or it couldn't run |
| `bad-option` | an option the command doesn't take, or a wrong value |
| `no-window` | there's no window with that ID |
| `no-workspace` | there's no workspace with that name or number |
| `bad-query` | no such query |

## From other languages

Run `kachel` and read its output. A Python example that follows focus:

```python
import json, subprocess

with subprocess.Popen(["kachel", "subscribe", "focus"], stdout=subprocess.PIPE, text=True) as p:
    for line in p.stdout:
        event = json.loads(line)
        window = event["window"]
        print(window["app"] if window else "(empty)", "on", event["workspace"])
```

The schema at
[`schemas/kachel-api-v1.json`](https://github.com/jklaiber/kachel/blob/main/schemas/kachel-api-v1.json)
can generate types for your language (for example with `quicktype`).
