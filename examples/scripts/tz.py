#!/usr/bin/env python3
# @kachel.title Time zone
# @kachel.argument Time and zone, e.g. 10:00 IST
import re, sys, subprocess
from datetime import datetime
from zoneinfo import ZoneInfo, available_timezones

# Abbreviations mean different things; pick yours here.
ABBR = {"IST": "Asia/Kolkata", "PST": "America/Los_Angeles", "PDT": "America/Los_Angeles",
        "EST": "America/New_York", "EDT": "America/New_York", "CST": "America/Chicago",
        "MST": "America/Denver", "CET": "Europe/Zurich", "CEST": "Europe/Zurich",
        "BST": "Europe/London", "GMT": "Etc/GMT", "UTC": "UTC", "JST": "Asia/Tokyo",
        "SGT": "Asia/Singapore", "AEST": "Australia/Sydney"}

text = " ".join(sys.argv[1:]).strip()
m = re.match(r"(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s+(.+)$", text, re.I)
if not m:
    sys.exit("Try: tz 10:00 IST")
h, mi, ap, zone = int(m[1]), int(m[2] or 0), (m[3] or "").lower(), m[4].strip()
if ap == "pm" and h < 12: h += 12
if ap == "am" and h == 12: h = 0

def find(z):
    if z.upper() in ABBR:
        return ZoneInfo(ABBR[z.upper()])
    city = z.lower().replace(" ", "_")          # tokyo, new york, zurich …
    for name in available_timezones():
        if name.lower().rsplit("/", 1)[-1] == city:
            return ZoneInfo(name)

tz = find(zone)
if not tz:
    sys.exit(f"Don't know the zone {zone}")
if h > 23 or mi > 59:
    sys.exit(f"{text} isn't a time")
there = datetime.now(tz).replace(hour=h, minute=mi, second=0, microsecond=0)
here = there.astimezone()
out = here.strftime("%H:%M")
subprocess.run("pbcopy", input=out.encode())
day = "" if here.date() == datetime.now().date() else here.strftime(" %a %-d %b")
print(f"{text} = {out} here{day} (copied)")
