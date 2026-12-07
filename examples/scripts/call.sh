#!/bin/bash
# @kachel.title Call in Teams
# @kachel.argument Who
# @kachel.choices cat people.tsv
#
# Calls someone in Microsoft Teams: "call sam". The names come from
# people.tsv next to this script: a name, a tab, the email address.
open "msteams://teams.microsoft.com/l/call/0/0?users=$1"
echo "Calling $1"
