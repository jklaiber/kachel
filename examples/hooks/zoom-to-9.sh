#!/bin/sh
# Zoom's small windows go to workspace 9, floating; the main window stays put.
# A hook (Settings → Scripting, or hooks: in the config):
#   window-opened: ~/bin/zoom-to-9.sh
[ "$KACHEL_WINDOW_BUNDLE_ID" = us.zoom.xos ] || exit 0
[ "$KACHEL_WINDOW_TITLE" = "Zoom Workplace" ] && exit 0
id=$KACHEL_WINDOW_ID
kachel "shift 9 --window $id; toggle-float --window $id"
