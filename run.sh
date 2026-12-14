#!/usr/bin/env bash
# Undead Redemption -- run it.  Needs a display (WSL: DISPLAY=:0, WSLg is fine).
set -euo pipefail
cd "$(dirname "$0")"
export DISPLAY="${DISPLAY:-:0}"
LOOM_HUD=0 exec ./build/loom --game res/game/main.lua "$@"
