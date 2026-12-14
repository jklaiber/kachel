---
title: "The bar menu"
description: "Press one key and the bar becomes a launcher, like dmenu: windows, apps, commands and your own scripts."
---

Press **mod-d** and the bar of the display you're on turns into a menu,
like dmenu: a prompt, what you type, and what matches on the same line. Nothing
opens over your windows.

![The bar menu with "no" typed: the Notes window on workspace 3 first, then the Notes app, the notes scratchpad and Kachel's commands](images/screenshots/bar-menu.png)

It finds:

- your **open windows**: `slack` goes to the Slack window you have open
  (its workspace shows beside it) before it offers the app;
- your **apps**;
- Kachel's own **commands**: a workspace, a layout, a scratchpad, Settings;
- things to do with **the window you're in**: `move 4` (to workspace 4),
  `close`, `master`, `float`, `full`, and to the next display when you have two;
- **keep awake**, like Raycast's caffeinate: `caffeinate 8h` (or `caffeinate 3 hours`,
  any time you like) keeps the Mac awake and fills the cup in the bar,
  `decaffeinate` stops it;
- your **scripts**;
- **sums**: `12*7.5` shows `= 90` first, and ↩ copies it.

With nothing typed, what you used lately comes first, then your windows.

| Key | |
|---|---|
| type | narrow it down (`saf` finds Safari) |
| ← → or ⇥ ⇧⇥ | choose |
| ↩ | open or run it |
| esc | close it |

The calculator knows `+ - * / % ^` and brackets; `x`, `×` and `÷` work too,
and so does a comma for the decimal point (`2,5*2`).

## Your scripts

Every file in `~/.config/kachel/scripts/` is a script in the menu, in any
language. A few comment lines give it a name, arguments and choices; what it
prints last shows in the bar:

```bash
#!/bin/bash
# @kachel.title Call in Teams
# @kachel.argument Who
# @kachel.choices cat people.tsv

open "msteams://teams.microsoft.com/l/call/0/0?users=$1"
echo "Calling $1"
```

Type `call sa`, pick *Sam Huber*, ↩: the bar shows *Calling sam.huber@…*.
How to write one, and everything each line does:
**[Writing scripts](/scripts/)**. Examples to copy are in
[examples/scripts](https://github.com/jklaiber/kachel/tree/main/examples/scripts).

## From your own scripts: `kachel menu`

Like dmenu, `kachel menu` shows the lines it's given in the bar and prints the
one you pick. Esc prints nothing and exits 1, so a script can stop there:

```bash
who=$(printf "Anna Keller\nBen Walter\nSam Huber\n" | kachel menu -p Call) || exit
open "msteams://teams.microsoft.com/l/call/0/0?users=$who"
```

If nothing matches what you typed, ↩ gives what you typed; ⇧↩ always does.
Without lines (from a terminal), `kachel menu` opens the bar menu itself.

## The key

`mod-d` runs `menu` (d for dmenu; option-space is left to Spotlight,
Raycast or Alfred). Another key: see [Keys](/keys/).

```yaml
keys:
  mod-d: menu
```
