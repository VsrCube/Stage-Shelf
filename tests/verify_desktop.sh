#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
echo "$root"
mkdir -p "$root/.config" "$root/runtime" "$root/data/kwin/scripts" "$root/data/kwin/effects" "$root/Desktop"
chmod 700 "$root/runtime"
cp -r stage "$root/data/kwin/scripts/stage-shelf"
cp -r motion "$root/data/kwin/effects/stage-shelf-motion"
printf '[Plugins]\nsquashEnabled=false\nstage-shelf-motionEnabled=true\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
printf '[ActionPlugins][0]\nLeftButton;NoModifier=local.stageshelf.reveal\nRightButton;NoModifier=org.kde.contextmenu\n' > "$root/.config/plasma-org.kde.plasma.desktop-appletsrc"
echo "XDG_DESKTOP_DIR=\"$root/Desktop\"" >"$root/.config/user-dirs.dirs"
mkdir "$root/Desktop/Folder"
f="$root/data/kwin/scripts/stage-shelf/contents/ui/main.qml"
sed -i '/function revealDesktop(fromWallpaper=true) {/a\        console.warn("ACTION",stage.running,!!stage.parked,stage.front)' "$f"
sed -i '/^    id: stage$/a\    Timer { interval:100;repeat:true;running:true; property string last:""; onTriggered:{const state=[stage.running,!!stage.parked,stage.cards.length,stage.hidden.length,stage.windows().filter(w=>!w.minimized).length,stage.visible].join(" "); if(last!==state){last=state;console.warn("STATE",state)}}}' "$f"
sed -i '/w.stageLeaving = leaving;/a\    console.warn("FLIGHT",leaving)' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
if [[ ${2:-} == grouped ]]; then
    sed -i '/^    id: stage$/a\    Timer { interval:120; repeat:true; running:true; onTriggered: {if (stage.running && stage.hidden.length===2 && stage.cards.length){stop(); stage.combine(stage.cards[0][0])}}}' "$f"
fi
sed -i '/shelf.returnAccepted = true;/a\        console.warn("FLIGHT",true,"thumbnail")' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
gcc -Wall -o "$root/test_pointer" tests/test_pointer.c $(pkg-config --cflags --libs libei-1.0 gio-unix-2.0)
env -i COUNT="${1:-3}" HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" WAYLAND_DISPLAY=stage-test KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
  kwin_wayland --virtual --width 2048 --height 1280 --socket stage-test --no-lockscreen >"$HOME/log" 2>&1 &
  server=$!
  trap "kill $server 2>/dev/null || true; wait $server || true" EXIT
  export WAYLAND_DISPLAY=stage-test
  for n in {1..120}; do test ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" || break; sleep .05; done
  sleep .9
  qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames | grep StageShelf || true
  /usr/lib/kactivitymanagerd >"$HOME/activities-log" 2>&1 &
  sleep 1
  QT_PLUGIN_PATH="$PWD/desktop-click/build" plasmashell --no-respawn >"$HOME/shell-log" 2>&1 &
  plasma=$!
  trap "kill $plasma 2>/dev/null || true; wait $plasma || true; kill $server 2>/dev/null || true; wait $server || true" EXIT
  sleep 3
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "print(desktops().length)" || true
  export STAGE_TEST_PID=$server CLICK_CASE=desktop
  (sleep 1.4; "$HOME/test_pointer") &
  clicks=$!
  python3 - <<PY
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
app=QApplication([])
import os
wins=[QWidget() for _ in range(int(os.environ["COUNT"]))]
for i,w in enumerate(wins):
    w.setWindowTitle("Test "+str(i))
    w.resize(520,410)
    w.show()
QTimer.singleShot(5600,app.quit)
app.exec()
PY
  wait "$clicks"
  kill -0 "$plasma"
  kill -0 "$server"
  kill "$plasma"; wait "$plasma" || true
  kill -TERM "$server"
  status=0; wait "$server" || status=$?
  echo "KWin exit after TERM: $status"
  [[ $status == 15 || $status == 0 ]]
  trap - EXIT
' 2>"$root/bus-log"
grep -E 'STATE|ACTION|FLIGHT|stage-shelf|Error|error|is not|ReferenceError' "$root/log"|tail -34
grep -Ei 'stageshelf|containmentaction|[Ee]rror' "$root/shell-log"|head -8 || true
test "$(grep -c 'qml: ACTION' "$root/log")" -eq 2
grep -q 'js: FLIGHT false' "$root/log"
test "$(grep -c 'js: FLIGHT true' "$root/log")" -ge "${1:-3}"
if grep -Eq 'STATE true true [1-9]+ [1-9]+ 0 false' "$root/log"; then exit 1; fi
if [[ ${1:-3} == 1 ]]; then
  grep -q 'STATE true true 1 1 0 true' "$root/log"
  test "$(grep -c 'STATE true false 0 0 1 false' "$root/log")" -ge 2
elif [[ ${2:-} == grouped ]]; then
  grep -q 'STATE true true 1 3 0 true' "$root/log"
  test "$(grep -c 'STATE true false 1 1 2 true' "$root/log")" -ge 2
else
  grep -q 'STATE true true 1 3 0 true' "$root/log"
  test "$(grep -c 'STATE true false 1 2 1 true' "$root/log")" -ge 2
fi
echo 'Desktop test passed'
