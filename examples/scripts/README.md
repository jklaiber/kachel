# Scripts for the bar menu

Examples for the [bar menu](https://jklaiber.github.io/kachel/menu/) (mod-d).
Copy the ones you want into `~/.config/kachel/scripts/` and change them to
suit you:

```bash
cp tz.py ~/.config/kachel/scripts/
```

| Script | Type | What it does |
|---|---|---|
| [tz.py](tz.py) | `tz 10:00 IST` | a time somewhere else in yours, copied |
| [call.sh](call.sh) | `call sam` | a Teams call; the names come from [people.tsv](people.tsv) (copy it too) |
| [projects.sh](projects.sh) | `open` | picks one of your git repositories and opens it in your editor |
| [dark-mode.sh](dark-mode.sh) | `dark` | dark mode on or off |
| [kill-port.sh](kill-port.sh) | `stop 3000` | stops what listens on a port; offers the ports in use |
| [ip.sh](ip.sh) | `ip` | copies your public IP address |

Each one shows something a script can do:

- **an argument** (`# @kachel.argument`): tz, call, kill-port
- **choices as you type** (`# @kachel.choices`): from a file in call, from a
  command in kill-port
- **its last line in the bar**: tz, ip, kill-port
- **quiet** (`# @kachel.silent`): dark-mode, projects
- **a menu of its own**, with `kachel menu` (installed with Homebrew): projects

They need nothing beyond macOS (tz: Python 3.9 or later, which macOS's
`python3` is). How scripts work: [The bar menu](https://jklaiber.github.io/kachel/menu/).
