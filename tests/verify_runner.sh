#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
echo "$root"
mkdir -p "$root/.config" "$root/runtime" "$root/data/kwin/scripts" "$root/data/kwin/effects"
chmod 700 "$root/runtime"
cp -r stage "$root/data/kwin/scripts/stage-shelf"
cp -r motion "$root/data/kwin/effects/stage-shelf-motion"
printf '[Plugins]\nsquashEnabled=false\nstage-shelf-motionEnabled=true\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
f="$root/data/kwin/scripts/stage-shelf/contents/ui/main.qml"
python3 - "$f" <<'PYTEST'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
p.write_text(s[:s.rindex('}')]+'''
    // Model the empty foreground of a layout without a wallpaper restore target.
    K.ShortcutHandler {
        name: "RunnerTestEmpty"
        text: "Empty test layout"
        sequence: ""
        onActivated: {
            stage.revealDesktop(false)
            stage.parked=""
        }
    }
    Timer {
        interval: 20
        repeat: true
        running: true
        property string last: ""
        onTriggered: {
            const a=K.Workspace.activeWindow
            const state=[a?.resourceClass || "none",stage.windows().length,
                         stage.windows().filter(w=>!w.minimized).length,
                         !!stage.front,!!stage.parked,stage.wallpaper,stage.visible,stage.exposure].join(" ")
            if(last!==state) { last=state; console.warn("FOCUS",state) }
        }
    }
    Connections {
        target: K.Workspace
        function onWindowActivated(w) { if(w) console.warn("ACTIVE",w.resourceClass) }
    }
}
''')
PYTEST
env -i HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" WAYLAND_DISPLAY=stage-test KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail <<'TEST' 2>"$root/bus-log"
kwin_wayland --virtual --width 1600 --height 900 --socket stage-test --no-lockscreen >"$HOME/log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true; wait "$server" || true' EXIT
for n in {1..120}; do test ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" || break; sleep .05; done
sleep 1
/usr/lib/kactivitymanagerd >"$HOME/activities-log" 2>&1 &
sleep .5
plasmashell --no-respawn >"$HOME/shell-log" 2>&1 &
plasma=$!
sleep 3
python3 - <<'PY' >"$HOME/client" 2>&1 &
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
app=QApplication([])
app.setDesktopFileName("local.test.runnerclient")
wins=[QWidget(),QWidget()]
for w in wins:
    w.resize(510,350)
    w.show()
QTimer.singleShot(17000,app.quit)
app.exec()
PY
client=$!
sleep 1.3
shortcut() { qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut "$1"; }
shortcut RunnerTestEmpty
sleep 1
cp "$HOME/log" "$HOME/before"
krunner >"$HOME/runner" 2>&1 &
runner=$!
sleep 1.3
toggle() { qdbus6 org.kde.krunner /App org.kde.krunner.App.toggleDisplay; sleep .65; }
toggle
toggle
toggle
cp "$HOME/log" "$HOME/after"
kill "$plasma" || true
kill "$client" || true
kill "$runner" || true
kill -0 "$server"
TEST
grep -E 'FOCUS|ACTIVE|ReferenceError|TypeError|Binding loop' "$root/log" | tail -32
tail -n +"$(( $(wc -l <"$root/before") +1 ))" "$root/after" > "$root/during"
grep -q 'FOCUS .* 2 0 false false false' "$root/before"
test "$(grep -c 'FOCUS krunner 2 0 false false false true 1$' "$root/during")" -eq 2
if grep -Eq 'ACTIVE local.test.runnerclient|FOCUS .* 2 [12] |ReferenceError|TypeError' "$root/during";then exit 1;fi
echo "KRunner kept the desktop empty"
