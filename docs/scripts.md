---
title: "Writing scripts"
description: "Your own commands in the bar menu: a file, a few comment lines, and what it prints shows in the bar."
---

A script in the [bar menu](/kachel/menu/) is any program in a file: bash,
Python, Ruby, JavaScript, whatever runs on your Mac. Put it in
`~/.config/kachel/scripts/`, and the next time you open the menu (mod-d), it's
there. A few comment lines at the top give it a name and arguments; what it
prints last shows in the bar.

## Your first one

```bash
mkdir -p ~/.config/kachel/scripts
cd ~/.config/kachel/scripts
```

Make a file `hello.sh` in it:

```bash
#!/bin/bash
# @kachel.title Say hello
# @kachel.argument Name

say "Hello $1"
echo "Said hello to $1"
```

Make it executable:

```bash
chmod +x hello.sh
```

Press mod-d and type `hello sam`. The bar shows `hello ›` with `sam` after
it; ↩ runs the script. Your Mac says hello, and for a few seconds the bar
shows *Say hello › Said hello to sam*.

That's all there is to it. The rest of this page is what each line can do.

## The lines at the top

Kachel reads the first lines of the file for these. Each one is optional:

```bash
#!/bin/bash
# @kachel.title Call in Teams
# @kachel.argument Who
# @kachel.choices cat people.tsv
# @kachel.argument Note (optional)
# @kachel.silent
```

| Line | What it does |
|---|---|
| `#!` | the program that runs the file, when it isn't executable |
| `@kachel.title <name>` | its name in the menu |
| `@kachel.argument <hint>` | an argument; the hint shows while you type it |
| `@kachel.argument <hint> (optional)` | an argument you may leave out |
| `@kachel.choices <command>` | choices for the argument above it, as you type |
| `@kachel.silent` | nothing shows in the bar when it's done |

They work after `#`, `//`, `--` or `;`, so every language can have them:

```python
#!/usr/bin/env python3
# @kachel.title Copy a UUID
import uuid, subprocess
u = str(uuid.uuid4())
subprocess.run("pbcopy", input=u.encode())
print(f"{u} copied")
```

```javascript
#!/usr/bin/env node
// @kachel.title Copy a timestamp
const t = String(Math.floor(Date.now() / 1000));
require("child_process").execSync("pbcopy", { input: t });
console.log(`${t} copied`);
```

Kachel reads the first 60 lines of a file. Files whose name starts with a dot,
folders and files over 512 KB aren't scripts.

## Its name, and what you type

Without `@kachel.title`, the file's name is its name: `open-ticket.sh` becomes
*Open ticket*.

You find a script like anything else in the menu: by its name, or by what it
starts with. Two words name it exactly, which matters when it takes an
argument:

- its file's name without the extension: `call` for `call.sh`,
  `kill-port` for `kill-port.sh`;
- the first word of its title: `stop` for *Stop a server on a port*.

## Arguments

Each `@kachel.argument` line is one argument, in order: the first is `$1`, the
second `$2`, and so on (`sys.argv[1]` in Python).

Type the script's name, a space, and the arguments: `call sam`. The prompt
turns into `call ›`, and what you type after it goes to the script. Or pick the
script from the menu and press ↩: the prompt turns into `call ›` the same way,
with the hint where you type.

- Each argument takes one word, and **the last one takes the rest**: with one
  argument, `call sam huber` gives "sam huber". With two, `translate hello
  world fr` gives "hello" and "world fr".
- ↩ with an argument missing does nothing (a beep), unless it's `(optional)`.
  An optional argument left out is simply not passed: `$2` is empty.
- ⌫ on an empty argument goes back to the whole menu.

Every argument is handed over as it is, quoted: spaces, quotes and `$` in what
you type can't run anything.

## Choices as you type

`@kachel.choices` names a command that prints what to pick from, for the
argument on the line above it. As you type, the menu shows the choices that
match; ⇥ and ↓ go through them, ↩ takes the one chosen. ← → still move the
caret.

```bash
#!/bin/bash
# @kachel.title Call in Teams
# @kachel.argument Who
# @kachel.choices cat people.tsv
open "msteams://teams.microsoft.com/l/call/0/0?users=$1"
echo "Calling $1"
```

The command prints one choice a line. With a tab in the line, what's before
the tab is shown and what's after it is what your script gets; without one,
the line is both:

```
Sam Huber	sam.huber@example.com
Anna Keller	anna.keller@example.com
Ben Walter	ben.walter@example.com
```

Here `call sa` shows *Sam Huber*, and ↩ runs the script with
`sam.huber@example.com`.

The command can be anything that prints lines: a file next to the script, a
CLI, a query:

```bash
# @kachel.choices lsof -nP -iTCP -sTCP:LISTEN | awk 'NR > 1 { n = split($9, a, ":"); print a[n] "  " $1 "\t" a[n] }' | sort -un
# @kachel.choices git -C ~/notes ls-files '*.md'
# @kachel.choices ./contacts.py
```

- It runs when you get to the argument, once each time the menu opens, the way
  your script does (see below). Until it's done, you can type as usual.
- It gets 10 seconds; after that the menu goes on without choices.
- If nothing matches what you typed, ↩ passes on what you typed. Choices
  help; they don't limit.

## Where and how it runs

- **In its own folder**, so `./helper.py` or `cat people.tsv` find the files
  next to it.
- **With the usual tools on the `PATH`**: Homebrew's (`/opt/homebrew/bin`,
  `/usr/local/bin`) and Nix's (`~/.nix-profile/bin`,
  `/etc/profiles/per-user/$USER/bin`, `/run/current-system/sw/bin`), before the
  system's. Apps don't get your shell's `PATH`, so this is what makes `jq` or
  `gh` work.
- **Not in your shell.** Your `.zshrc` isn't read: no aliases, no functions,
  no variables you export there. Put what the script needs in it, or run
  `zsh -lc '…'` from it.
- **Without a terminal.** Nothing to read from (stdin is empty), and a script
  that asks a question won't get an answer. To ask, use
  [`kachel menu`](#a-menu-of-its-own) instead.
- **In the background.** The menu closes right away and your window gets the
  focus back; Kachel doesn't wait for the script. A script that takes a minute
  is fine, and so is one that starts an app and ends.

A file that isn't executable runs with the program in its `#!` line, or
`/bin/sh` without one. `chmod +x` is better: then it runs exactly as it would
in your terminal.

## What shows in the bar

When the script ends, **the last line it printed** shows in the bar for a few
seconds, after its name: *Time zone › 10:00 IST = 05:30 here*. Empty lines and
colour codes don't count. Click it to make it go.

- Print nothing, and nothing shows.
- `@kachel.silent` keeps it quiet even when it prints.
- **When it fails** (ends with an exit code other than 0), the bar shows it
  anyway, silent or not: the last line it printed, or else the last line of
  its errors, or else *failed (exit 1)*. So `exit 1` with a message on stderr
  is how a script says what went wrong:

```bash
[[ "$1" =~ ^[0-9]+$ ]] || { echo "$1 isn't a port" >&2; exit 1; }
```

Keep the last line short: the bar is one line, and the rest is cut off.

## A menu of its own

A script can ask you to pick something on its way, in the bar, with
`kachel menu` (installed with Homebrew): give it lines, and it prints the one
you picked. Esc prints nothing and ends with 1, so `|| exit` stops the script
there.

```bash
#!/bin/bash
# @kachel.title Open a project
# @kachel.silent
repo=$(ls ~/git | kachel menu -p Project) || exit 0
open -a "Visual Studio Code" ~/git/"$repo"
```

`-p` is the prompt (`Project ›`); without it, the bar shows the magnifying
glass. ↩ with nothing matching gives what you typed, and ⇧↩ always does.

Unlike `@kachel.choices`, this asks after the script has started, so the list
can depend on what came before. It works from any script or terminal too,
not only from the menu.

## When something doesn't work

- **It isn't in the menu.** Is it in `~/.config/kachel/scripts/` (or a folder
  in `menu-scripts`)? Its name mustn't start with a dot. The menu reads the
  folder each time it opens, so there's nothing to reload.
- **↩ does nothing.** It takes an argument you haven't typed yet; the hint
  says which.
- **It works in the terminal, but not from the menu.** Almost always the
  `PATH` or something from your `.zshrc`. Try it the way Kachel runs it:
  ```bash
  cd ~/.config/kachel/scripts && env -i HOME="$HOME" USER="$USER" PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin ./call.sh sam
  ```
- **It fails without a word.** Kachel's log has its exit code and the last
  line of its errors: `~/Library/Logs/Kachel.log` (or Kachel's menu →
  *Show Log*), lines starting with `bar menu:`.
- **It asks for permission.** Scripts run as Kachel, so a script that uses
  `osascript` to control another app makes macOS ask whether *Kachel* may.
  Allow it once, in the dialog or in System Settings → Privacy & Security →
  Automation.

## Examples

[examples/scripts](https://github.com/jklaiber/kachel/tree/main/examples/scripts)
has some to copy and change: a time in another zone (`tz 10:00 IST`), a Teams
call with names from a file, opening one of your git repositories, dark mode,
stopping a server on a port, and copying your IP address.

```bash
curl -fsSL https://raw.githubusercontent.com/jklaiber/kachel/main/examples/scripts/tz.py -o ~/.config/kachel/scripts/tz.py
chmod +x ~/.config/kachel/scripts/tz.py
```

## More folders

`~/.config/kachel/scripts` is where Kachel looks. To keep scripts somewhere
else, your dotfiles for instance, add the folder in Settings → Scripting, or
list the folders in the [configuration](/kachel/configuration/):

```yaml
menu-scripts: [~/.config/kachel/scripts, ~/dotfiles/scripts]
```
