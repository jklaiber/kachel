#!/bin/bash
# @kachel.title Stop a server on a port
# @kachel.argument Port
# @kachel.choices lsof -nP -iTCP -sTCP:LISTEN | awk 'NR > 1 { n = split($9, a, ":"); print a[n] "  " $1 "\t" a[n] }' | sort -un
#
# "kill-port 3000", or "stop" and pick one of the ports something listens on.
port="$1"
[[ "$port" =~ ^[0-9]+$ ]] || { echo "$port isn't a port" >&2; exit 1; }
pids=$(lsof -t -nP -iTCP:"$port" -sTCP:LISTEN)
[ -n "$pids" ] || { echo "Nothing listens on $port"; exit 0; }
name=$(lsof -nP -iTCP:"$port" -sTCP:LISTEN | awk 'NR == 2 { print $1 }')
kill $pids && echo "Stopped $name on $port"
