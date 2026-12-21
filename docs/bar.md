---
title: "The bar"
description: "Kachel's bar along the bottom of every display: workspaces, layout, window titles and widgets, in the style of the macOS menu bar."
---

![The bar: workspaces, layout, window title, network, CPU, memory, date and clock](images/screenshots/bar.png)

Every display gets a second menu bar along the bottom, just above the Dock,
with the same height, font and translucency as the one at the top. Tiled
windows leave room for it.

## Workspaces

<div class="bar-legend not-content">
<div class="bl-item"><div class="bar-look"><span class="bl-ws active">1</span></div><p><b>Solid</b>: the workspace you're in</p></div>
<div class="bl-item"><div class="bar-look"><span class="bl-ws visible has">2</span></div><p><b>Outline</b>: shown on another display</p></div>
<div class="bl-item"><div class="bar-look"><span class="bl-ws has">3</span></div><p><b>Dot</b>: has windows</p></div>
<div class="bl-item"><div class="bar-look"><span class="bl-ws empty">4</span></div><p><b>Dim</b>: empty</p></div>
</div>

Click a workspace to show it on that display.

With `workspaces: {window-counts: true}`, each workspace shows how many windows it has, as
a small number next to it, instead of the dot.

With `workspaces: {app-icons: true}`, each workspace shows the icons of its apps after its
number, once per app and up to three, then "+2" for the rest. They're in full colour on the
workspace you're in and faded on the others, so the one you're in still stands out.

<div class="bar-styles bar-shots not-content">
<div class="bs-item">

`app-icons: false` (the default)

![Workspaces 1 to 9, with a dot under the ones that have windows](images/screenshots/bar-workspaces.png)

A dot under each workspace with windows.

</div>
<div class="bs-item">

`app-icons: true`

![The same workspaces, each followed by the icons of its apps](images/screenshots/bar-workspaces-app-icons.png)

The apps on each workspace, faded where you aren't.

</div>
</div>

## Windows on this workspace

In the Full layout you only see one window. The `title` widget can show the
others, set under `title:`:

<div class="bar-styles not-content">
<div class="bs-item"><code>tabs</code><div class="bar-look"><svg class="bl-layout" viewBox="0 0 18 12" aria-hidden="true"><rect x="2.4" y="0.6" width="13.2" height="10.8" rx="1.4" opacity=".28"/><rect x="0.6" y="3.5" width="16.8" height="7.9" rx="1.4"/></svg><span class="bl-tab">Claude</span><span class="bl-tab focused">Safari</span><span class="bl-tab">Notes</span><span class="bl-tab">Terminal</span></div><p>Every window's name, the focused one highlighted. Click a tab to switch to it.</p></div>
<div class="bs-item"><code>dots</code><div class="bar-look"><svg class="bl-layout" viewBox="0 0 18 12" aria-hidden="true"><rect x="2.4" y="0.6" width="13.2" height="10.8" rx="1.4" opacity=".28"/><rect x="0.6" y="3.5" width="16.8" height="7.9" rx="1.4"/></svg><span class="bl-dots"><i></i><i class="on"></i><i></i><i></i></span><span class="bl-title">Safari</span></div><p>One dot per window, the focused one filled.</p></div>
<div class="bs-item"><code>position</code><div class="bar-look"><svg class="bl-layout" viewBox="0 0 18 12" aria-hidden="true"><rect x="2.4" y="0.6" width="13.2" height="10.8" rx="1.4" opacity=".28"/><rect x="0.6" y="3.5" width="16.8" height="7.9" rx="1.4"/></svg><span class="bl-dim">2/4</span><span class="bl-title">Safari</span></div><p>Which window and how many, next to the layout.</p></div>
<div class="bs-item"><code>off</code><div class="bar-look"><svg class="bl-layout" viewBox="0 0 18 12" aria-hidden="true"><rect x="2.4" y="0.6" width="13.2" height="10.8" rx="1.4" opacity=".28"/><rect x="0.6" y="3.5" width="16.8" height="7.9" rx="1.4"/></svg><span class="bl-title">Safari</span></div><p>Only the focused window's title.</p></div>
</div>

`only-in-full: true` (the default) shows them only in the Full layout,
including `toggle-fullscreen`; in the other layouts you see the windows anyway.

Titles can say a lot (a browser's tab, a chat's channel). `show: app` shows
only each window's app name instead, for the focused window and the tabs.
**Settings → Bar** has the same choices under the `title` widget, with a preview.

## Widgets

| Widget | Shows | Click |
|---|---|---|
| `workspaces` | see above | show it on this display |
| `layout` | a small picture of the layout, like the ones in [Layouts](/layouts/); `layout: {show: name}` shows its name (Tall, Wide, …) instead | |
| `title` | the focused window on that display | |
| `network` | ↓ / ↑ throughput | the connection's name, IP address and router, with a graph of the last two minutes |
| `cpu` | CPU load | a graph and the five busiest of your apps |
| `memory` | memory used | a graph, memory pressure, swap and the five biggest of your apps |
| `keyboard` | the keyboard layout in use (US, CH, DE, …); only with two or more layouts. `keyboard: {labels: {…}}` names them yourself | the list of your layouts, to switch, like the menu bar's |
| `disk` | free space on the startup disk, counted like Finder | every disk with how full it is, and eject for the ones you can |
| `sound` | the volume, as a speaker icon; scroll over it to change it | a volume slider, mute, and where sound goes (speakers, headphones, AirPods, a display) |
| `microphone` | only while an app uses the microphone (orange), or while it's muted | mutes or unmutes it (macOS doesn't tell which app is listening) |
| `keep-awake` | a cup, filled while the Mac is kept awake | keep the Mac and its display awake for 15 minutes, 1, 2, 5 or 8 hours, or until you turn it off. `keep-awake: {durations: [30m, 1h, 8h]}` sets your own times. Also from [the bar menu](/menu/) (`caffeinate 8h`) or the `keep-awake 8h` command |
| `battery` | battery level, like the menu bar's icon; a bolt while plugged in, red below 10 %. `battery: {percentage: false}` shows the icon only. Not shown on Macs without a battery | time left, condition, maximum capacity, cycle count, power adapter, Low Power Mode |
| `date`, `clock` | in the format of `date: {format: …}`, `clock: {format: …}` | a month calendar; with your permission, the day's events from Calendar |
| `badges` | unread counts from the Dock icons (Slack, Mail, Outlook, …), with the app's icon; only while there's a number | the app |
| your own | the first line of a command (see below) | its `click` command |

Clicking a built-in widget opens its details right under it, like Control
Center's; each has a link to Activity Monitor, Settings or Calendar for more.
A click anywhere else, or Escape, closes them. The keyboard label is Kachel's
own: macOS doesn't give apps the menu bar's flag icons. Events in the calendar
need Kachel to be allowed to read your calendars, which it asks only when you
click **Show Events from Calendar…**.

![CPU: a graph of the last two minutes and the five busiest apps](images/screenshots/widgets/cpu.png "CPU")
![Memory: a graph, memory pressure, swap and the biggest apps](images/screenshots/widgets/memory.png "Memory")
![Network: throughput as a graph, the connection, IP address and router](images/screenshots/widgets/network.png "Network")
![Disk: every disk, how full it is, and eject](images/screenshots/widgets/disk.png "Disk")
![Sound: volume, mute and the output device](images/screenshots/widgets/sound.png "Sound")
![Battery: time left, condition, maximum capacity and cycle count](images/screenshots/widgets/battery.png "Battery")
![Date and clock: a month calendar with the day's events](images/screenshots/widgets/date.png "Date and clock")
![Keyboard: your keyboard layouts, to switch](images/screenshots/widgets/keyboard.png "Keyboard")
![Keep awake: for 15 minutes, 1, 2, 5 or 8 hours, or until you turn it off](images/screenshots/widgets/keep-awake.png "Keep awake")

```yaml
bar:
  # The bar as a whole
  enabled: true
  height: auto                 # same as the menu bar, or a number
  font-size: 13
  background: transparent      # or blur
  appearance: auto             # white or black text depending on the wallpaper
  make-way-for-dock: true      # fade out while a hidden Dock slides up

  # Which widgets, in order
  left: [workspaces, layout, title]
  right: [badges, network, cpu, memory, keyboard, battery, date, clock]

  # Each widget's own options (leave a block out for its defaults)
  workspaces:
    hide-empty: false
    window-counts: false
  title:
    show: title                # app: only the app's name
    windows: tabs              # position, dots, tabs or off
    only-in-full: true
  stats:
    interval: 2                # seconds between cpu / memory / network updates
  keyboard:
    labels: {}                 # e.g. {"custom-us-altgr-intl": US+}
  battery:
    percentage: true           # false: icon only
  keep-awake:
    durations: [15m, 1h, 2h, 5h, 8h]   # the choices; "until I turn it off" is always there
  date:
    format: "EEE d MMM"
  clock:
    format: "HH:mm"
  badges:
    apps: []                   # bundle IDs or names; [] = every app with a badge
```

## Unread counts

`badges` shows the red numbers of the Dock icons in the bar, with the app's
icon: unread messages in Slack, mails in Mail or Outlook, and so on. Kachel
reads them from the Dock every few seconds, so it works for any app that shows
a badge, without scripts. Nothing unread, nothing shown. Click one to go to
that app. To show only some apps, in that order:

```yaml
bar:
  badges:
    apps: [com.tinyspeck.slackmacgap, Microsoft Outlook]
```

## Your own widgets

A widget of yours shows the first line a shell command prints, in the bar's
style. **Settings → Bar → Your Widgets** adds and edits them (name, command,
interval, icon, click), and they're placed like the built-in widgets. In the
file, define it under `widgets:` and put its name in `left` or `right`:

```yaml
bar:
  right: [vpn, badges, cpu, clock]
  widgets:
    vpn:
      run: "scutil --nc status 'Work VPN' | head -1"   # a shell command
      interval: 10                                        # seconds, at least 2
      icon: lock.fill                                     # an SF Symbol, optional
      click: "open -a 'Cisco Secure Client'"              # optional
```

- The command runs with `/bin/sh`, with Homebrew's and Nix's tools on the
  `PATH`. Your `.zshrc` isn't read: for an alias or a function, use
  `run: "zsh -lc 'mytool status'"`.
- It's stopped after 2 seconds, and only the first 40 characters of its first
  line are shown. Nothing printed: nothing shown.
- It only runs while the widget is in the bar.

## Settings, right-click menu and Dock

**Settings → Bar** has all of this page: the appearance, then each side's
widgets in order with their options beneath them. Drag a widget by its grip to reorder it,
also to the other side, or right-click it.

Right-click the bar for **Show in Bar** (switch widgets on and off), Settings,
the shortcut overview, the welcome window, [the tour](/getting-started/#the-tour), **Pause Tiling** (checked while
paused; windows stay where they are), Re-tile, Reload Config, Edit Config,
Show Log and Quit.

`menubar-icon: true` adds the same menu as an icon to the top menu bar.
`menubar-icon: workspace` shows the workspace you're in there instead (just
its outline while tiling is paused). Its menu starts with every workspace and
how many windows it has (click one to go there). Also in Settings → General.

```yaml
menubar-icon: workspace   # true: the Kachel icon; workspace: the workspace you're in; false: none
```

Problems (no Accessibility permission, a config error, a hotkey another app
has taken) show up in the bar in orange.

Drag a window by its title bar onto a workspace in the bar to send it there.

With the Dock set to hide automatically (recommended), it slides up over the
bar when you move the pointer to the bottom edge. `make-way-for-dock` fades the
bar out on that screen while the Dock is there, and back in once it hides again.
Set it to `false` to keep the bar in place.

## VoiceOver and display settings

Kachel follows System Settings → Accessibility:

- **VoiceOver** reads the bar item by item: each workspace (current, on
  another display, how many windows), the layout, the title and every widget.
  Workspaces, window tabs and widgets that open something are buttons. A
  workspace switch or a new layout moves windows but not VoiceOver's cursor,
  so Kachel says it: *"Workspace 2, 3 windows"*, *"Layout Full"*. Window
  search reads out the selected window as you move through the list, and the
  app-rule picker says which keys do what.
- **Reduce Transparency** makes the bar solid, in light or dark mode, like
  the menu bar.
- **Increase Contrast** uses macOS's high-contrast colours in the bar.
- **Reduce Motion**: the bar and the shortcut overview appear and disappear
  without fading.
