#!/bin/bash
# @kachel.title Toggle dark mode
# @kachel.silent
#
# The first time, macOS asks whether Kachel may control System Events.
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to not dark mode'
