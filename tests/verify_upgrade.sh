#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
echo "$root"
mkdir -p "$root/.config" "$root/runtime" "$root/data/kwin/scripts"
chmod 700 "$root/runtime"
# Simulate a different cached revision without keeping old releases.
cp -r stage "$root/data/kwin/scripts/stage-shelf"
sed -i 's/Stage Shelf 1.21 ready/Stage Shelf test baseline ready/' "$root/data/kwin/scripts/stage-shelf/contents/ui/main.qml"
printf '[Plugins]\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
env -i HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
  kwin_wayland --virtual --width 2048 --height 1280 --socket test --no-lockscreen --no-kactivities >"$HOME/log" 2>&1 &
  server=$!
  trap "kill $server 2>/dev/null || true; wait $server || true" EXIT
  export WAYLAND_DISPLAY=test
  for n in {1..120}; do test ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" || break; sleep .05; done
  sleep .9
  python3 - <<PY &
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
app=QApplication([])
windows=[QWidget(),QWidget()]
for w in windows:
    w.resize(510,350)
    w.show()
QTimer.singleShot(8500,app.quit)
app.exec()
PY
  client=$!
  sleep 1.1
  python3 tools/check_shelf.py
  grep -Fq "Stage Shelf test baseline ready" "$HOME/log"
  cp -r stage/. "$XDG_DATA_HOME/kwin/scripts/stage-shelf/"
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript stage-shelf
  sleep .4
  qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure
  sleep .8
  python3 tools/check_shelf.py
  # Leave a second script registered when the previous shelf is unloaded.
  # A reused numeric Script path can address that script instead of the shelf.
  echo "print(\"independent probe ready\")" > "$HOME/probe.js"
  probe=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$HOME/probe.js" upgrade-probe)
  [[ $probe =~ ^[0-9]+$ ]]
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript stage-shelf
  sleep .4
  mkdir -p "$XDG_DATA_HOME/kwin/scripts/stage-shelf/contents/v121"
  cp "$XDG_DATA_HOME/kwin/scripts/stage-shelf/contents/ui/main.qml" "$XDG_DATA_HOME/kwin/scripts/stage-shelf/contents/v121/main.qml"
  cp stage/contents/ui/*.frag.qsb "$XDG_DATA_HOME/kwin/scripts/stage-shelf/contents/v121/"
  id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadDeclarativeScript "$XDG_DATA_HOME/kwin/scripts/stage-shelf/contents/v121/main.qml" stage-shelf)
  [[ $id =~ ^[0-9]+$ ]]
  echo "Fresh load $id with probe $probe"
  qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start
  sleep 1.2
  grep -Fq "independent probe ready" "$HOME/log"
  grep -Fq "Stage Shelf 1.21 ready" "$HOME/log"
  qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames |grep -x StageShelfDesktop
  python3 tools/migrate_hide.py
  python3 tools/migrate_hide.py --check
  python3 tools/check_shelf.py | tee "$HOME/final"
  grep -Fq "[[336," "$HOME/final"
  wait "$client"
  kill -TERM "$server"
  status=0; wait "$server" || status=$?
  echo "KWin exit after TERM: $status"
  [[ $status == 15 || $status == 0 ]]
  trap - EXIT
  echo "Clean virtual compositor exit"
'
grep -E 'Error|error|main.qml|shelf04.qml|TypeError' "$root/log" |tail -10 || true
