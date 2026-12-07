#!/bin/bash
# @kachel.title Open a project
# @kachel.silent
#
# Your git repositories in a second bar menu (kachel menu); the one you pick
# opens in your editor. Change these two to yours:
FOLDER="$HOME/git"
EDITOR_APP="Visual Studio Code"

repos=$(find "$FOLDER" -mindepth 2 -maxdepth 4 -name .git -prune 2>/dev/null | sed "s|/.git$||; s|^$FOLDER/||" | sort)
[ -n "$repos" ] || { echo "No git repositories in $FOLDER" >&2; exit 1; }
pick=$(printf '%s\n' "$repos" | kachel menu -p Project) || exit 0      # esc: nothing
open -a "$EDITOR_APP" "$FOLDER/$pick" 2>/dev/null || open "$FOLDER/$pick"
