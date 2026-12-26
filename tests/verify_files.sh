#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CLICK_CASE="${1:-files}"
root=$(mktemp -d)
echo "$root"
mkdir -p "$root/.config" "$root/runtime" "$root/data/kwin/scripts" "$root/data/kwin/effects" "$root/Source" "$root/Received"
chmod 700 "$root/runtime"
cp -r stage "$root/data/kwin/scripts/stage-shelf"
cp -r motion "$root/data/kwin/effects/stage-shelf-motion"
printf 'stage test\n' >"$root/Source/Transfer.txt"
if [[ "$CLICK_CASE" == files-multi-batch ]]; then
    printf '\x00\xFF\x01' >"$root/Source/second file.bin"
    printf '<svg xmlns="http://www.w3.org/2000/svg"/>' >"$root/Source/Image.svg"
fi
printf '[Plugins]\nsquashEnabled=false\nstage-shelf-motionEnabled=true\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
python3 - "$root/data/kwin/scripts/stage-shelf/contents/ui/main.qml" "$CLICK_CASE" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text().replace('    id: stage\n','''    id: stage
    onGuardReadyChanged: console.warn("GUARD",guardReady)
    onCarryingChanged: console.warn("CARRY",carrying)
    onCarryTileChanged: console.warn("HOLD",carryTile?.gid,Date.now())
    Timer {
        interval: 65; repeat: true; running: stage.running
        property string last: ""
        onTriggered: {
            const tile=list.itemAtIndex(0)
            if (!tile || !tile.frontLayer || !stage.visible) return
            const r=tile.frontLayer.mapToItem(stage.contentItem,0,0,tile.frontLayer.width,tile.frontLayer.height)
            const dims=[stage.covered,stage.width,stage.cardW,stage.cardH,Math.round(r.width),Math.round(r.height),tile.surface.yaw].join(" ")
            if(last!==dims && (tile.surface.yaw===0 || tile.surface.yaw===stage.tilt)) {last=dims; console.warn("DIM",dims)}
        }
    }
    Timer {
        running: stage.running; interval: 100; repeat: true
        property string last: ""
        onTriggered: {
            if(stage.carrySlots && !stage.picker) {
                console.warn("SLOTS",stage.y,stage.height,stage.cards.length,stage.layoutData.rows.map(row=>row.center+row.offset).join(","))
            }
            if(!stage.carrying && stage.cards.length===2)
                console.warn("FIRST_CARD",stage.cards[0][0]?.caption)
            const state=[K.Workspace.activeWindow?.caption,stage.visible,stage.cards.length,
                         stage.width,stage.cardW,stage.cardH,stage.picker || "compact"].join(" ")
            if(last!==state) { last=state; console.warn("FILE_STATE",state) }
        }
    }
''').replace('                openCard(w,tile.gid)', '                console.warn("SWITCH_FILE",w.caption,Date.now()); openCard(w,tile.gid)').replace('            stage.picker=id', '            stage.picker=id; console.warn("FILE_PICKER",id)')
if sys.argv[2]=="files-mixed":
    s=s.replace('    id: stage\n','''    id: stage
    Timer {
        running: stage.running; interval: 80; repeat: true
        onTriggered: {
            if(K.Workspace.activeWindow?.caption!=="source" || stage.cards.length!==2) return
            const [a,b]=stage.cards.map(row=>row[0])
            if(!a || !b || stage.appId(a)===stage.appId(b)) return
            stop()
            stage.groups[stage.key(a)]=stage.groups[stage.key(b)]="set-test"
            stage.update()
            console.warn("MIXED_FIRST",stage.cards[0][0].caption)
        }
    }
''')
p.write_text(s)
PY
HOME="$root" XDG_DATA_HOME="$root/data" bash drag-guard/install.sh
gcc -Wall -o "$root/test_pointer" tests/test_pointer.c $(pkg-config --cflags --libs libei-1.0 gio-unix-2.0)
env -i CLICK_CASE="$CLICK_CASE" HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 WAYLAND_DISPLAY=stage-test LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
  kwin_wayland --virtual --width 2048 --height 1280 --socket stage-test --no-lockscreen --no-kactivities >"$HOME/log" 2>&1 &
  server=$!
  trap "kill $server 2>/dev/null || true; wait $server || true" EXIT
  for n in {1..120}; do test ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" || break; sleep .05; done
  export STAGE_TEST_PID=$server
  sleep .8
  python3 -u tests/verify_file_client.py target > "$HOME/target" 2>&1 &
  target=$!
  sleep .65
  if [[ "$CLICK_CASE" == *-multi* || "$CLICK_CASE" == files-mixed ]]; then
    python3 -u tests/verify_file_client.py middle > "$HOME/middle" 2>&1 &
    middle=$!
    sleep .75
  fi
  if [[ "$CLICK_CASE" == files-dolphin* ]]; then
    dolphin --new-window "$HOME/Source" >"$HOME/source" 2>&1 &
  else
    python3 -u tests/verify_file_client.py source >"$HOME/source" 2>&1 &
  fi
  source=$!
  sleep 1.6

  if [[ "$CLICK_CASE" == files-label* ]]; then
    (sleep 1.96; spectacle -b -n -f -o "$HOME/shot1.png"; sleep .62; spectacle -b -n -f -o "$HOME/shot2.png") >"$HOME/shot-log" 2>&1 &
  fi
  if [[ "$CLICK_CASE" == *-multi* ]]; then
    # The virtual compositor may focus either test client first on startup.
    export FIRST_CARD=$(grep FIRST_CARD "$HOME/log" |tail -1 |cut -d" " -f3)
    [[ "$FIRST_CARD" == middle || "$FIRST_CARD" == target ]]
  fi
  if [[ "$CLICK_CASE" == files-mixed ]]; then
    export FIRST_CARD=$(grep MIXED_FIRST "$HOME/log" |tail -1 |cut -d" " -f3)
    [[ "$FIRST_CARD" == middle || "$FIRST_CARD" == target ]]
  fi
  "$HOME/test_pointer"
  sleep 1.2
  kill $source $target 2>/dev/null || true
  if [[ -n "${middle:-}" ]]; then kill "$middle" 2>/dev/null || true; fi
  kill -0 "$server"
' >"$root/test-log" 2>&1
grep -E 'DIM|FILE_STATE|SWITCH_FILE|CARRY|HOLD|FILE_PICKER|[Ee]rror|[Ww]arning' "$root/log" |tail -22
cat "$root/target"
if grep -E 'TypeError|ReferenceError|Binding loop|is not a function|transition unavailable' "$root/log"; then exit 1; fi
if [[ "$CLICK_CASE" != files-plain ]]; then
    grep -q 'GUARD true' "$root/log"
    grep -q 'GUARD false' "$root/log"
fi
case "$CLICK_CASE" in
  files-label*)
    python3 - "$root" <<'PYLABEL'
from pathlib import Path
from PIL import Image
import sys
for number,expected in enumerate([(270,710),(150,610)],1):
    im=Image.open(Path(sys.argv[1])/f"shot{number}.png").convert('RGB')
    assert im.getpixel(expected)==(255,0,175),(number,expected,im.getpixel(expected))
    print('Drag icon tracked to',expected)
PYLABEL
    ;;
  files-cancel|files-plain|files-pass|files-stack-cancel)
    if [[ "$CLICK_CASE" == files-stack-cancel ]]; then
        grep -q FILE_PICKER "$root/log"
        grep FILE_STATE "$root/log" | tail -1 | grep -q compact
    fi
    if grep -q 'SWITCH_FILE' "$root/log" || test -e "$root/Received/Transfer.txt"; then exit 1; fi
    if [[ "$CLICK_CASE" != files-plain ]]; then grep -q "HOLD app-" "$root/log"; fi
    echo "$CLICK_CASE passed"
    exit 0 ;;
  files-mixed)
    grep -q 'FILE_PICKER set-test' "$root/log"
    grep -q 'SWITCH_FILE target' "$root/log" ;;
  files-stack|files-stack-back) grep -q FILE_PICKER "$root/log" ;;

esac
if [[ "$CLICK_CASE" == files-stack-back ]]; then
    grep -q "FILE_STATE source true 1 .* compact" <(sed -n '/FILE_PICKER/,$p' "$root/log")
fi
grep -q 'CARRY false' "$root/log"
grep -q 'DROP True' "$root/target"
for file in "$root/Source/"*; do cmp "$file" "$root/Received/${file##*/}"; done
expected=1
if [[ "$CLICK_CASE" == *-multi* ]]; then
    expected=2
    grep -q "FILE_STATE middle true 2" "$root/log"
    grep -q "FILE_STATE target true" "$root/log"
    if [[ "$CLICK_CASE" == files-multi-same || "$CLICK_CASE" == files-multi-merge ]]; then
        test "$(grep 'SLOTS ' "$root/log"|sort -u|wc -l)" -eq 1
        if [[ "$CLICK_CASE" == files-multi-same ]]; then grep -q "FILE_STATE target true 1 " "$root/log"; fi
    fi
    if [[ "$CLICK_CASE" == files-multi-back ]]; then expected=4; fi
fi
test "$(grep -c SWITCH_FILE "$root/log")" -eq "$expected"
echo "$CLICK_CASE passed"
