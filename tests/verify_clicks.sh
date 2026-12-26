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
sed -i '/shelf.returnAccepted = true;/a\        console.warn("LIVE_RETURN")' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
sed -i '/shelf.nativeMinimize(w.pid/a\        console.warn("MANUAL_ROUTE")' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
sed -i '/w.stageEnd = Date.now()+duration;/a\    console.warn("FLIGHT_TIME", Date.now(),leaving,duration,QEasingCurve.InOutSine)' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
printf '[KDE]\nAnimationDurationFactor=0.25\n' > "$root/.config/kdeglobals"
printf '[Plugins]\nsquashEnabled=false\nstage-shelf-motionEnabled=true\nstage-shelfEnabled=true\n' > "$root/.config/kwinrc"
if [[ -d "$HOME/.local/share/kwin/effects/kwin4_effect_geometry_change" ]]; then
    cp -r "$HOME/.local/share/kwin/effects/kwin4_effect_geometry_change" "$root/data/kwin/effects/"
fi
printf 'fallapartEnabled=true\nkwin4_effect_geometry_changeEnabled=true\nwobblywindowsEnabled=true\ntranslucencyEnabled=true\n' >>"$root/.config/kwinrc"
cat >> "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js" <<'PROBE'
effect.animationEnded.connect(function(w) {
    if (w && w.stageDockMotion && w.stageEnd>0)
        console.warn("DOCK_END",w.minimized,Date.now()-w.stageEnd+w.stageDuration);
});
effects.windowAdded.connect(function(w) {
    if (!w.internalWindow || !w.internalWindow.objectName.startsWith("StageShelf")) return;
    w.debugName=w.internalWindow.objectName;
    console.warn("ADDED",w.debugName,w.normalWindow,w.skipsCloseAnimation);
    w.windowFrameGeometryChanged.connect(function(){console.warn("GEOMETRY",w.debugName)});
});
effects.windowClosed.connect(function(w) {
    if (!w.debugName) {
        if (!w.internalWindow && w.normalWindow && !w.minimized)
            console.warn("APP_CLOSE",w.skipsCloseAnimation);
        return;
    }
    console.warn("CLOSED",w.debugName,w.skipsCloseAnimation,Date.now());
});
effects.windowDeleted.connect(function(w) { if(w.debugName)console.warn("DELETED",w.debugName,Date.now()) });
PROBE
sed -i '/w.stageEnd = Date.now()+duration;/a\    if(dock) console.warn("DOCK_ROUTE",leaving,duration,target.x+target.width/2,target.y+target.height/2,target.width,target.height,Date.now())' "$root/data/kwin/effects/stage-shelf-motion/contents/code/main.js"
export CLICK_CASE="${1:-basic}"
python3 - "$root" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])/'data/kwin/scripts/stage-shelf/contents/ui/main.qml'
s=p.read_text().replace("property bool startupEnabled: true","property bool startupEnabled: false")
s=s.replace("id: mouse","id: mouse; onContainsMouseChanged: if(containsMouse) console.warn('ENTER',tile.gid)")
s=s.replace('onPressed: event => {','onPressed: event => { console.warn("PRESS",event.x,event.y);')
s=s.replace('onReleased: event => {','onReleased: event => { console.warn("RELEASE",event.x,event.y,containsMouse);')
import os
s=s.replace('id: stage','id: stage; readonly property bool stackTest: '+str(os.environ['CLICK_CASE'] in ('stack','edges','return-stack','samegroup','mixedgroup','mixedpick')).lower(),1)
if os.environ['CLICK_CASE'].startswith('return'):
    s=s.replace("stage.followMove(target)", """stage.followMove(target)
                console.warn("NEAR",K.Workspace.cursorPos.x,travel.width,stage.approach,target.opacity,stage.maskReady)
                if(stage.approach>.8) nearTest.restart()
            }
            property var nearTest: Timer { interval:90; onTriggered: travel.grabToImage(function(im){im.saveToFile(Qt.resolvedUrl("near.png").toString().substring(7))})""")
    s=s.replace("finally { stage.clearApproach() }", 'finally { stage.clearApproach(); console.warn("UNMASK",w.opacity,stage.maskReady) }')
    s=s.replace('function onInteractiveMoveResizeStarted() {','function onInteractiveMoveResizeStarted() { console.warn("START_MOVE",target.caption,target.move,target.frameGeometry)')
    s=s.replace('function onInteractiveMoveResizeFinished() {','function onInteractiveMoveResizeFinished() { console.warn("END_MOVE",target.caption,target.frameGeometry,K.Workspace.cursorPos,!!target.tile)')
    s=s.replace('objectName: "StageShelfReturn"', """objectName: "StageShelfReturn"
        property int sample: 0
        onFrameSwapped: {
            if(!stage.returning || sample>=4) return
            console.warn("SHRINK",Date.now(),progress,travel.width,travel.height,travel.x,travel.y,!!destination)
            if(sample<4 && progress>=[0,.35,.7,.97][sample]) {
                const path=Qt.resolvedUrl("shrink"+(sample++)+".png").toString().substring(7)
                travel.grabToImage(function(frame){frame.saveToFile(path)})
            }
        }""")
    s=s.replace('if(!stage.returning || sample>=4) return','''if(stage.dragWindow) console.warn("DRAG_FRAME",travel.x,travel.y,travel.width,travel.height)
            if(!stage.returning || sample>=4) return''')
if os.environ['CLICK_CASE'] in ('reading','fold','edges'):
    s=s.replace('id: stage;', '''id: stage;
    function saveStrip(name) {
        const path=Qt.resolvedUrl(name+".png").toString().substring(7)
        stage.contentItem.grabToImage(function(frame){frame.saveToFile(path)})
        const scaled=Qt.resolvedUrl(name+"-125.png").toString().substring(7)
        stage.contentItem.grabToImage(function(frame){frame.saveToFile(scaled)},
            Qt.size(Math.round(stage.width*1.25),Math.round(stage.height*1.25)))
    }
    Timer { running: stage.running; interval: 1100; onTriggered: stage.saveStrip("strip") }
    Timer {
        running: stage.running; repeat: true; interval: 60
        property int samples: 0
        property int fanStep: 0
        onTriggered: {
            if(stage.picker && stage.spread>0 && stage.spread<1 && fanStep<26) {
                console.warn("FAN_FRAME",stage.spread,stage.height,stage.width)
                stage.saveStrip("fan"+(++fanStep))
            }
            if (K.Workspace.cursorPos.x===138 && ++samples===12) {
                console.warn("IN_CARD",stage.width,stage.height,glide.visible,K.Workspace.activeWindow.caption)
                stage.saveStrip("hover")
            }
        }
    }
    ''')
if os.environ['CLICK_CASE']=='edges':
    s=s.replace('id: badgeHover;', 'id: badgeHover; onHoveredChanged: if (hovered) console.warn("ICON_HOVER");')
    s=s.replace('required property int index\n                        readonly property int layerIndex', """required property int index
                        Timer {
                            interval: 25
                            repeat: true
                            running: stage.visible && tile.lifted
                            onTriggered: {
                                for (let x of [-3,plateItem.width+3]) {
                                    for (let y of [-3,plateItem.height+3]) {
                                        let pt=plateItem.mapToItem(list,x,y)
                                        if(pt.x<0 || pt.x>=list.width || pt.y<0 || pt.y>=list.height) console.warn("CLIPPED",pt)
                                    }
                                }
                                if(face.yaw===0) console.warn("HOVERED_LAYER",plateItem.layerIndex)
                            }
                        }
                        readonly property int layerIndex""")
s=s[:s.rindex('}')]+'''
    Timer {
        running:true
        repeat:true
        interval:100
        property string last: ""
        property bool ready:false
        onTriggered: {
            if(!ready) {
                if(K.Workspace.stackingOrder.filter(w=>w.normalWindow).length<3) return
                stage.byApp=stackTest
                stage.toggle()
                ready=true
            }
            const state=[stage.running,stage.cards.length,stage.hidden.length,
                K.Workspace.activeWindow ? K.Workspace.activeWindow.caption : "-",
                K.Workspace.cursorPos.x,K.Workspace.cursorPos.y,stage.visible,stage.covered,stage.emptyShelf,!!stage.picker,stage.cards[0]?.length].join(" ")
            if(state!==last) {console.warn("STATE",state);last=state}
        }
    }
}
'''
if os.environ['CLICK_CASE'].startswith('return'):
    if os.environ['CLICK_CASE']=='return-empty':
        s=s.replace('length<3','length<2')
    s=s.replace('console.warn("STATE",state)','console.warn("STATE",state,stage.returnReady,stage.windows().filter(w=>!w.minimized).map(w=>w.caption+"@"+Math.round(w.x)+","+Math.round(w.y)+"/"+Math.round(w.width)).join(" "))')
if os.environ['CLICK_CASE'] in ('samegroup','mixedgroup'):
    if os.environ['CLICK_CASE']=='mixedgroup':
        s=s.replace('function appId(w) {','function appId(w) { if(w.caption==="Test 3") return "other-app";')
    s=s.replace('length<3','length<4').replace('ready=true','''ready=true
                stage.combine(stage.cards[0][0])
                stage.select(stage.cards[0][0])
                console.warn("GROUP_CHECK",stage.cards.length,stage.cards.map(c=>c.length).sort().join(","))''')
if os.environ['CLICK_CASE']=='mixedpick':
    s=s.replace('function appId(w) {','function appId(w) { return w.caption;')
    s=s.replace('length<3','length<4').replace('ready=true','''ready=true
                stage.combine(stage.cards[0][0])
                stage.combine(stage.cards[0][0])
                stage.select(stage.cards[0][0])
                console.warn("MIXED_START",stage.cards[0].length,stage.stack(stage.cards[0][0]))''')
    s=s.replace('id: stage;', '''id: stage;
    onSpreadChanged: if(stage.picker) console.warn("FAN",spread,fan.to)
    property var pickedClient: null
    Timer {
        interval: 55; repeat: true; running: stage.running
        onTriggered: {
            if(stage.picker && stage.spread===1 && stage.cards.length===3) {
                const flat=stage.cards.map(c=>c[0])
                if(flat.every(w=>w && w.minimized) && new Set(flat.map(w=>stage.appId(w))).size===3)
                    console.warn("MIXED_EXPANDED",flat.map(w=>w.caption).join(","))
            } else if(stage.pickedClient && K.Workspace.activeWindow===stage.pickedClient) {
                const peers=stage.windows().filter(w=>stage.group(w)===stage.front && !w.minimized)
                if(peers.length===3 && stage.cards.length===1) console.warn("MIXED_RESTORED",stage.pickedClient.caption)
            }
        }
    }
    ''').replace('function openCard(w,id) {','function openCard(w,id) { if(picker) { pickedClient=w; console.warn("MIXED_PICK",tilesIndex(id),w.caption) }')
if os.environ['CLICK_CASE'].startswith('desktops'):
    s=s.replace('length<3','length<4').replace('stage.byApp=stackTest','''K.Workspace.createDesktop(1,"Second")
                const wins=K.Workspace.stackingOrder.filter(w=>w.normalWindow)
                wins[0].desktops=[K.Workspace.desktops[1]]
                wins[1].desktops=[K.Workspace.desktops[1]]
                stage.byApp=false''').replace('ready=true','ready=true; hop.start()')
    s=s.replace('function onMinimizedChanged() {','''function onMinimizedChanged() {
                if(hop.running && hop.n>=1) console.warn("CHANGED_DURING_SWITCH",target.caption,target.minimized)''')
    s=s.replace('id: stage;', '''id: stage;
    Timer {
        id: hop
        interval: 395
        repeat: true
        property int n: 0
        onTriggered: {
            if(n===10) { stop(); return }
            K.Workspace.currentDesktop=K.Workspace.desktops[(n+1)%2]
            console.warn("SWITCH",n,stage.windows().filter(w=>!w.minimized).length,stage.cards.length,
                         stage.hidden.length,stage.desk===K.Workspace.currentDesktop,stage.visible)
            n++
        }
    }
    ''')
    if os.environ['CLICK_CASE']=='desktops-empty':
        s=s.replace('wins[0].desktops=[K.Workspace.desktops[1]]','').replace('wins[1].desktops=[K.Workspace.desktops[1]]','')
        s=s.replace('hop.n>=1','hop.n>=0')
if os.environ['CLICK_CASE']=='minimize-solo':
    s=s.replace('length<3','length<1')
if os.environ['CLICK_CASE'] in ('stack','fold'):
    s=s.replace('stackTest: false','stackTest: true').replace('id: stage;', '''id: stage;
    onSpreadChanged: if(stage.picker) console.warn("FAN",spread,fan.to)
    ''')
if os.environ['CLICK_CASE']=='swap':
    s=s.replace('id: stage;', '''id: stage;
    Connections {
        target: glide
        function onProgressChanged() {
            if(stage.returning && swapShrink.running)
                console.warn("SWAP_SAMPLE",Date.now(),glide.progress,travel.width,travel.height)
        }
    }
    Timer {
        interval: 22
        repeat: true
        running: !!stage.returning && stage.visible
        property int sample: 0
        onTriggered: {
            const n=++sample
            const card=stage.tilesIndex(stage.stack(stage.returning))
            const row=stage.layoutData.rows[card]
            if(!row) return
            const y=Math.round(list.y+row.offset+row.center-list.contentY+list.originY)
            const path=Qt.resolvedUrl("swap-"+n+"-"+card+"-"+y+".png").toString().substring(7)
            stage.contentItem.grabToImage(function(frame){frame.saveToFile(path)})
        }
    }
    ''')
if os.environ['CLICK_CASE'].startswith('shortcut'):
    if os.environ['CLICK_CASE'].startswith('shortcut-dock'):
        s=s.replace('function eligible(w) {','function eligible(w) { if(w && w.caption.startsWith("Test Dock")) return false')
        s=s.replace('id: stage;', '''id: stage;
    Timer {
        interval: 50; running: stage.running; repeat:true
        onTriggered: {
            const panel=K.Workspace.stackingOrder.find(w=>w && w.caption.startsWith("Test Dock"))
            if (!panel) return
            panel.skipTaskbar=true
            panel.frameGeometry=Qt.rect(1988,440,60,360)
            const active=stage.windows().find(w=>w.caption==="Test 2")
            if (active) K.Workspace.activeWindow=active
            console.warn("PANEL_POS",panel.frameGeometry)
            stop()
        }
    }
    ''')
        s=s.replace('function onWindowAdded(w) {', """function onWindowAdded(w) {
            if(w && w.caption.startsWith("Test Dock")) {
                w.skipTaskbar=true
                w.frameGeometry=Qt.rect(1988,440,60,360)
                return
            }""")
    if os.environ['CLICK_CASE']=='shortcut-stack':
        s=s.replace('stackTest: false','stackTest: true')
    if os.environ['CLICK_CASE'].endswith('-last'):
        s=s.replace('length<3','length<1')
    if os.environ['CLICK_CASE']=='shortcut-pair':
        s=s.replace('ready=true','ready=true; stage.combine(stage.cards[0][0])')
    s=s.replace('id: stage;', '''id: stage;
    Timer {
        running: stage.running
        repeat: true
        interval: 80
        property var client: null
        property int ticks: 0
        onTriggered: {
            if(!client) {
                client=K.Workspace.stackingOrder.find(w=>w && stage.dockOnly[stage.key(w)]) || null
                if(!client) return
            }
            ticks++
            if(ticks===4) {
                stage.update()
                console.warn("DOCK_ONLY",client.minimized,client.skipSwitcher,client.skipTaskbar,
                             stage.eligible(client),stage.cards.some(c=>c.includes(client)),
                             stage.windows().filter(w=>!w.minimized).length,stage.hidden.length)
            }
            if(ticks===11 && !USE_DOCK) {
                client.minimized=false
                K.Workspace.activeWindow=client
            }
            if(ticks>5 && !client.minimized && K.Workspace.activeWindow===client) {
                console.warn("REJOIN",client.skipSwitcher,client.skipTaskbar,stage.eligible(client),stage.group(client)===stage.front)
                if(stage.cards.length) {
                    nextCard.start()
                }
                stop()
            }
        }
        id: dockCheck
        property var later: Timer {
            id: nextCard
            interval: 580
            onTriggered: {
                const client=dockCheck.client
                if (stage.cards.length) {
                    stage.openCard(stage.cards[0][0],tiles.get(0).gid)
                    console.warn("BACK_ON_SHELF",stage.cards.some(c=>c.includes(client)),client.skipSwitcher)
                }
                stop()
            }
        }
    }
    '''.replace('USE_DOCK',str(os.environ['CLICK_CASE'].startswith('shortcut-dock')).lower()))
if os.environ['CLICK_CASE'].startswith('spectacle'):
    s=s.replace('id: stage;', '''id: stage;
    Timer {
        interval: 100; running: stage.running; repeat: true
        property int elapsed: 0
        onTriggered: {
            const w=K.Workspace.stackingOrder.find(w=>w && w.normalWindow && stage.screenshotTool(w))
            if (!w) return
            elapsed++
            if(elapsed===5 || elapsed===14 || elapsed===21) {
                const idx=stage.cards.findIndex(row=>row.includes(w))
                console.warn("CAPTURE",elapsed,w.fullScreen,w.minimized,stage.eligible(w),
                    idx>=0,stage.cards.length,stage.hidden.length,stage.windows().filter(o=>!o.minimized).length)
                if (w.fullScreen) { stop(); return }
                if (elapsed===5) {
                    const other=stage.windows().find(o=>o!==w)
                    stage.select(other)
                } else if(elapsed===14 && idx>=0) {
                    const tile=list.itemAtIndex(idx)
                    tile.grabToImage(function(im){ im.saveToFile(Qt.resolvedUrl("editor.png").toString().substring(7)) })
                } else if(elapsed===21 && idx>=0) {
                    stage.openCard(w,tiles.get(idx).gid)
                    console.warn("OPEN_EDITOR",!w.minimized,K.Workspace.activeWindow===w)
                    stop()
                }
            }
        }
    }
    ''')
if os.environ['CLICK_CASE']=='select-strip':
    s=s.replace('ready=true','''ready=true
                const w=stage.cards[0][0], f=w.frameGeometry
                w.frameGeometry=Qt.rect(80,440,f.width,f.height)''')
if os.environ['CLICK_CASE']=='close-strip':
    s=s.replace('ready=true','''ready=true
                const w=stage.focused, f=w.frameGeometry
                w.frameGeometry=Qt.rect(80,440,f.width,f.height)''')
if os.environ['CLICK_CASE'] in ('close-strip','open-strip','select-strip'):
    s=s.replace('id: stage;', '''id: stage;
    onFrameSwapped: {
        if(stage.running && stage.visible && list.count>0) {
            const face=list.itemAtIndex(0)?.surface
            if(face) console.warn("WIDTH_FRAME",Date.now(),stage.width,Math.round(face.stripX))
        }
    }
    ''')
if os.environ['CLICK_CASE']=='overlap-click':
    s=s.replace('ready=true','''ready=true
                const w=stage.focused, f=w.frameGeometry
                w.frameGeometry=Qt.rect(98,440,f.width,f.height)''')
if os.environ['CLICK_CASE']=='proximity':
    s=s.replace('id: stage;', '''id: stage;
    onExposureChanged: if(exposure>0 && exposure<1) console.warn("SLIDING",concealed,exposure)
    Timer {
        interval:560; running: stage.running; repeat:true
        property int step:0
        property var positions:[348,65,64,54,79,80,98,405]
        onTriggered: {
            const w=stage.focused
            console.warn("PROX",step,w.x,stage.visible,stage.nearby,stage.exposure,w.minimized,stage.width,stage.cardW)
            if(step>=positions.length) { stop(); return }
            const f=w.frameGeometry
            w.frameGeometry=Qt.rect(positions[step++],440,f.width,f.height)
            if(step===7) grabClip.restart()
        }
    }
    Timer {
        id:grabClip; interval:55
        onTriggered: stage.contentItem.grabToImage(function(im){
            im.saveToFile(Qt.resolvedUrl("clip.png").toString().substring(7))
        })
    }
    ''')
if os.environ['CLICK_CASE'].startswith('peek-swap-'):
    # At x=68 the screenshot editor sits between the hide and reveal thresholds.
    offset=68 if os.environ['CLICK_CASE']=='peek-swap-band' else 54
    s=s.replace('id: stage;', '''id: stage;
    Timer {
        interval: 35; running: stage.running; repeat: true
        onTriggered: if(stage.focused?.x===TEST_OFFSET)
            console.warn("SWITCH",stage.exposure,stage.visible,stage.peeking,shelfClip.width,stage.nearby,!!stage.returning,K.Workspace.cursorPos.x)
    }
    ''')
    s=s.replace('ready=true','''ready=true
                const target=stage.cards[0][0], f=target.frameGeometry
                target.frameGeometry=Qt.rect(TEST_OFFSET,440,f.width,f.height)''')
    s=s.replace("TEST_OFFSET",str(offset))
if os.environ['CLICK_CASE']=='peek-floating':
    # First approach the shelf, then overlap it like a window parked 54px from the edge.
    s=s.replace('id: stage;', '''id: stage;
    Timer {
        running: stage.running; interval: 570; repeat: true
        property bool overlap: false
        onTriggered: {
            const w=stage.focused, f=w.frameGeometry
            w.frameGeometry=Qt.rect(overlap ? 54 : 64,440,f.width,f.height)
            if(overlap) stop()
            overlap=true
        }
    }
    ''')
if os.environ['CLICK_CASE']=='peek-wallpaper':
    s=s.replace('ready=true','ready=true; stage.revealDesktop()')
if os.environ['CLICK_CASE'].startswith('peek-') or os.environ['CLICK_CASE']=='cover':
    s=s.replace('id: stage;', '''id: stage;
    onExposureChanged: console.warn("EXPOSURE",exposure,concealed)
    onReturningChanged: console.warn("LAND",!!returning,glide.progress,stage.exposure,Date.now())
    Connections {
        target: glide
        function onProgressChanged() {
            if(stage.returning && stage.autoHide && glide.progress>0)
                console.warn("APPROACH",glide.progress,stage.exposure,glide.visible)
        }
    }
    // Inspect the pixels of the private shelf itself on actual frame swaps.
    property int retreat: 0
    onConcealedChanged: if(concealed) retreat++
    property real lastSlide: -1
    onFrameSwapped: {
        if(stage.focused?.x===68 && stage.partialStrip) {
            const tile=list.itemAtIndex(0)
            console.warn("STRIP",K.Workspace.cursorPos.x,stage.width,stage.peeking,Math.round(tile?.surface.stripX),stage.landing)
        }
        if(stage.exposure===lastSlide) return
        lastSlide=stage.exposure
        if(stage.exposure<=0 || stage.exposure>=1 || !stage.visible) return
        const path=Qt.resolvedUrl((stage.concealed ? "slide-" : "reveal-")+retreat+"-"+Date.now()+".png").toString().substring(7)
        stage.contentItem.grabToImage(function(frame){frame.saveToFile(path)})
    }
    Timer {
        running: stage.running; interval: 60; repeat: true
        property string last: ""
        onTriggered: {
            if(K.Workspace.cursorPos.x===115 && (stage.covered || stage.filled) && !stage.landing)
                console.warn("HELD",stage.visible,stage.exposure)
            const line=[K.Workspace.cursorPos.x,stage.visible,stage.covered,stage.filled,!!stage.parked,stage.peeking,stage.exposure].join(" ")
            if(last!==line) { last=line; console.warn("PEEK",line) }
        }
    }
    ''')
p.write_text(s)
PY
gcc -Wall -o "$root/test_pointer" tests/test_pointer.c $(pkg-config --cflags --libs libei-1.0 gio-unix-2.0)
env -i CLICK_CASE="$CLICK_CASE" HOME="$root" USER="$(id -un)" PATH=/usr/bin:/bin XDG_RUNTIME_DIR="$root/runtime" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/.config" LIBGL_ALWAYS_SOFTWARE=1 QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_RULES="kwin_scripting.debug=true" LANG=C.UTF-8 dbus-run-session -- bash -euo pipefail -c '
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
  qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadedEffects | grep -Ei "stage|fallapart|geometry_change|wobbly"
  export STAGE_TEST_PID=$server
  if [[ "$CLICK_CASE" == shortcut-dock* ]]; then
    (sleep .45; timeout 5 qml6 -platform wayland "$PWD/tests/verify_dock.qml" > "$HOME/dock-log" 2>&1) &
    dock=$!
  fi
  (sleep 1.4
    case "$CLICK_CASE" in
      *group|desktops*|minimize-solo|proximity|close-strip|open-strip) ;;
      spectacle*)
        status=0
        mode=-f
        if [[ "$CLICK_CASE" == spectacle-region ]]; then mode=-r; fi
        timeout -k 1 4 spectacle "$mode" >"$HOME/spectacle-log" 2>&1 || status=$?
        [[ "$status" == 124 || "$status" == 0 ]] ;;
      shortcut*)
        for name in StageShelfToggle StageShelfToggle StageShelfHide; do
          qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut "$name"
          sleep .18
        done
        ;;
      *) "$HOME/test_pointer" ;;
    esac) &
  clicks=$!
  python3 - <<PY
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import QTimer
from PySide6.QtGui import QGuiApplication
app=QApplication([])
import os
edges=os.environ["CLICK_CASE"]=="edges"
if os.environ["CLICK_CASE"]=="overlap-click":
    client_log=open(os.path.expanduser("~/client-clicks"),"w")
class Movable(QWidget):
    def mousePressEvent(self, event):
        if os.environ["CLICK_CASE"]=="overlap-click":
            print("CLIENT_CLICK",self.windowTitle(),flush=True,file=client_log)
        if os.environ["CLICK_CASE"].startswith("return") or os.environ["CLICK_CASE"]=="proximity-drag":
            print("System move",self.windowHandle().startSystemMove())
wins=[Movable() for i in range(1 if os.environ["CLICK_CASE"] in ("minimize-solo","shortcut-last","shortcut-dock-last") else 4 if edges or os.environ["CLICK_CASE"]=="mixedpick" or os.environ["CLICK_CASE"].startswith("desktops") or os.environ["CLICK_CASE"].endswith("group") else 2 if os.environ["CLICK_CASE"]=="return-empty" else 3)]
for i,w in enumerate(wins):
    if os.environ["CLICK_CASE"]=="reading":
        w.resize(1500,920)
    elif os.environ["CLICK_CASE"]=="swap":
        w.resize([1120,960,870][i],[600,525,620][i])
    else:
        w.resize(950,440) if edges else w.resize(430,360)
    w.setStyleSheet("background-color: "+["#3872cc","#ea7653","#8b4dcb","#309174"][i])
    if os.environ["CLICK_CASE"]=="reading":
        from PySide6.QtWidgets import QLabel
        w.setStyleSheet("background-color:#182330; color:#edf4f7")
        for n,t in enumerate(["Session "+str(i+1),"Stage Shelf    /    Preview test", "This window is still minimized.","Mon  09:45    Design review","Tue   14:30    Team meeting"]):
            label=QLabel(t,w)
            label.setGeometry(70,60+n*88,1200,70)
            label.setStyleSheet("font-size:"+str([48,30,18,17,16][n])+"px")
    w.setWindowTitle("Test "+str(2 if os.environ["CLICK_CASE"]=="shortcut-dock-last" else i))
    w.show()

import os
if os.environ["CLICK_CASE"] in ("peek-full","peek-swap-full"):
    QTimer.singleShot(650,wins[2].showFullScreen)
if os.environ["CLICK_CASE"] in ("peek-max","peek-swap-max","peek-swap-band"):
    QTimer.singleShot(650,wins[2].showMaximized)
if os.environ["CLICK_CASE"]=="open-strip":
    extra=Movable()
    extra.setWindowTitle("Opening")
    extra.setFixedSize(1888,740)
    QTimer.singleShot(1300,extra.show)
if os.environ["CLICK_CASE"]=="close-strip":
    QTimer.singleShot(1400,wins[2].close)
if os.environ["CLICK_CASE"]=="peek-min":
    QTimer.singleShot(650,wins[2].showMinimized)
if os.environ["CLICK_CASE"].startswith("minimize"):
    QTimer.singleShot(800,wins[-1].showMinimized)
if os.environ["CLICK_CASE"]=="cover":
    QTimer.singleShot(700,wins[2].showMaximized)
    QTimer.singleShot(2900,wins[2].showFullScreen)
    QTimer.singleShot(4500,wins[2].showNormal)
QTimer.singleShot(9900 if os.environ["CLICK_CASE"]=="peek-swap-band" else 8100 if os.environ["CLICK_CASE"] in ("peek-full","peek-max","peek-swap-full","peek-swap-max","spectacle","spectacle-region") else 2000 if os.environ["CLICK_CASE"].endswith("group") else 6750 if os.environ["CLICK_CASE"].startswith("return") else 5700,app.quit)
app.exec()
PY
  wait "$clicks"
  if [[ "$CLICK_CASE" == shortcut-dock* ]]; then wait "$dock"; fi
  sleep .3
  kill -TERM "$server"
  status=0
  wait "$server" || status=$?
  trap - EXIT
  echo "Virtual KWin exit after TERM: $status"
  [[ $status == 0 || $status == 15 || $status == 143 ]]
'
grep -E 'GROUP_CHECK|STATE|MOVE|ENTER|PRESS|RELEASE|stage-shelf|Error|error|is not|ReferenceError' "$root/log" |tail -35
if grep -E 'TypeError|ReferenceError|Binding loop|is not a function|transition unavailable|Failed to deserialize|ShaderEffect:|shader compilation failed|linking the program will fail|Cannot open file.*qsb' "$root/log"; then exit 1; fi
case "$CLICK_CASE" in
  open-strip|select-strip)
    grep -Eq 'STATE true [23] [23] (Opening|Test 1) ' "$root/log"
    python3 - "$root/log" <<'OPEN'
import sys
frames=[]
for line in open(sys.argv[1]):
    if not line.startswith("qml: WIDTH_FRAME "): continue
    t,w,x=map(int,line.split()[2:])
    if w==336: frames=[]
    frames.append((t,w,x))
    if w==80 and x<0: break
widths=[w for t,w,x in frames]
assert widths[0]==336 and widths[-1]==80,frames
elapsed=frames[-1][0]-frames[1][0]
print("Opening",len(set(widths)),"widths in",elapsed,"ms")
assert len(set(widths))>=14 and 260<=elapsed<=520,frames
assert all(0<=a-b<=65 for a,b in zip(widths,widths[1:])),widths
assert len(set(x for t,w,x in frames))>=12,frames
OPEN
    ;;
  close-strip)
    grep -q 'js: APP_CLOSE' "$root/log"
    python3 - "$root/log" <<'CLOSE'
import sys
frames=[]
for line in open(sys.argv[1]):
    if line.startswith("qml: WIDTH_FRAME "):
        t,width,offset=map(int,line.split()[2:])
        if width==80: frames=[]
        frames.append((t,width,offset))
        if frames[0][1]==80 and width==336 and offset==0: break
assert frames[0][1]==80 and frames[-1][1:]==(336,0),frames
widths=[w for t,w,x in frames]
elapsed=frames[-1][0]-frames[1][0]
print("Close expansion",len(set(widths)),"widths in",elapsed,"ms")
assert len(set(widths))>=14 and 260<=elapsed<=520,frames
assert all(0<=b-a<=65 for a,b in zip(widths,widths[1:])),widths
assert len(set(x for t,w,x in frames))>=12,frames
CLOSE
    ;;
  overlap-click)
    grep -q "CLIENT_CLICK Test 2" "$root/client-clicks"
    grep -q 'STATE true 2 2 Test 2 150 540 true false' "$root/log"
    grep -q 'STATE true 2 2 Test 1 60 540 true false' "$root/log"
    test "$(grep -c 'qml: RELEASE' "$root/log")" -eq 1
    ;;
  proximity-drag)
    grep -q 'STATE true 2 2 Test 2 291 540 false false false' "$root/log"
    grep -q 'STATE true 2 2 Test 2 724 540 true false false' "$root/log"
    ;;
  proximity)
    grep 'qml: PROX' "$root/log"
    grep -q 'PROX 1 348 true false 1 false 336 310' "$root/log"
    grep -q 'PROX 2 65 true false 1 false 65 310' "$root/log"
    grep -q 'PROX 3 64 false true 0 false' "$root/log"
    grep -q 'PROX 4 54 false true 0 false' "$root/log"
    grep -q 'PROX 5 79 false true 0 false' "$root/log"
    grep -q 'PROX 6 80 true false 1 false 80 310' "$root/log"
    grep -q 'PROX 7 98 true false 1 false 98 310' "$root/log"
    grep -q 'PROX 8 405 true false 1 false 336 310' "$root/log"
    test "$(grep -c 'SLIDING true' "$root/log")" -ge 12
    test "$(grep -c 'SLIDING false' "$root/log")" -ge 12
    python3 - "$root/data/kwin/scripts/stage-shelf/contents/ui/clip.png" <<'CLIP'
import sys
from PIL import Image
bounds=Image.open(sys.argv[1]).getchannel("A").getbbox()
assert bounds and 0<bounds[2]<=98, bounds
print("Visible preview stops at",bounds[2])
CLIP
    ;;
  desktops-empty)
    test "$(grep -c 'SWITCH [02468] 0 0 3 true false' "$root/log")" -eq 5
    test "$(grep -c 'SWITCH [13579] 1 3 3 true true' "$root/log")" -eq 5
    if grep -Eq 'CHANGED_DURING_SWITCH|STANDARD_MINIMIZE' "$root/log"; then exit 1; fi ;;
  minimize-solo)
    grep -q 'STATE true 1 1 .* true false false' "$root/log"
    if grep -q 'STANDARD_MINIMIZE' "$root/log"; then exit 1; fi ;;
  desktops)
    if grep -q STANDARD_MINIMIZE "$root/log"; then exit 1; fi
    test "$(grep -c 'SWITCH [0-9] 1 1 2 true true' "$root/log")" -eq 10
    if grep -q CHANGED_DURING_SWITCH "$root/log"; then exit 1; fi ;;
  reading)
    grep -q 'IN_CARD 336 .* false Test 2' "$root/log"
    if grep -q 'DETAIL true' "$root/log"; then exit 1; fi
    grep -q "STATE true 2 2 Test 0 144 740" "$root/log"
    python3 - "$root/data/kwin/scripts/stage-shelf/contents/ui" <<'PY'
from pathlib import Path
from PySide6.QtGui import QImage
import sys
for name in ("strip","hover"):
    image=QImage(str(Path(sys.argv[1])/(name+".png")))
    assert image.width()==336
    contrast=sum(max(0,image.pixelColor(x,y).green()-65)
                 for x in range(18,139) for y in range(47,108))
    print(name,image.size(),contrast)
    assert contrast>4000
    # Across the slanted top, the shadow and rim must taper together.
    # Count distinct non-opaque coverage levels at 125% display scale.
    scaled=QImage(str(Path(sys.argv[1])/(name+"-125.png")))
    assert scaled.width()==420
    levels=[]
    for x in range(45,355):
        alpha=[scaled.pixelColor(x,y).alpha() for y in range(64)]
        levels.append(len({a for a in alpha if 0<a<255}))
    print(name,"average edge levels",sum(levels)/len(levels))
    assert sum(levels)/len(levels)>=5
PY
    ;;
  spectacle-region)
    grep -q "CAPTURE 5 true false false false 2 2 1" "$root/log" ;;
  spectacle)
    grep -q "CAPTURE 5 false false true false 3 3 1" "$root/log"
    grep -q "CAPTURE 14 false true true true 3 3 1" "$root/log"
    grep -q "OPEN_EDITOR true true" "$root/log"
    test -s "$root/data/kwin/scripts/stage-shelf/contents/ui/editor.png" ;;
  shortcut*)
    grep -q 'DOCK_ONLY true true false false false' "$root/log"
    grep -q 'REJOIN false false true true' "$root/log"
    if [[ $CLICK_CASE == shortcut-dock* ]]; then
        grep -q 'DOCK_RESTORE' "$root/dock-log"
        grep -q 'DOCK_ROUTE true 385 2018 515 24 ' "$root/log"
        grep -q 'DOCK_ROUTE false 385 2018 679 24 ' "$root/log"
        test "$(grep -c 'DOCK_ROUTE' "$root/log")" -eq 2
        if grep -q 'STANDARD_MINIMIZE' "$root/log"; then exit 1; fi
    fi
    if [[ $CLICK_CASE == shortcut*-last ]]; then
        grep -q 'DOCK_ONLY true true false false false 0 0' "$root/log"
    else
        grep -q 'DOCK_ONLY true true false false false 1 1' "$root/log"
        grep -q 'BACK_ON_SHELF true false' "$root/log"
    fi
    if grep -q 'STATE false' "$root/log"; then exit 1; fi ;;
  fold)
    awk '/qml: FAN/ && $3>0 && $3<1 { if($4==1) up++; else down++ } END{if(up<5 || down<5) exit 1}' "$root/log"
    test "$(grep -c 'STATE true 1 2 Test 2' "$root/log")" -ge 2 ;;
  samegroup) grep -q "GROUP_CHECK 1 3" "$root/log" ;;
  mixedpick)
    grep -q 'MIXED_START 3 set-' "$root/log"
    grep -q 'MIXED_EXPANDED' "$root/log"
    grep -q 'MIXED_PICK 2 ' "$root/log"
    grep -q 'MIXED_RESTORED' "$root/log"
    awk '/qml: FAN/ && $3>0 && $3<1 { if($4==1) up++; else down++ } END{if(up<10 || down<5) exit 1}' "$root/log" ;;
  mixedgroup) grep -q "GROUP_CHECK 2 1,2" "$root/log" ;;
  return*)
    if [[ "$CLICK_CASE" == return-away ]]; then
        ! grep -q 'qml: SHRINK' "$root/log" || exit 1
    else
        awk '/qml: SHRINK/ {
            if(!n) { start=$3; w=$5 }
            if($5>prev+1 && n) bad=1
            if($9=="true") target=1
            if($5!=prev) n++
            prev=$5; elapsed=$3-start
        } END { print "Return frames",n,elapsed,"ms",w,"to",prev
                if(bad || !target || n<9 || elapsed<305 || prev>w*.98) exit 1 }' "$root/log"
    fi
    if [[ $CLICK_CASE != return-preview ]]; then
        grep -q 'NEAR .* 1 true' "$root/log"
        grep -q 'UNMASK 1 false' "$root/log"
        grep -Eq 'STATE true .* (115|0) 540 true .* true Test' "$root/log"
    fi
    # The overlay must stay still across moves and be released without a
    # close-animation hold. Ordinary windows should keep their own effects.
    grep -q 'APP_CLOSE false' "$root/log"
    if grep -E 'GEOMETRY StageShelfReturn|CLOSED StageShelf[^ ]* false' "$root/log"; then exit 1; fi
    awk '/js: CLOSED StageShelfReturn / { t=$5; closed++ }
         /js: DELETED StageShelfReturn / { if ($4-t>50) bad=1; released++ }
         END { if (!closed || closed!=released || bad) exit 1 }' "$root/log"
    case "$CLICK_CASE" in
      return-preview)
        grep -q "STATE true 2 2 Test 2 123 540" "$root/log"
        awk '/DRAG_FRAME/ { if ($3>600) far=1; if(far && $3<100) back=1 } END { if(!back) exit 1 }' "$root/log"
        if grep -q 'START_MOVE\|LIVE_RETURN' "$root/log"; then exit 1; fi ;;
      return-away)
        awk '/qml: NEAR/ && $3==350 { a=$4 } /qml: NEAR/ && $3==115 { b=$4 }
             /qml: NEAR/ && $3==460 { c=$4 } END { if(!b || b>=a || a>=c) exit 1 }' "$root/log"
        grep -q "STATE true 1 1 Test 1 645 545 .* false Test 1@484,495/473 Test 2" "$root/log"
        if grep -q "STATE true 2 2 Test 2 645 545" "$root/log"; then exit 1; fi ;;
      return-solo)
        grep -q "STATE true 3 3 .* 115 540" "$root/log"
        grep -q "STATE true 2 2 Test 2 112 435 .* Test 2@788,422/473" "$root/log" ;;
      return-empty)
        grep -q "STATE true 0 0 Test 0 670 600" "$root/log"
        grep -q "STATE true 1 1 Test 1 115 540" "$root/log"
        grep -q "STATE true 1 1 Test 0 112 640 .* Test 0@434,495/473" "$root/log" ;;
      return-stack)
        grep -q "STATE true 1 2 Test 2 115 540" "$root/log"
        grep -q "STATE true 1 2 Test 1 112 640 .* Test 1@434,495/473" "$root/log" ;;
      *)
        grep -q "START_MOVE Test 1 true" "$root/log"
        grep -q "STATE true 1 1 Test 1 670 600" "$root/log"
        grep -q "STATE true 2 2 Test 2 .* 540" "$root/log"
        grep -q "STATE true 2 2 Test 1 112 538 .* Test 1@434,495/473" "$root/log" ;;
    esac ;;
  minimize)
    grep -q "MANUAL_ROUTE" "$root/log"
    if grep -q STANDARD_MINIMIZE "$root/log"; then exit 1; fi
    grep -q "STATE true 3 3 " "$root/log"
    grep -q "STATE true 2 2 Test 2 115 435" "$root/log" ;;
  swap)
    python3 - "$root/data/kwin/scripts/stage-shelf/contents/ui" <<'PY'
from pathlib import Path
from PySide6.QtGui import QImage
import sys
files=list(Path(sys.argv[1]).glob('swap-*.png'))
assert len(files)>=12, len(files)
rows=set()
for path in files:
    _,sample,card,y=path.stem.split('-')
    rows.add(card)
    im=QImage(str(path))
    assert not im.isNull()
    for dx in (-68,0,68):
        for dy in (-35,0,35):
            alpha=im.pixelColor(im.width()//2+dx,int(y)+dy).alpha()
            assert alpha==255, (path,dx,dy,alpha)
assert rows=={'0','1'},rows
print("Opaque shelf frames",len(files))
# Check each swap from the first native frame to the QML landing.
import math
samples=[]
log=Path(sys.argv[1]).parents[5]/"log"
for line in log.read_text().splitlines():
    fields=line.split()
    if line.startswith("js: FLIGHT_TIME ") and fields[3]=="false":
        assert fields[4]=="385" and fields[5]!="undefined",line
        samples.append((int(fields[2]),[]))
    if line.startswith("qml: SWAP_SAMPLE ") and samples:
        samples[-1][1].append(tuple(map(float,fields[2:])))
assert len(samples)==3,samples
for start,frames in samples:
    assert len(frames)>=15 and frames[-1][1]>.96,frames
    for prev,nxt in zip(frames,frames[1:]):
        assert 0<=nxt[1]-prev[1]<.16 and nxt[2]<=prev[2]+1 and nxt[3]<=prev[3]+1,(prev,nxt)
    timing=max(abs(t-start-math.acos(1-2*progress)*385/math.pi) for t,progress,w,h in frames)
    print("Swap",len(frames),"samples, max timing error",round(timing),"ms")
    assert timing<65,timing
PY
    ;;
  basic)
    test "$(grep -c "js: LIVE_RETURN" "$root/log")" -ge 2
    test "$(grep -c 'qml: RELEASE' "$root/log")" -eq 4
    grep -q 'STATE true 2 2 Test 1 115 538' "$root/log"
    grep -q 'STATE true 2 2 Test 0 118 742' "$root/log"
    grep -q 'STATE true 1 1 Test 2 120 538' "$root/log"
    grep -q 'STATE true 0 0 Test 1' "$root/log" ;;
  edges)
    grep -q 'ICON_HOVER' "$root/log"
    for n in 0 1 2; do grep -q "HOVERED_LAYER $n" "$root/log"; done
    if grep -m 3 'CLIPPED' "$root/log"; then exit 1; fi ;;
  stack)
    grep -q 'STATE true 2 2 .* true 1$' "$root/log"
    test "$(grep 'STATE true 1 2 Test' "$root/log" | cut -d' ' -f7 |sort -u|wc -l)" -eq 3 ;;
  peek-wallpaper|peek-min)
    # The pointer pauses away from the shelf twice, well past the slide delay.
    grep -q 'PEEK 515 true false false true false 1$' "$root/log"
    grep -q 'PEEK 600 true false false true false 1$' "$root/log"
    if grep -Eq 'PEEK [0-9]+ false .* true false 0$|EXPOSURE .* true$' "$root/log"; then exit 1; fi
    grep -q 'qml: RELEASE' "$root/log"
    grep -q 'STATE true 2 2 Test [012] 120 540 true false' "$root/log" ;;
  peek-*)
    python3 tests/verify_slide.py "$root/data/kwin/scripts/stage-shelf/contents/ui" "$CLICK_CASE"
    grep -q 'PEEK 515 false .* false 0$' "$root/log"
    grep -q 'PEEK 0 true .* true 1$' "$root/log"
    grep -q 'PEEK 128 true .* true 1$' "$root/log"
    grep -q 'PEEK 600 false .* false 0$' "$root/log"
    grep -q 'qml: RELEASE' "$root/log"
    grep -q 'STATE true .* Test [01] 120 540 true false' "$root/log"
    if [[ $CLICK_CASE == peek-swap-band ]]; then
        grep -q 'STATE true 2 2 Test 2 220 540' "$root/log"
        python3 - "$root/log" <<'STRIP'
import sys
frames={}
for line in open(sys.argv[1]):
    if not line.startswith("qml: STRIP "): continue
    _,_,x,width,peek,offset,landing=line.split()
    frames.setdefault(int(x),[]).append((int(width),int(offset)))
for x,start,end in [(630,336,68),(40,68,336),(641,336,68),(42,68,336)]:
    seq=frames[x]
    widths=[w for w,_ in seq]
    assert widths[-1]==end and len(set(widths))>=12,(x,widths)
    assert max(abs(b-a) for a,b in zip([start]+widths,widths))<65,(x,widths)
    assert len(set(offset for _,offset in seq))>=10,seq
    print("Strip",x,"positions",len(set(widths)),"final width",end)
STRIP
        # No new frame is needed while the pointer stays over an open, static card.
        test "$(grep -c 'SWITCH 1 true true 336 false false 242$' "$root/log")" -ge 6
    elif [[ $CLICK_CASE == peek-swap-* ]]; then
        # The target must stay still during landing and stay unclipped until hidden.
        awk '/qml: SWITCH/ && $3>0 {if ($4!="true" || $6!=336) bad=1; if ($8=="true") {if ($3<0.99) bad=1; n++}}
             END{if (bad || n<5) exit 1}' "$root/log"
        grep -q "SWITCH 0 false false 54 true false" "$root/log"
        grep -q 'STATE true 2 2 Test [01] 630 660 false ' "$root/log"
    fi
    if [[ $CLICK_CASE == peek-full || $CLICK_CASE == peek-max ]]; then
        awk '/qml: APPROACH/ {if ($4<0.99 || $5!="true") bad=1; if($3>.95) landed=1; n++}
             END{print "Landing frames",n; if(n<10 || !landed || bad) exit 1}' "$root/log"
        awk '/qml: HELD/ {if ($3!="true" || $4<0.99) bad=1; n++}
            END{print "Hovered samples",n; if(n<7 || bad) exit 1}' "$root/log"
        grep -q 'STATE true 2 2 Test 2 630 660 false ' "$root/log"
    fi
    awk '/qml: EXPOSURE/ && $3>0 && $3<1 { if($4=="true") down++; else up++ } END{if(up<8 || down<8) exit 1}' "$root/log"
    ;;
  cover)
    awk '/qml: EXPOSURE/ && $3>0 && $3<1 { if($4=="true") down++; else up++ } END{if(up<4 || down<4) exit 1}' "$root/log"
    grep -q '510 640 false false false' "$root/log"
    grep -q ' 0 640 true false false' "$root/log"
    grep -q ' 0 640 true true false' "$root/log"
    grep -q '510 640 true false false' "$root/log" ;;
esac
echo "$CLICK_CASE passed"
