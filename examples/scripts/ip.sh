#!/bin/bash
# @kachel.title Copy my IP address
#
# Your public address (asked of api.ipify.org) goes to the clipboard; the bar
# shows your address in this network too.
public=$(curl -fsS --max-time 5 https://api.ipify.org) || { echo "No answer from api.ipify.org" >&2; exit 1; }
printf %s "$public" | pbcopy
here=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null)
echo "$public copied${here:+ · here $here}"
