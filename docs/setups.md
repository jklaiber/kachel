---
title: "Display setups"
description: "Layouts and pinned workspaces for each desk, applied when you plug in or unplug."
---

You work at more than one desk: the MacBook on its own, and at home docked to
two displays with the lid closed. Workspace 9 is best in Full on the laptop and
in Column on the widescreen at home, pinned there. A setup remembers that for
each desk. Kachel recognises the displays you connect and arranges your
workspaces for that desk; unplug, and the MacBook's way is back.

![Settings → Setups: the Home office setup, active, with its two displays and a layout and display per workspace](images/screenshots/settings/setups.png)

## Make a setup

The easiest way is **Settings → Setups**. It shows the displays connected now
and the setup that applies to them.

1. With the displays connected the way you want, click **New Setup from These
   Displays** and give it a name.
2. Choose a layout and a display for the workspaces that should differ.
   Or arrange everything first and click **Take from Now**: every workspace's
   layout as it is, and the workspace each display shows, pinned there.
3. Do the same at your other desks.

A workspace left at **As in General** and **Any display** follows the
settings in General, as it would without setups.

## In config.yaml

```yaml
setups:
  - name: Home office
    displays: [LG ULTRAWIDE, DELL U2723QE]   # part of each display's name
    workspace-layouts: {"9": column}
    workspace-screens: {"9": LG, "8": DELL}
  - name: MacBook
    displays: [builtin]                      # the Mac's own display
    workspace-layouts: {"9": full}
```

`workspace-layouts` and `workspace-screens` work as they do at the top level
([Workspaces and displays](/workspaces/#pinning-workspaces-to-a-display)),
by workspace number or name. A layout must be one of your `layouts:`.

## Which setup applies

- **Exactly these displays.** A setup applies when its displays are connected,
  no more and no fewer. With the lid closed the built-in display isn't there,
  so leave `builtin` out of that setup.
- **Display names**: `builtin` (or `laptop`) is the Mac's own display; anything
  else is part of a display's name, so `LG` finds `LG ULTRAWIDE`. Two displays
  of the same model are both written by that name. `kachel query screens`
  shows the names.
- If more than one setup fits, the first in the list wins.

## What happens when you switch

- **Every time you come into a setup**, its layouts and pins are set again.
  Change workspace 9 to Tall on the MacBook, dock at home, and 9 is in Column
  again; unplug, and it's back to Full. Unless the setup
  [remembers](#come-back-the-way-you-left-it).
- **Each display shows its pinned workspace** when a setup starts to apply,
  also a display that was already connected. A dock often brings its displays
  one at a time, and only the last one makes the setup fit; the result is the
  same as if they had all come at once.
- **Asleep or locked**: plug in or unplug while the Mac sleeps, and the setup
  applies a few seconds after it wakes. While the screen is locked it applies
  at once, and you see it when you unlock.
- **Changes by hand** stay until the next switch. They don't change the setup:
  **Take from Now** or the pickers in Settings do.
- **Workspaces a setup leaves out** keep the layouts and pins from
  `workspace-layouts` and `workspace-screens` (Settings → General). With no
  setup for the displays connected, those apply.
- A workspace that only the last setup gave a layout goes back to the first in
  `layouts:`.

## Come back the way you left it

Rather have a desk the way you left it? Turn on **Come back the way you left
it** for its setup, or in the config:

```yaml
setups:
  - name: Home office
    displays: [LG ULTRAWIDE, DELL U2723QE]
    workspace-layouts: {"9": column}
    remember: true
```

When you disconnect its displays, Kachel notes each workspace's layout and
which workspace each display shows. When you connect them again, that comes
back instead of the setup's layouts and pins. Change a layout during the day,
put workspace 3 on the Dell, unplug in the evening: the next morning it's all
there.

- The first time, and after you change the setup (its displays, layouts or
  pins, also with **Take from Now**), the setup's own layouts and pins apply.
- Kachel keeps how you left each setup through a restart of Kachel or the Mac.
- Pins still decide where a workspace goes when you switch to it.

## For scripts

The `setup` event fires when another setup applies, or none, and
`kachel query setup` tells which one applies now
([Scripting API](/api/#events)). A hook can, for example, open the apps
you use at that desk.
