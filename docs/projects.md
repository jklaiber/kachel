---
title: "Projects"
description: "Open a set of apps on their workspaces with one key: your work setup after a restart, in place in seconds."
---

After a restart, or on Monday morning, the same apps go back to the same
workspaces: the terminal and editor on 1, the browser on 2, mail and chat on 3.
A project does that with one key. What isn't running starts, what is moves to
its workspace, and each workspace gets its layout. You stay where you are, and
the windows arrive in the background.

![Settings → Projects: the work project with Terminal and Visual Studio Code on workspace 1 in Tall, Safari on 2 in Full, and Mail, Calendar and Slack on 3 in Column](images/screenshots/settings/projects.png)

## Make a project

The easiest way is **Settings → Projects**.

1. Arrange your apps the way you like them, then click **New Project**. It starts
   as what you have open now: every workspace with windows, the apps on it, and
   its layout.
2. Take out what doesn't belong (the **×** on an app) and add what's missing:
   **Add App** lists the apps that are running, or type an app's name.
   **Add Workspace** adds another, **⊖** takes one out.
3. Give it a name and a **Shortcut**.

**Take from Now** replaces a project's workspaces with what's open now.
**Open Now** opens it, to try it.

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
- **A layout** set for a workspace is applied; *As it is* leaves it alone.
- Workspaces and apps the project doesn't name aren't touched, and you stay on
  the workspace you're on.

A project only arranges: it never closes or quits anything. Opening it twice
does nothing the second time. A project wins over an [app rule](/window-search-and-rules/#app-rules)
for the windows it opens; afterwards the rules apply again.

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
