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
sed -i '/^    id: stage$/a\    Timer { interval:40;repeat:true;running:true; property string last:""; onTriggered:{const a=K.Workspace.activeWindow; const state=[stage.running,stage.visible,stage.autoHide,stage.cards.length,a?.resourceClass,stage.focused?.resourceClass,stage.windows().length,stage.windows().filter(w=>!w.minimized).length].join(" ");if(last!==state){last=state;console.warn("WIDGET",state)}}}\n    Connections {target:K.Workspace; function onWindowAdded(w){ if(w && stage.isPlasma(w))console.warn("SHELL",w.resourceClass,w.width,w.height)}}' "$f"
env -i TEST_MODE="${1:-max}" HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" WAYLAND_DISPLAY=stage-test KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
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
  python3 - <<PY &
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
import os
app=QApplication([])
app.setDesktopFileName("local.test.widgetclient")
a,b=QWidget(),QWidget()
a.resize(510,390)
a.show()
QTimer.singleShot(480,b.showMaximized if os.environ["TEST_MODE"]=="max" else b.showFullScreen)
QTimer.singleShot(6500,app.quit)
app.exec()
PY
  client=$!
  sleep 2.3
  cp "$HOME/log" "$HOME/before"
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu
  sleep 1.3
  cp "$HOME/log" "$HOME/after"
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu
  sleep .8
  kill "$client" || true
  kill -0 "$plasma"
  kill -0 "$server"
  kill "$plasma"; wait "$plasma" || true
  kill -TERM "$server"
  status=0; wait "$server" || status=$?
  echo "KWin exit after TERM: $status"
  [[ $status == 15 || $status == 0 ]]
  trap - EXIT
' 2>"$root/bus-log"
grep -E 'WIDGET|SHELL|ReferenceError|TypeError|Binding loop|non-bindable' "$root/after" | tail -16
grep -q 'WIDGET true false true 1 local.test.widgetclient local.test.widgetclient 2 1' "$root/before"
tail -n +"$(( $(wc -l <"$root/before") +1 ))" "$root/after" > "$root/open"
grep -Eq 'SHELL|WIDGET .*plasmashell' "$root/open"
if grep -Eq 'WIDGET true true|WIDGET true false false|ReferenceError|TypeError' "$root/open";then exit 1;fi
echo "Launcher test passed"
