#!/bin/bash
# Render the demo video with Kachel's own bar, menu and layouts and made-up
# windows (see Sources/Kachel/ScreenshotsVideo.swift), and its still pictures:
# the player's on the homepage, and the one with a play button in the README.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swift build
"$(swift build --show-bin-path)/Kachel" --render-video build/kachel.mp4
cp build/kachel.mp4 website/public/kachel.mp4
cp build/kachel-poster.jpg website/public/kachel-poster.jpg
cp build/kachel-play.jpg docs/images/video.jpg
