#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
echo "$root"
mkdir -p "$root/.config" "$root/runtime" "$root/data/kwin/scripts"
chmod 700 "$root/runtime"
cp -r stage "$root/data/kwin/scripts/stage-shelf"
mkdir -p "$root/data/kwin/effects"
cp -r motion "$root/data/kwin/effects/stage-shelf-motion"
sed -i '/squashEffect.slotWindowMinimized(window);/a\                console.warn("STANDARD_MINIMIZE")' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
sed -i '/w.stageLeaving = leaving;/a\    console.warn("FLIGHT",leaving,angle,target.x,target.y,target.width,target.height)' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
printf '[KDE]\nAnimationDurationFactor=0.25\n' > "$root/.config/kdeglobals"
printf '[Plugins]\nsquashEnabled=false\nstage-shelf-motionEnabled=true\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
python3 - "$root" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])/'data/kwin/scripts/stage-shelf/contents/ui/main.qml'
s=p.read_text().replace("property bool startupEnabled: true","property bool startupEnabled: false")
p.write_text(s[:s.rindex('}')]+'''
    property var swaps: []
    onFrameSwapped: if(probe.running) swaps.push(Date.now())
    NumberAnimation {
        id: probe
        target: list
        property: "opacity"
        from: 0.85
        to: 1
        duration: 1100
        onFinished: if(swaps.length>1) console.warn("SWAPS",swaps.length,swaps[swaps.length-1]-swaps[0])
    }
    onRunningChanged: console.warn("TOGGLED",running)
    Timer {
        property int tick: 0
        running:true
        repeat:true
        interval:400
        onTriggered: {
            if(tick===0 && K.Workspace.stackingOrder.filter(w=>w.normalWindow).length<4) { console.warn("CHECK waiting",K.Workspace.stackingOrder.length); return }
            if (tick===0) {
                const wins=K.Workspace.stackingOrder.filter(w=>w.normalWindow)
                wins[0].minimized=true
                probe.start()
                stage.byApp=false
                stage.toggle()
            }
            if (tick===1) {console.warn("AREA",stage.area,stage.width,stage.height,stage.visible,list.width,list.count,Object.keys(stage.placed).length,K.Workspace.activeWindow.x,K.Workspace.activeWindow.maximizeMode); stage.contentItem.grabToImage(function(image) {console.warn("SAVED",image.saveToFile(Qt.resolvedUrl("preview.png").toString().substring(7)))})}
            if (tick===1 && stage.cards.length) stage.select(stage.cards[0][0])
            if (tick===2 && stage.cards.length) stage.combine(stage.cards[0][0])
            if (tick===3) stage.separate(K.Workspace.activeWindow)
            if (tick===4) stage.toggle()
            if (tick===5) {stage.byApp=true;stage.toggle()}
            if (tick===6) console.warn("STACK",stage.cards.length,stage.cards[0].length)
            if (tick===6) stage.toggle()
            if (tick===7) { stage.byApp=false; stage.toggle() }
            if (tick===8) {
                stage.contentItem.grabToImage(function(image) {image.saveToFile(Qt.resolvedUrl("stable.png").toString().substring(7))})
                stage.dragPoint=Qt.point(505,290)
                stage.dragDistance=390
                stage.dragWindow=stage.cards[0][0]
            }
            if (tick===9) {
                console.warn("GHOST",ghost.visible,ghost.width,ghost.preview)
                const w=stage.dragWindow, drop=stage.dropBounds()
                stage.dragWindow=null
                stage.combine(w,drop)
            }
            if (tick===10) {
                stage.contentItem.grabToImage(function(image){image.saveToFile(Qt.resolvedUrl("settled.png").toString().substring(7))})
                console.warn("DROPPED",K.Workspace.activeWindow.frameGeometry)
                stage.separate(K.Workspace.activeWindow)
                stage.select(stage.cards[0][0])
                stage.select(stage.cards[0][0])
            }
            if (tick===11) stage.toggle()
            if (tick===12) console.warn("RESTORED",stage.windows().map(w=>Math.round(w.width)+"x"+Math.round(w.height)).join(","))
            if(tick===13) {
                const wins=K.Workspace.stackingOrder.filter(w=>w.normalWindow)
                wins.forEach((w,i)=>{
                    w.minimized=false
                    w.frameGeometry=Qt.rect(405,200,[950,510,790,650][i],[360,885,535,640][i])
                })
            }
            if(tick===14) {
                stage.toggle()
            }
            if(tick===15) {
                stage.contentItem.grabToImage(function(image) {image.saveToFile(Qt.resolvedUrl("mixed.png").toString().substring(7))})
                console.warn("ROWS",stage.layoutData.rows.map(m=>m.height).join(","))
            }
            if(tick===16) stage.toggle()
            console.warn("CHECK",tick,stage.running,stage.cards.length,stage.hidden.length,
                K.Workspace.stackingOrder.filter(w=>w.normalWindow && w.minimized).length)
            tick++
            if(tick>16) stop()
        }
    }
}
''')
PY
env -i HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_RULES="kwin_scripting.debug=true" LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
  kwin_wayland --virtual --width 2048 --height 1280 --socket stage-test --no-lockscreen --no-kactivities >"$HOME/log" 2>&1 &
  server=$!
  trap "kill $server 2>/dev/null || true; wait $server || true" EXIT
  export WAYLAND_DISPLAY=stage-test
  for n in {1..120}; do test ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" || break; sleep .05; done
  for n in {1..80}; do
    grep -Fq "Stage Shelf 1.21 ready" "$HOME/log" && break
    sleep .08
  done
  qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames | grep -x StageShelfToggle
  (sleep 1.5; python3 tools/check_shelf.py) &
  python3 - <<PY
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
from PySide6.QtGui import QGuiApplication
app=QApplication([])
wins=[QWidget() for i in range(4)]
for i,w in enumerate(wins):
    w.resize(430,360)
    w.setStyleSheet("background-color: "+["#3872cc","#ea7653","#8b4dcb","#309174"][i])
    w.setWindowTitle("Test "+str(i))
    w.show()

QTimer.singleShot(7700,app.quit)
app.exec()
PY
'
grep -E 'ROWS|DROPPED|GHOST|SWAPS|RESTORED|FLIGHT|TOGGLED|AREA|SAVED|CHECK|stage-shelf|Error|error|is not|ReferenceError' "$root/log" |tail -45
grep -q 'CHECK 0 true 3 3 3' "$root/log"
grep -q 'CHECK 1 true 3 3 3' "$root/log"
grep -q 'CHECK 2 true 2 2 2' "$root/log"
grep -q 'CHECK 4 false 0 0 1' "$root/log"

grep -q 'CHECK 3 true 3 3 3' "$root/log"
grep -q 'CHECK 5 true 1 3 3' "$root/log"
grep -q 'CHECK 6 false 0 0 1' "$root/log"
grep -q 'SAVED true' "$root/log"
grep -q 'STACK 1 3' "$root/log"
if grep -E 'TypeError|ReferenceError|is not a function|transition unavailable|Binding loop' "$root/log"; then exit 1; fi
test "$(grep -c 'TOGGLED true' "$root/log")" -eq 4
test "$(grep -c 'TOGGLED false' "$root/log")" -eq 4
grep -q 'GHOST true' "$root/log"
grep -Eq 'FLIGHT false 0 [0-9]+ [0-9]+ 4[0-9]{2} 4[0-9]{2}' "$root/log"
grep -q 'FLIGHT false 16 ' "$root/log"
grep -q 'CHECK 9 true 2 2 2' "$root/log"
grep -q 'CHECK 11 false 0 0 1' "$root/log"
grep -q 'RESTORED 430x396,430x396,430x396,430x396' "$root/log"
grep -q 'STANDARD_MINIMIZE' "$root/log"
test -s "$root/data/kwin/scripts/stage-shelf/contents/ui/mixed.png"
echo 'Stage Shelf checks passed'
