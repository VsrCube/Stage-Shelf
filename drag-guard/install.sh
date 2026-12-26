#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bin="$HOME/.local/libexec/stage-shelf-drag-guard"
service="${XDG_DATA_HOME:-$HOME/.local/share}/dbus-1/services/local.StageShelf.DragGuard.service"
install -Dm755 build/stage-shelf-drag-guard "$bin"
mkdir -p "$(dirname "$service")"
printf '[D-BUS Service]\nName=local.StageShelf.DragGuard\nExec="%s" -platform wayland\n' "$bin" >"$service"
