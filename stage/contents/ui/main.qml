import org.kde.plasma.workspace.dbus as Bus
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as K

Window {
    id: stage
    objectName: "StageShelf"
    readonly property string surfaceTag: "StageShelf-" + Date.now()
    title: surfaceTag
    function isShelfSurface(w) {
        return w && w.onAllDesktops && !w.minimizable && !w.resourceClass &&
            (w.caption===stage.surfaceTag || w.caption===stage.surfaceTag+"-preview")
    }
    property bool running: false
    property bool changing: false
    property bool byApp: true
    property var output: null
    property var desk: null
    property var groups: ({})
    property int groupSerial: 0
    property var hidden: []
    // User-minimized windows get cards too, but stay minimized on script unload.
    property var manual: ({})
    // These clients stay in Plasma's task manager. Keep their prior switcher
    // preference so restoring a window (or unloading the script) reverses it.
    property var dockOnly: ({})
    // Set only for the synchronous minimize event. The effect remembers
    // the corresponding EffectWindow across dock and desktop changes.
    property bool dockHiding: false
    property string front: ""
    property var cards: []
    property var area: output && desk ? K.Workspace.clientArea(K.Workspace.MaximizeArea,output,desk) : Qt.rect(0,0,0,0)

    function key(w) { return String(w.internalId) }
    // Groups share a workspace. A stack is only a list of windows from one app.
    function group(w) { return groups[key(w)] || key(w) }
    function appId(w) {
        const id=String(w.desktopFileName || w.resourceClass || w.resourceName || "")
        return id.split("/").pop().trim().toLowerCase().replace(/\.desktop$/, "") || key(w)
    }
    // Hold a compact row for each stack during a file drag. The outgoing
    // group replaces just the selected member, even if another row contains
    // the same app. Discard these temporary assignments on button release.
    property var carrySlots: null
    property var carryLayout: null
    property var savedOrder: null
    function lockSlots() {
        if(carrySlots || picker || !cards.length) return
        const slots={}
        for(let i=0; i<cards.length; ++i)
            for(const w of cards[i]) if(w) slots[key(w)]=tiles.get(i).gid
        carrySlots=slots
        savedOrder=Object.assign({},stackOrder)
        carryLayout=layoutFor(cards)
    }
    function exchangeSlot(id) {
        if(!carrySlots) return
        const outgoing=windows().filter(o=>group(o)===front && !o.minimized)
        for(const o of outgoing) carrySlots[key(o)]=id
        const keys=outgoing.map(o=>key(o))
        stackOrder[id]=keys.concat((stackOrder[id]||[]).filter(k=>!keys.includes(k)))
    }
    function unlockSlots() {
        if(!carrySlots) return
        carrySlots=null
        carryLayout=null
        stackOrder=savedOrder
        savedOrder=null
        if(running && !changing && desk===K.Workspace.currentDesktop) update()
    }
    function stack(w) {
        if(carrySlots && carrySlots[key(w)]) return carrySlots[key(w)]
        if(!byApp) return group(w)
        const id=appId(w)
        const set=groups[key(w)]
        // Keep multi-app workspaces together. A group made entirely of one
        // application can share its shelf card with the other windows of that app.
        if(set && windows().some(o=>group(o)===set && appId(o)!==id)) return set
        return "app-"+id
    }
    property string picker: ""
    property var stackOrder: ({})
    // Keep the stack origin in screen coordinates relative to the centre.
    // The shelf itself changes height as the picker replaces the compact list.
    property real fanOrigin: 0
    property int fanDepth: 0
    property real fanWidth: 0
    property real fanCardHeight: 0
    property real fanOffset: 0
    property real fanScale: 1
    property real fanYaw: tilt
    property real fanLevel: 0
    property int fanHeight: 0
    property real spread: 1
    property var compactOrder: []
    property real compactScroll: 0
    property string opening: ""
    function chooseStack(id) {
        if(id) {
            const tile=list.itemAtIndex(tilesIndex(id))
            if(!tile || !tile.frontLayer || !tile.canExpand || picker || opening) return
            compactOrder=[]
            for(let i=0;i<tiles.count;i++) compactOrder.push(tiles.get(i).gid)
            compactScroll=list.contentY-list.originY
            fanOrigin=list.y+tile.y-list.contentY+tile.metrics.center-height/2
            fanHeight=height
            fanDepth=tile.depth
            fanWidth=tile.frontLayer.width
            fanCardHeight=tile.frontLayer.height
            fanOffset=tile.surface.x+tile.surface.width/2-shelfWidth/2
            fanScale=tile.surface.scale
            fanYaw=tile.surface.yaw
            fanLevel=tile.metrics.level
            opening=id
            dimOthers.restart()
        } else if(picker) {
            fan.stop()
            fan.to=0
            fan.restart()
        } else {
            opening=""
            list.positionViewAtBeginning()
        }
    }
    Timer {
        id: dimOthers
        interval: 90
        onTriggered: {
            const id=stage.opening
            stage.opening=""
            if(!id || !stage.running || !stage.visible || !(stage.cardLookup[id]?.length>1)) return
            stage.spread=0
            stage.picker=id
            stage.update()
            list.positionViewAtBeginning()
            if(!stage.picker) return
            fan.to=1
            fan.restart()
        }
    }
    NumberAnimation {
        id: fan
        target: stage
        property: "spread"
        to: 1
        duration: 365
        easing.type: Easing.InOutSine
        onFinished: {
            if(to!==0 || !stage.picker) return
            stage.picker=""
            stage.update(-1,"",stage.compactOrder)
            list.forceLayout()
            list.contentY=list.originY+Math.min(stage.compactScroll,Math.max(0,list.contentHeight-list.height))
        }
    }
    onPickerChanged: {
        if(!picker) {
            fan.stop()
            spread=1
        }
    }
    function openCard(w,id) {
        if(!eligible(w)) return
        opening=""
        const source=previewRect(w,tilesIndex(id))
        // Picker rows have per-window IDs. Restore the compact ordering
        // when exchanging the selected group with the foreground group.
        const chosen=picker
        picker=""
        select(w,source,null,null,chosen)
    }
    // The selection overlay is a fixed fullscreen surface. Both the
    // launcher and screenshot editor are ordinary movable windows.
    function screenshotTool(w) {
        const id=appId(w)
        return id==="org.kde.spectacle" || id==="spectacle" ||
               String(w.resourceClass).toLowerCase()==="org.kde.spectacle"
    }
    function captureOverlay(w) {
        return w.fullScreen && !w.moveable && !w.resizeable && screenshotTool(w)
    }
    // Fullscreen clients still need a card when another preview is picked.
    // arrange() never resizes them.
    function isRunner(w) {
        if(!w) return false
        const id=String(w.resourceClass || w.desktopFileName || "").toLowerCase()
        return id==="krunner" || id==="org.kde.krunner" || id==="org.kde.krunner.desktop"
    }
    function isPlasma(w) {
        if(!w) return false
        const id=String(w.resourceClass || "").toLowerCase()
        return isRunner(w) || id==="plasmashell" || id==="org.kde.plasmashell" ||
               String(w.resourceName || "").toLowerCase()==="plasmashell"
    }
    function eligible(w) {
        return w && w.normalWindow && !isPlasma(w) && !dockOnly[key(w)] && !captureOverlay(w) && !w.skipTaskbar && !w.specialWindow && !w.transient &&
               !w.keepAbove && !w.onAllDesktops && w.minimizable &&
               w.output === output && w.desktops.indexOf(desk)>=0 &&
               (!w.activities.length || w.activities.indexOf(K.Workspace.currentActivity)>=0)
    }
    function windows() {
        return K.Workspace.stackingOrder.filter(w=>eligible(w)).reverse()
    }
    // Save the pre-drag frame. Restore it while hidden, before expanding a card.
    property var returnFrames: ({})
    function restoreReturnFrame(w) {
        const frame=returnFrames[key(w)]
        if(!frame) return
        delete returnFrames[key(w)]
        if(w.tile) w.tile.unmanage(w)
        if(Number(w.maximizeMode)!==0) w.setMaximize(false,false)
        w.frameGeometry=frame
    }
    property var placed: ({})
    property var cardLookup: ({})
    // One clock length for the edge slide, thumbnail landing and native
    // window flight. The motion effect reads it from this QWindow.
    readonly property int slideDuration: 385
    property bool inFlight: false
    property rect flightRect: Qt.rect(0,0,0,0)
    property real flightTilt: 0
    readonly property real tilt: 16
    readonly property int gap: 18
    readonly property int cardW: shelfWidth-26
    readonly property int cardH: Math.round(shelfWidth*.66)
    readonly property int margin: picker || emptyShelf ? 44 : 8
    // Measure the outer corners after projecting each layer. Wide and tall
    // windows get the same free space above/below, without stretching content.
    function layoutFor(cards) {
        let rows=[], offset=0, right=0
        const angle=picker ? 0 : tilt*Math.PI/180
        const depth=Math.sin(angle)/(cardW*3.4)
        for(let i=0;i<cards.length;i++) {
            const level=Math.max(-1,Math.min(1,(cards.length-1)/2-i))
            const slope=level*Math.sin(angle)*.128
            const layers=Math.max(0,Math.min(2,cards[i].length-1))
            let top=0,bottom=0
            for(let n=0;n<Math.min(3,cards[i].length);n++) {
                // The front window defines the whole stack silhouette.
                const w=cards[i][0]
                if(!w) continue
                const f=Math.min((cardW-layers*9)/Math.max(1,w.width),(cardH-layers*6)/Math.max(1,w.height))
                const halfW=f*w.width/2-n, halfH=f*w.height/2-n
                const offsetLayer=n-layers*.5
                for(const x of [offsetLayer*9-halfW,offsetLayer*9+halfW]) {
                    right=Math.max(right,x*Math.cos(angle)/(1+depth*x))
                    top=Math.min(top,(slope*x-(halfH+offsetLayer*6))/(1+depth*x))
                    bottom=Math.max(bottom,(slope*x+(halfH-offsetLayer*6))/(1+depth*x))
                }
            }
            const size=Math.ceil(bottom-top)+gap
            rows.push({offset:offset,height:size,center:gap/2-top,level:level,bottom:bottom})
            offset+=size
        }
        // The widest projected layer determines where the first painted
        // pixel enters. Include the shadow and allow for subpixel scaling.
        return {rows:rows,total:offset,span:Math.min(shelfWidth,Math.ceil(shelfWidth/2+right+4))}
    }
    readonly property var layoutData: carryLayout && !picker && cards.length===carryLayout.rows.length ?
        carryLayout : layoutFor(cards)
    readonly property int viewport: Math.max(1,Math.min(area.height-2*margin-20,layoutData.total))
    property var dragWindow: null
    property point dragPoint: Qt.point(0,0)
    property real dragDistance: 0
    function dropBounds() {
        // QML rect properties are live references. Freeze before the ghost closes.
        return Qt.rect(ghost.preview.x,ghost.preview.y,ghost.preview.width,ghost.preview.height)
    }
    function previewRect(w,idx) {
        // Capture before replacing the row. mapToItem includes the live
        // hover, pressed scale, stack depth, perspective, scroll and slide.
        const tile=idx>=0 && visible ? list.itemAtIndex(idx) : null
        const layer=tile && tile.topWindow===w ? tile.frontLayer : null
        if(layer) {
            const box=layer.mapToItem(stage.contentItem,0,0,layer.width,layer.height)
            if(box.width>1 && box.height>1 && box.y<height && box.y+box.height>0)
                return Qt.rect(stage.x+box.x,stage.y+box.y,box.width,box.height)
        }
        return slotRect(w,idx)
    }
    function slotRect(w,idx) {
        const r=w.frameGeometry
        const scale=Math.min(cardW/Math.max(1,r.width),cardH/Math.max(1,r.height))
        const sw=Math.max(1,r.width*scale)
        const sh=Math.max(1,r.height*scale)
        const row=layoutData.rows[idx]
        const cy=row ? Math.max(sh/2,Math.min(viewport-sh/2,
                 row.offset+row.center-(list.contentY-list.originY))) : viewport/2
        return Qt.rect(area.x+(shelfWidth-sw)*.5-4,area.y+(area.height-viewport)*.5+cy-sh/2,sw,sh)
    }
    property bool requestReturn: false
    property bool returnAccepted: false
    property var returning: null
    function finishReturn() {
        clearApproach()
        swapShrink.stop()
        shrink.stop()
        returning=null
        glide.destination=null
    }
    function startReturn(w,idx,swap=false) {
        glide.progress=0
        returning=w
        if(idx>=0) list.positionViewAtIndex(idx,ListView.Contain)
        glide.destination=idx>=0 ? list.itemAtIndex(idx) : null
        if(swap) swapShrink.restart()
        else shrink.restart()
    }
    function releasePreview(commit) {
        const w=dragWindow
        if(!w) return
        const from=dropBounds()
        if(!commit && running && (!covered || peeking) && eligible(w) && w.minimized) {
            // A preview dragged partway out never changed minimization state.
            // Land it with the same texture, without waiting for a KWin signal.
            const idx=tilesIndex(picker ? "pick-"+key(w) : stack(w))
            glide.source=from
            glide.fallback=slotRect(w,idx)
            startReturn(w,idx)
        }
        dragWindow=null
        if(commit) combine(w,from)
    }
    function setMinimized(w, value, target, angle, animateReturn=false, swap=false) {
        if(w.minimized===value) return
        flightRect=target || Qt.rect(0,0,0,0)
        flightTilt=angle
        if(returning && (animateReturn || returning===w)) finishReturn()
        if(animateReturn) {
            const f=w.frameGeometry
            if(masked!==w) glide.source=Qt.rect(f.x,f.y,f.width,f.height)
            glide.fallback=Qt.rect(target.x,target.y,target.width,target.height)
            requestReturn=true
            returnAccepted=false
        }
        inFlight=!!target
        try { w.minimized=value }
        finally { inFlight=false; requestReturn=false }
        if(animateReturn && (returnAccepted || masked===w) && w.minimized) {
            startReturn(w,tilesIndex(stack(w)),swap)
        }
    }
    function arrange(w,drop) {
        const id=key(w)
        if(w.fullScreen || (placed[id] && !drop) || !w.moveable || w.tile || Number(w.maximizeMode)!==0) return
        const r=w.frameGeometry
        if(r.width<1 || r.height<1 || r.width>area.width || r.height>area.height) return
        const preferredInset=shelfWidth+32
        const inset=drop || r.width>area.width-preferredInset ? 0 : preferredInset
        const n=windows().filter(o=>group(o)===front && placed[key(o)]).length%4
        const factor=w.resizeable && !placed[id] ? Math.max(1,Math.min(1.1,
            (area.width-inset-36)/r.width,(area.height-48)/r.height,
            w.maxSize.width/r.width,w.maxSize.height/r.height)) : 1
        const ww=Math.round(r.width*factor), hh=Math.round(r.height*factor)
        const dx=drop ? drop.x-area.x : (area.width-ww)/2+n*28
        const dy=drop ? drop.y-area.y : (area.height-hh)/2+n*28
        const x=Math.round(area.x+Math.max(inset,Math.min(area.width-ww,dx)))
        const y=Math.round(area.y+Math.max(0,Math.min(area.height-hh,dy)))
        const old=placed[id] ? placed[id].old : Qt.rect(r.x,r.y,r.width,r.height)
        placed[id]={old:old,x:x,y:y,width:ww,height:hh}
        w.frameGeometry=Qt.rect(x,y,ww,hh)
    }
    function restore(teardown=false) {
        changing=true
        if(teardown) unmask()
        if(!teardown) {
            finishReturn()
            dragWindow=null
            moving=null
            returnReady=false
            parked=""
            wallpaper=false
            layouts={}
        }
        const active=K.Workspace.activeWindow
        try {
            for (const w of K.Workspace.stackingOrder) {
                if(!w) continue
                if(teardown) releaseFromDock(w)
                restoreReturnFrame(w)
                const p=placed[key(w)]
                if(p && w.normalWindow && !w.fullScreen && !w.tile && Number(w.maximizeMode)===0 &&
                   Math.abs(w.x-p.x)<1 && Math.abs(w.y-p.y)<1 &&
                   Math.abs(w.width-p.width)<1 && Math.abs(w.height-p.height)<1) w.frameGeometry=p.old
                if(hidden.indexOf(key(w))>=0 && !manual[key(w)]) {
                    if(teardown) {
                        w.minimized=false
                        continue
                    }
                    const idx=tilesIndex(stack(w))
                    setMinimized(w,false,idx<0?null:slotRect(w,idx),tilt)
                }
            }
            if(!teardown && eligible(active) && !active.minimized) K.Workspace.activeWindow=active
            // Clearing the model resizes the internal QWindow and triggers a
            // synchronous render. During KWin shutdown the renderer is gone.
            if(teardown) return
            returnFrames={}
            placed={}
            groups={}
            stackOrder={}
            picker=""
            manual={}
            hidden=[]
            cardLookup={}
            tiles.clear()
            cards=[]
            front=""
        } finally { changing=false }
    }
    // Keep the restore target separate from visibility. With no foreground
    // window, every available card stays accessible on the desktop.
    property string parked: ""
    property bool wallpaper: false
    function revealDesktop(fromWallpaper=true) {
        if(!running || changing || covered || dragWindow || K.Workspace.activeScreen!==output) return
        const all=windows()
        opening=""
        if (parked || wallpaper) {
            wallpaper=false
            const target=all.find(w=>key(w)===parked && hidden.includes(key(w))) ||
                         all.find(w=>hidden.includes(key(w)))
            parked=""
            if(target) select(target)
            return
        }
        const visibleWindows=all.filter(w=>!w.minimized)
        if(!visibleWindows.length) return
        changing=true
        try {
            wallpaper=fromWallpaper
            parked=key(visibleWindows[0])
            picker=""
            front=""
            update(0,stack(visibleWindows[0]))
            for(const w of visibleWindows) {
                if(!hidden.includes(key(w))) hidden.push(key(w))
                setMinimized(w,true,slotRect(w,tilesIndex(stack(w))),tilt,visibleWindows.length===1)
            }
        } finally { changing=false }
    }
    // The shelf follows KWin startup and rebuilds on workspace changes.
    property bool startupEnabled: true
    Timer {
        id: startShelf
        running: stage.startupEnabled
        interval: 550
        onTriggered: {
            if(stage.running) return
            if(!K.Workspace.activeScreen || !K.Workspace.currentDesktop) {
                restart()
                return
            }
            stage.toggle()
        }
    }
    // Retain the actual minimized and grouped clients on inactive desktops.
    // Releasing all of them for 550 ms on each switch exposed the back windows.
    property var layouts: ({})
    property string layoutKey: ""
    property bool switchingDesktop: false
    function currentLayoutKey() {
        return K.Workspace.currentDesktop.id+"|"+K.Workspace.currentActivity+"|"+output.name
    }
    function workspaceChanged() {
        externalCarry(false)
        if(!running) return
        if(!K.Workspace.currentDesktop || !K.Workspace.activeScreen) {
            retryLayout.restart()
            return
        }
        changing=true
        let next=null
        try {
            const order=[]
            for(let i=0;i<tiles.count;i++) order.push(tiles.get(i).gid)
            refresh.closedFront=""
            layouts[layoutKey]={front,parked,wallpaper,order:picker ? compactOrder : order}
            groupFlight.stop()
            finishReturn()
            moving=null
            returnReady=false
            dragWindow=null
            opening=""
            picker=""
            desk=K.Workspace.currentDesktop
            output=K.Workspace.activeScreen
            layoutKey=currentLayoutKey()
            const saved=layouts[layoutKey]
            front=saved?.front || ""
            parked=saved?.parked || ""
            wallpaper=!!saved?.wallpaper
            resetPeek()
            const all=windows()
            for(const w of all) {
                if(w.minimized && !hidden.includes(key(w))) {
                    hidden.push(key(w))
                    manual[key(w)]=true
                }
            }
            const active=K.Workspace.activeWindow
            next=all.find(w=>w===active && !w.minimized) ||
                 all.find(w=>group(w)===front && !w.minimized) || all.find(w=>!w.minimized)
            if(next) {
                parked=""
                wallpaper=false
                front=group(next)
            }
            update(-1,"",saved?.order)
            list.positionViewAtBeginning()
        } finally { changing=false }
        // New workspaces can have several regular clients already mapped.
        // Fold those into their initial layout in the same compositor turn.
        if(next && !covered && windows().some(w=>!w.minimized && group(w)!==front)) {
            switchingDesktop=true
            try { select(next) }
            finally { switchingDesktop=false }
        }
    }
    Timer { id: retryLayout; interval: 100; onTriggered: stage.workspaceChanged() }
    function releaseFromDock(w) {
        const id=key(w), saved=dockOnly[id]
        if(!saved) return false
        delete dockOnly[id]
        w.skipSwitcher=saved.skipSwitcher
        return true
    }
    function hideToDock() {
        const w=K.Workspace.activeWindow
        if(!running || changing || moving || dragWindow || !eligible(w) || w.minimized) return
        const id=key(w)
        const peers=windows().filter(o=>o!==w && group(o)===group(w) && !o.minimized)
        changing=true
        try {
            // Exclude this ID before minimizing, so the ordinary minimize
            // observer and any delayed regroup cannot create a shelf card.
            dockOnly[id]={skipSwitcher:w.skipSwitcher}
            w.skipSwitcher=true
            dockHiding=true
            try { w.minimized=true }
            finally { dockHiding=false }
            if(!w.minimized) {
                releaseFromDock(w)
                return
            }
            finishReturn()
            groupFlight.stop()
            opening=""
            picker=""
            delete manual[id]
            hidden=hidden.filter(k=>k!==id)
            parked=""
            wallpaper=false
            front=peers.length ? group(peers[0]) : ""
            update()
        } finally { changing=false }
        // Preserve an active group. Otherwise bring a previously staged
        // window forward, leaving explicitly minimized clients alone.
        const next=peers[0] || windows().find(o=>hidden.includes(key(o)) && !manual[key(o)])
        if(next) select(next)
    }
    K.ShortcutHandler {
        name: "StageShelfHide"
        text: "Hide active window until restored from the dock"
        sequence: "Alt+S"
        onActivated: stage.hideToDock()
    }
    K.ShortcutHandler {
        name: "StageShelfDesktop"
        text: "Reveal or restore Stage Shelf windows"
        sequence: ""
        onActivated: stage.revealDesktop()
    }
    function toggle() {
        startShelf.stop()
        if (running) {
            running=false
            externalCarry(false)
            restore()
            return
        }
        output=K.Workspace.activeScreen
        desk=K.Workspace.currentDesktop
        layoutKey=currentLayoutKey()
        running=true
        let w=K.Workspace.activeWindow
        for(const item of windows()) {
            if(item.minimized) {
                hidden.push(key(item))
                manual[key(item)]=true
            }
        }
        if(covered && !eligible(w)) { update(); return }
        if(!eligible(w) || w.minimized) w=windows().find(x=>!x.minimized)
        if(w) select(w)
        else update()
    }
    ListModel { id: tiles }
    function tilesIndex(name) {
        for(let i=0;i<tiles.count;i++) if(tiles.get(i).gid===name) return i
        return -1
    }
    function update(slot=-1,previous="",preferred=null) {
        if (!running) return
        let buckets={}
        for (const w of windows()) {
            const id=stack(w)
            if (group(w)===front || (w.minimized && hidden.indexOf(key(w))<0)) continue
            if (!buckets[id]) buckets[id]=[]
            buckets[id].push(w)
        }
        for(const id of Object.keys(buckets)) {
            if(!id.startsWith("app-")) continue
            const siblings=buckets[id]
            const order=(stackOrder[id] || []).filter(k=>siblings.some(w=>key(w)===k))
            for(const w of siblings) if(!order.includes(key(w))) order.push(key(w))
            stackOrder[id]=order
            siblings.sort((a,b)=>order.indexOf(key(a))-order.indexOf(key(b)))
        }
        if(picker) {
            const options=buckets[picker]
            if(!options || options.length<2) picker=""
            else {
                buckets={}
                for(const w of options) buckets["pick-"+key(w)]=[w]
            }
        }
        // Exchange a card in place. Preserve the order and scene graph of every other preview.
        let ids=preferred ? preferred.filter(id=>!!buckets[id]) : []
        for(let i=0;!preferred && i<tiles.count;i++) {
            const id=tiles.get(i).gid
            if(buckets[id]) ids.push(id)
        }
        if(buckets[previous] && !ids.includes(previous))
            ids.splice(Math.max(0,slot),0,previous)
        for(const id of Object.keys(buckets)) if(!ids.includes(id)) ids.push(id)
        for(const id of ids) {
            const old=cardLookup[id], next=buckets[id]
            if(old && old.length===next.length && old.every((w,i)=>w===next[i])) buckets[id]=old
        }
        // Updating cards resizes the KWin surface and can render synchronously.
        // Clear stale window references before a delegate can be built mid-resize.
        cardLookup=buckets
        cards=ids.map(id=>buckets[id])
        for(let i=0;i<ids.length;i++) {
            if(i<tiles.count && tiles.get(i).gid===ids[i]) continue
            const from=tilesIndex(ids[i])
            if(from>=0) tiles.move(from,i,1)
            else if(i<tiles.count && !buckets[tiles.get(i).gid]) tiles.setProperty(i,"gid",ids[i])
            else tiles.insert(i,{gid:ids[i]})
        }
        if(tiles.count>ids.length) tiles.remove(ids.length,tiles.count-ids.length)
    }
    function select(w, source=null, drop=null, returned=null, chosen="") {
        if (!running || changing || !eligible(w)) return
        changing=true
        wallpaper=false
        parked=""
        try {
            const all=windows()
            const was=returned || all.find(o=>group(o)===front)
            const previous=was ? stack(was) : ""
            const to=group(w)
            const idx=chosen ? compactOrder.indexOf(chosen) : tilesIndex(stack(w))
            const origin=source || (idx>=0 ? previewRect(w,idx) : null)
            if(front!==to) picker=""
            front=to
            lastApp=w
            update(returned ? 0 : idx,previous,chosen ? compactOrder : null)
            // A single outgoing window can use the same landing as a drag.
            // Keep concurrent group returns on KWin's multi-window effect.
            const outgoing=all.filter(o=>group(o)!==front && !o.minimized)
            if(outgoing.length && visible && !switchingDesktop && !drop) groupFlight.restart()
            for (const other of outgoing) {
                if(!hidden.includes(key(other))) hidden.push(key(other))
                const id=stack(other)
                const single=other===was && outgoing.length===1 && visible &&
                    cardLookup[id]?.[0]===other && !drop
                setMinimized(other,true,slotRect(other,tilesIndex(id)),tilt,other===returned || single, single && !returned && !!origin)
                // Settle application resize acknowledgements while off stage.
                arrange(other,null)
            }
            for (const other of all) {
                if(group(other)!==front) continue
                const i=hidden.indexOf(key(other))
                if(i<0 && other.minimized && other!==w) continue
                if(i>=0) hidden.splice(i,1)
                delete manual[key(other)]
                restoreReturnFrame(other)
                arrange(other,other===w ? drop : null)
                setMinimized(other,false,origin,drop?0:tilt)
            }
            if (K.Workspace.activeWindow!==w) K.Workspace.activeWindow=w
        } finally { changing=false }
    }
    function combine(w, drop=null) {
        if(!eligible(w)) return
        if(!front) {
            if(drop) select(w,drop,drop)
            return
        }
        const id=group(w)
        const origin=drop || previewRect(w,tilesIndex(picker ? "pick-"+key(w) : stack(w)))
        picker=""
        const joined="set-"+(++groupSerial)
        for (const other of windows()) if(group(other)===id || group(other)===front) groups[key(other)]=joined
        front=joined
        select(w,origin,drop)
    }
    function detach(w,peers) {
        delete groups[key(w)]
        if(peers.length===1) delete groups[key(peers[0])]
        const id=stack(w)
        if(id.startsWith("app-"))
            stackOrder[id]=[key(w)].concat((stackOrder[id] || []).filter(k=>k!==key(w)))
        picker=""
        return id
    }
    function minimizeToShelf(w) {
        if(!running || changing || !eligible(w) || !w.minimized || hidden.includes(key(w))) return
        opening=""
        const peers=windows().filter(o=>o!==w && group(o)===group(w))
        const active=group(w)===front
        const id=detach(w,peers)
        const peer=peers.find(o=>!o.minimized)
        if(active) {
            front=peer ? group(peer) : ""
            if(!peer) parked=key(w)
        }
        manual[key(w)]=true
        hidden.push(key(w))
        update(0,id)
        const idx=tilesIndex(id)
        if(idx<0 || covered) return
        const f=w.frameGeometry
        finishReturn()
        glide.source=Qt.rect(f.x,f.y,f.width,f.height)
        glide.fallback=slotRect(w,idx)
        startReturn(w,idx)
    }
    // Used synchronously by the minimize effect in either signal order.
    function nativeMinimize(pid,x,y) {
        if(!running || changing) return false
        return windows().some(w=>w.minimized && w.pid===pid &&
            Math.abs(w.x-x)<1 && Math.abs(w.y-y)<1 &&
            (returning===w || !hidden.includes(key(w))))
    }
    function separate(w, frame=null) {
        if (!running || changing || !eligible(w) || group(w)!==front || w.minimized) return
        const peers=windows().filter(o=>o!==w && group(o)===front)
        const peer=peers.find(o=>!o.minimized)
        if(!peer && !frame) return
        if(frame) returnFrames[key(w)]=frame
        const id=detach(w,peers)
        if(peer) select(peer,null,null,w)
        else revealDesktop(false)
        const index=tilesIndex(id)
        if(index>=0) list.positionViewAtIndex(index,ListView.Contain)
    }
    function activated(w) {
        if(!running || changing || desk!==K.Workspace.currentDesktop || !eligible(w) || w.minimized) return
        lastApp=w
        if (group(w)!==front || !w.minimized && hidden.indexOf(key(w))>=0) select(w)
    }
    property var moving: null
    property rect initialFrame: Qt.rect(0,0,0,0)
    property bool returnReady: false
    property real approach: 0
    property var masked: null
    property bool maskReady: false
    property point grip: Qt.point(.5,0)
    function unmask() {
        maskReady=false
        masked=null
    }
    function clearApproach() {
        unmask()
        approach=0
        glide.prepared=null
    }
    // Scale the live texture around the point originally grabbed. The real
    // window keeps its native frame, pointer grab and input throughout.
    function followMove(w) {
        const pos=K.Workspace.cursorPos, r=w.frameGeometry
        // Overlap alone is a normal move. Shrink around the grab point
        // only as the pointer itself approaches the return target.
        const start=Math.min(initialFrame.x+grip.x*initialFrame.width,area.x+shelfWidth*1.48)
        const end=area.x+shelfWidth*.22
        const t=Math.min(1,Math.max(0,(start-pos.x)/Math.max(1,start-end)))
        if(!running || covered || returning || !eligible(w) || w.x>=initialFrame.x-1 ||
           pos.y<area.y || pos.y>=area.y+area.height || pos.x<output.geometry.x || t<.002) {
            clearApproach()
            return
        }
        const fit=Math.min(1,cardW/r.width,cardH/r.height)
        approach=t*t*(3-2*t)
        const scale=1-(1-fit)*.84*approach
        const dw=r.width*(1-scale), dh=r.height*(1-scale)
        glide.source=Qt.rect(r.x+dw*grip.x,r.y+dh*grip.y,r.width-dw,r.height-dh)
        glide.progress=0
        glide.prepared=w
        masked=w
    }
    function inReturnZone(w) {
        const pos=K.Workspace.cursorPos
        // Leave room for placing a floating window across the shelf.
        return running && !changing && !covered && eligible(w) &&
            pos.x>=output.geometry.x && pos.x<area.x+shelfWidth*.45 &&
            pos.y>=area.y && pos.y<area.y+area.height &&
            (emptyShelf || pos.x<output.geometry.x+3 || (pos.y>=y && pos.y<y+height)) &&
            w.x<initialFrame.x-10
    }
    // Some apps publish their final Wayland app ID after their first frame.
    Timer { id: regroup; interval: 90; onTriggered: if(stage.running) stage.update() }
    // Give each signal connection a QML owner. KWin can keep real windows
    // alive across shelf reloads, long after this script has been destroyed.
    property var observers: ({})
    function observeMove(w) {
        if(!w || !w.normalWindow || observers[key(w)]) return
        observers[key(w)]=moveObserver.createObject(stage.contentItem,{target:w})
    }
    Component {
        id: moveObserver
        Connections {
            function onMinimizedChanged() {
                if(!target) return
                if(!target.minimized && stage.releaseFromDock(target)) {
                    if(stage.running && !stage.changing && stage.eligible(target) &&
                       stage.desk===K.Workspace.currentDesktop) stage.select(target)
                    return
                }
                if(!stage.running || stage.changing || !stage.eligible(target)) return
                if(target.minimized) stage.minimizeToShelf(target)
                else if(stage.hidden.includes(stage.key(target))) stage.select(target)
            }
            function onWindowClassChanged() { if(stage.running) regroup.restart() }
            function onDesktopFileNameChanged() { if(stage.running) regroup.restart() }
            function onInteractiveMoveResizeStarted() {
                const w=target
                if(!stage.running || stage.changing || !w.move || !stage.eligible(w)) return
                const r=w.frameGeometry
                stage.finishReturn()
                const pos=K.Workspace.cursorPos
                stage.grip=Qt.point(Math.min(1,Math.max(0,(pos.x-r.x)/r.width)),
                                    Math.min(1,Math.max(0,(pos.y-r.y)/r.height)))
                stage.initialFrame=Qt.rect(r.x,r.y,r.width,r.height)
                stage.moving=w
                stage.returnReady=false
            }
            function onInteractiveMoveResizeStepped() {
                if(stage.moving!==target) return
                stage.returnReady=stage.inReturnZone(target)
                stage.followMove(target)
            }
            function onInteractiveMoveResizeFinished() {
                const w=target
                if(stage.moving!==w) return
                const accept=stage.inReturnZone(w)
                stage.moving=null
                stage.returnReady=false
                try {
                    if(!accept) return
                    const f=stage.initialFrame, a=stage.area
                    const x=Math.max(a.x,Math.min(a.x+a.width-f.width,f.x))
                    const y=Math.max(a.y,Math.min(a.y+a.height-f.height,f.y))
                    // A drop at x=0 can queue a half-screen resize in KWin.
                    // Cancel it before the thumbnail changes aspect ratio.
                    if(w.tile) w.tile.unmanage(w)
                    stage.separate(w,Qt.rect(x,y,f.width,f.height))
                } finally { stage.clearApproach() }
            }
        }
    }
    Component.onCompleted: {
        console.warn("Stage Shelf 1.21 ready")
        // Keep the user's current floating window in place on a live reload.
        const active=K.Workspace.activeWindow
        if(active && active.normalWindow && !active.minimized && !active.fullScreen &&
           !isPlasma(active) && !active.tile && Number(active.maximizeMode)===0) {
            const r=active.frameGeometry
            placed[key(active)]={old:Qt.rect(r.x,r.y,r.width,r.height),
                                 x:r.x,y:r.y,width:r.width,height:r.height}
        }
        for(const w of K.Workspace.stackingOrder) observeMove(w)
    }
    Component.onDestruction: if(running) restore(true)

    K.ShortcutHandler {
        name: "StageShelfToggle"
        text: "Show Stage Shelf (1.21)"
        sequence: "Meta+Ctrl+S"
        onActivated: {
            if(!stage.running) stage.toggle()
            stage.wallpaper=false
            if(stage.autoHide || stage.partialStrip) {
                stage.peeking=true
                shortcutHold.restart()
            }
            stage.chooseStack("")
        }
    }
    K.ShortcutHandler {
        name: "StageShelfRemove"
        text: "Detach current window from Stage Shelf group"
        sequence: "Meta+Alt+U"
        onActivated: if(stage.running) stage.separate(K.Workspace.activeWindow)
    }
    Connections {
        target: K.Workspace
        function onWindowActivated(w) { stage.activated(w) }
        function onWindowAdded(w) {
            if(stage.isShelfSurface(w)) {
                w.skipsCloseAnimation=true
                return
            }
            // KRunner is a temporary focus owner, never a new foreground app.
            if(stage.isRunner(w)) return
            stage.observeMove(w)
            refresh.restart()
        }
        function onWindowRemoved(w) {
            if(stage.isShelfSurface(w)) return
            if(w===stage.lastApp) stage.lastApp=null
            if(w) delete stage.dockOnly[stage.key(w)]
            if(w && stage.observers[stage.key(w)]) {
                stage.observers[stage.key(w)].destroy()
                delete stage.observers[stage.key(w)]
            }
            if(stage.returning===w || glide.prepared===w) stage.finishReturn()
            if(stage.dragWindow===w) stage.dragWindow=null
            if(stage.moving===w) {
                stage.moving=null
                stage.returnReady=false
            }
            if(stage.running && w) {
                delete stage.manual[stage.key(w)]
                delete stage.placed[stage.key(w)]
                delete stage.returnFrames[stage.key(w)]
                const oldGroup=stage.group(w)
                if(stage.front && oldGroup===stage.front) refresh.closedFront=stage.front
                delete stage.groups[stage.key(w)]
                if(oldGroup.startsWith("set-")) {
                    const peers=stage.windows().filter(o=>o!==w && stage.group(o)===oldGroup)
                    if(peers.length===1) {
                        delete stage.groups[stage.key(peers[0])]
                        if(stage.front===oldGroup) stage.front=stage.group(peers[0])
                    }
                }
                const i=stage.hidden.indexOf(stage.key(w))
                if(i>=0) stage.hidden.splice(i,1)
            }
            refresh.restart()
        }
        function onCurrentDesktopChanged() { stage.workspaceChanged() }
        function onCurrentActivityChanged() { stage.workspaceChanged() }
        function onScreensChanged() { stage.workspaceChanged() }
    }
    Timer {
        id: refresh
        // Only a foreground removal may promote a staged client. A blank
        // layout can have neither a front group nor a wallpaper restore ID.
        property string closedFront: ""
        interval: 120
        onTriggered: {
            const lostFront=closedFront!=="" && closedFront===stage.front
            closedFront=""
            if(!stage.running) return
            if(stage.isRunner(K.Workspace.activeWindow)) {
                stage.update()
                return
            }
            if(stage.covered) {
                // A fullscreen app can be launched before its app ID arrives.
                // Keep its peers available without stealing focus.
                const full=K.Workspace.activeWindow
                if(stage.eligible(full) && stage.front!==stage.group(full)) stage.select(full)
                else stage.update()
                return
            }
            let w=K.Workspace.activeWindow
            for(const item of stage.windows()) if(item.minimized && !stage.hidden.includes(stage.key(item))) stage.minimizeToShelf(item)
            if(stage.parked || stage.wallpaper) {
                if(stage.eligible(w) && !w.minimized) stage.select(w)
                else stage.update()
            } else if(stage.eligible(w) && !w.minimized && !stage.picker) stage.select(w)
            else if(lostFront && !stage.windows().some(x=>stage.group(x)===stage.front)) {
                let next=stage.windows().find(x=>stage.hidden.includes(stage.key(x)) && !stage.manual[stage.key(x)])
                if(next) stage.select(next)
                else stage.update()
            } else stage.update()
        }
    }
    // The tray, launcher and other Plasma widgets temporarily own focus.
    // Keep using the front app for visibility during that handoff.
    property var lastApp: null
    readonly property var focused: {
        const w=K.Workspace.activeWindow
        if(!w || w.minimized || w.desktopWindow) return null
        if(!isPlasma(w) && w.normalWindow && !w.transient) return w
        if(lastApp && lastApp.output===output && !lastApp.minimized && group(lastApp)===front) return lastApp
        return w
    }
    property bool covered: !!focused && focused.output===output && focused.fullScreen && !isPlasma(focused)
    onCoveredChanged: {
        if(covered) {
            opening=""
            // Restoring a fullscreen client also changes "covered" mid-swap.
            // The outgoing texture is still on its way to the shelf.
            if(!returning) finishReturn()
            dragWindow=null
        } else if(running) refresh.restart()
    }
    // KWin fullscreen and maximizing into the usable area below a panel
    // are distinct. Never use the maximize test to exclude a managed client.
    readonly property bool filled: {
        const w=focused, a=area
        if(!w || isPlasma(w) || !w.normalWindow || w.minimized || w.output!==output || a.width<=0 || a.height<=0) return false
        const f=w.frameGeometry
        return Number(w.maximizeMode)===3 ||
               (f.x<=a.x+2 && f.y<=a.y+2 && f.x+f.width>=a.x+a.width-2 &&
                f.y+f.height>=a.y+a.height-2)
    }
    // Measure from the left edge, independent of thumbnail size or slide progress.
    // At 125% scaling the 64/80 logical pixel thresholds are 80/100 screen pixels.
    readonly property int hideAt: 64
    readonly property int revealAt: 80
    readonly property real edgeDistance: {
        const w=focused
        if(!running || emptyShelf || !w || !w.normalWindow || isPlasma(w) ||
           w.minimized || w.output!==output || w.width<=0 || w.height<=0) return Infinity
        const f=w.frameGeometry
        if(f.x+f.width<=x || f.y>=y+height || f.y+f.height<=y) return Infinity
        return f.x-x
    }
    property bool nearby: false
    onEdgeDistanceChanged: {
        if(edgeDistance<=hideAt) nearby=true
        else if(edgeDistance>=revealAt) nearby=false
    }
    readonly property bool autoHide: covered || filled || nearby
    property bool peeking: false
    // A swap can briefly have no focused client between minimizing the old
    // window and restoring the new one. Keep the destination above both
    // clients through the landing and any subsequent auto-hide slide.
    Timer { id: groupFlight; interval: stage.slideDuration }
    readonly property bool landing: !!returning || groupFlight.running
    readonly property bool concealed: autoHide && !peeking && !dragWindow && !returnReady && !landing
    property bool peekOverlay: false
    function syncOverlay() {
        if(peeking || landing) peekOverlay=true
        else if(!autoHide || (!visible && !remapping)) peekOverlay=false
    }
    onPeekingChanged: syncOverlay()
    onLandingChanged: syncOverlay()
    onVisibleChanged: syncOverlay()
    function resetPeek() {
        leaveEdge.stop()
        shortcutHold.stop()
        peeking=false
    }
    function pointerOnShelf(pos) {
        return pos.x>=x && pos.x<x+width && pos.y>=y && pos.y<y+height
    }
    onAutoHideChanged: {
        resetPeek()
        // A preview click can enter fullscreen without moving the pointer.
        // Keep an already visible shelf open until the pointer actually leaves.
        if(autoHide && visible && exposure>.96 && !moving &&
           !focused?.resize && pointerOnShelf(K.Workspace.cursorPos)) peeking=true
        syncOverlay()
    }
    onEmptyShelfChanged: if(emptyShelf) resetPeek()
    // A partial shelf opens from its visible strip. Once open, allow travel
    // across the entire row, even while the previews are still sliding out.
    readonly property bool partialStrip: !autoHide && edgeDistance<shelfWidth
    onPartialStripChanged: if(!partialStrip && !autoHide) resetPeek()
    function pollEdge() {
        const pos=K.Workspace.cursorPos
        const left=output.geometry.x
        const inside=pos.x>=left && pos.y>=area.y && pos.y<area.y+area.height
        const edge=inside && pos.x<left+3
        const over=inside && pos.x<stage.x+shelfWidth+8 && pos.y>=stage.y-8 && pos.y<stage.y+height+8
        // Keep an already open shelf available when a drag activates a maximized app.
        const inStrip=partialStrip && pointerOnShelf(pos)
        if(((autoHide ? edge : inStrip) && !moving && !focused?.resize) ||
           (over && (peeking || (carrying && visible && exposure>.96 && !partialStrip))) || dragWindow) {
            leaveEdge.stop()
            shortcutHold.stop()
            peeking=true
        } else if(peeking && !shortcutHold.running && !leaveEdge.running) leaveEdge.start()
    }
    Timer {
        interval: 24
        repeat: true
        running: stage.running && !!stage.output && (stage.autoHide || stage.partialStrip) && !stage.emptyShelf
        onTriggered: stage.pollEdge()
    }
    Timer { id: shortcutHold; interval: 1600 }
    Timer { id: leaveEdge; interval: 165; onTriggered: stage.peeking=false }
    // This is spring loading, not a drop target. Only the destination app
    // decides what happens when the user lets go of the original drag.
    // KWin's internal shelf does not forward Wayland drag motion. Remap it
    // for pass-through only after the native no-drop surface is ready.
    property bool guardReady: false
    property bool remapping: false
    property int guardSerial: 0
    property string guardBox: ""
    function mapInput(pass) {
        if(guardReady===pass) return
        remapping=true
        guardReady=pass
        remapping=false
    }
    function placeGuard(renew=false) {
        const active=running && carrying && visible && exposure>.01
        const box=active ? [x,y,width,height] : [0,0,0,0]
        const signature=active ? box.join(",") : ""
        if(signature===guardBox && (!renew || !active)) return
        guardBox=signature
        const serial=++guardSerial
        if(!active) mapInput(false)
        const reply=Bus.SessionBus.asyncCall({service:"local.StageShelf.DragGuard",
            path:"/DragGuard",iface:"local.StageShelf.DragGuard",member:"Place",
            arguments:box,signature:"(iiii)"})
        if(!active) return
        const ready=()=>{
            if(guardSerial===serial && carrying) mapInput(reply.isValid && reply.value===true)
        }
        if(reply.isFinished) ready()
        else reply.finished.connect(ready)
    }
    Timer {
        interval: 750
        running: stage.running && stage.carrying && stage.visible
        repeat: true
        onTriggered: stage.placeGuard(true)
    }
    property bool carrying: false
    property var swappedAt: null
    property string carryPicker: ""
    property Item carryTile: null
    property var carryClient: null
    property bool carryExpand: false
    property real carryProgress: 0
    property var fanPointer: null
    function clearCarry() {
        holdCard.stop()
        carryTile=null
        carryClient=null
        carryProgress=0
    }
    function externalCarry(value) {
        if(carrying===value) return
        clearCarry()
        // Undo only the fan that this gesture opened if the drag was abandoned.
        if(!value && carryPicker) {
            if(opening===carryPicker) opening=""
            else if(picker===carryPicker) chooseStack("")
        }
        carryPicker=""
        swappedAt=null
        fanPointer=null
        carrying=value
        if(!value) unlockSlots()
        placeGuard()
    }
    function carryIndex(p) {
        if(p.x<stage.x || p.x>=stage.x+stage.width) return -1
        const local=list.mapFromItem(stage.contentItem,p.x-stage.x,p.y-stage.y)
        return list.contains(local) ? list.indexAt(local.x,local.y+list.contentY) : -1
    }
    function checkCarry(commit=false) {
        const p=K.Workspace.cursorPos
        // A swap replaces the hovered preview. Block that slot until the
        // pointer leaves it, including when the layout moves under a still hand.
        if(swappedAt) {
            if(Math.abs(p.x-swappedAt.x)+Math.abs(p.y-swappedAt.y)<10) return
            const index=carryIndex(p)
            if(index>=0 && index===carryIndex(swappedAt)) return
            swappedAt=null
        }
        if(!carrying || !visible || !running || changing || moving ||
           dragWindow || returning || opening || spread<1 || exposure<.96 ||
           desk!==K.Workspace.currentDesktop || list.moving) {
            clearCarry()
            return
        }
        if(fanPointer) {
            if(Math.abs(p.x-fanPointer.x)+Math.abs(p.y-fanPointer.y)<10) return
            fanPointer=null
        }
        const x=p.x-stage.x, y=p.y-stage.y
        if(x<0 || x>=stage.width) { clearCarry(); return }
        if(picker && back.contains(back.mapFromItem(stage.contentItem,x,y))) {
            if(carryTile!==back) {
                clearCarry()
                carryTile=back
                holdCard.restart()
            } else if(commit) {
                clearCarry()
                fanPointer=p
                carryPicker=""
                chooseStack("")
            }
            return
        }
        const i=carryIndex(p)
        const tile=i>=0 ? list.itemAtIndex(i) : null
        const w=tile && tile.topWindow
        if(!w || !w.minimized || !eligible(w) || !tile.frontLayer) {
            clearCarry()
            return
        }
        const badge=tile.badge
        const onBadge=badge.visible && badge.contains(badge.mapFromItem(stage.contentItem,x,y))
        const layer=tile.frontLayer
        if(!onBadge && !layer.contains(layer.mapFromItem(stage.contentItem,x,y))) {
            clearCarry()
            return
        }
        const expand=onBadge && tile.canExpand
        if(carryTile!==tile || carryClient!==w || carryExpand!==expand) {
            clearCarry()
            carryTile=tile
            carryClient=w
            carryExpand=expand
            holdCard.restart()
        } else if(commit) {
            clearCarry()
            lockSlots()
            if(expand) {
                fanPointer=p
                chooseStack(tile.gid)
                carryPicker=opening
            } else {
                exchangeSlot(picker || tile.gid)
                swappedAt=p
                carryPicker=""
                openCard(w,tile.gid)
            }
        }
    }
    Timer {
        interval: 24
        repeat: true
        running: stage.running && stage.carrying && (stage.visible || !!stage.guardBox)
        onTriggered: { stage.placeGuard(); stage.checkCarry() }
    }
    NumberAnimation {
        id: holdCard
        target: stage
        property: "carryProgress"
        duration: 430
        from: 0; to: 1
        easing.type: Easing.Linear
        onFinished: stage.checkCarry(true)
    }
    property bool emptyShelf: running && cards.length===0
    // Keep the cards opaque until the last pixel is off screen. The shelf
    // surface stays mapped for the entire slide, including quick reversals.
    property real exposure: concealed ? 0 : 1
    readonly property real slideX: (exposure-1)*(emptyShelf ? shelfWidth : Math.min(exposedWidth,layoutData.span))
    Behavior on exposure {
        NumberAnimation {
            duration: stage.slideDuration
            // Spread travel more evenly across frames, easing to rest at both ends.
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.26,0,0.69,1,1,1]
        }
    }
    // Map the transparent surface at the start of a reveal, before the
    // animation advances, so the live thumbnails can render the first frame.
    visible: !remapping && !!stage.output && stage.running && (!concealed || exposure>0) && (!stage.emptyShelf || stage.returnReady)
    // KWin snapshots input transparency when mapping an internal window.
    flags: Qt.FramelessWindowHint | Qt.BypassWindowManagerHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowStaysOnTopHint | (guardReady ? Qt.WindowTransparentForInput : 0)
    color: "transparent"
    // Keep a full-size layout behind the app. Resize only the native input
    // surface so the overlapped part cannot intercept clicks or file drags.
    readonly property int shelfWidth: Math.max(192,Math.min(384,Math.round(stage.area.width*.164)))
    readonly property int stripWidth: Math.min(shelfWidth,Math.max(0,Math.floor(edgeDistance)))
    // Focus, placement and landing can each update the target in the same
    // event loop turn. Commit the settled width once, before the next frame.
    readonly property int targetWidth: peekOverlay || dragWindow || returnReady || covered || filled ?
                                       shelfWidth : stripWidth
    property int exposedWidth: shelfWidth
    function applyWidth() { exposedWidth=targetWidth }
    onTargetWidthChanged: {
        if(moving || focused?.resize || !running) applyWidth()
        else Qt.callLater(applyWidth)
    }
    Behavior on exposedWidth {
        enabled: stage.running && !stage.autoHide && !stage.emptyShelf &&
                 !stage.moving && !stage.focused?.resize && !stage.landing &&
                 !stage.dragWindow && !stage.returnReady
        NumberAnimation {
            duration: stage.slideDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.26,0,0.69,1,1,1]
        }
    }
    width: Math.max(1,exposedWidth)
    onWidthChanged: if(carrying) placeGuard()
    height: stage.running ? Math.max(viewport+margin*2,picker && spread<1 ? fanHeight : 0) : 40
    x: stage.area.x
    y: stage.area.y+(stage.area.height-height)/2
    // Move the visible strip as a unit when only part of a card is exposed.
    Item {
        id: shelfClip
        height: stage.height
        width: stage.exposedWidth
        clip: width<stage.shelfWidth
        transform: Translate { x: stage.slideX }
        Item { id: shelfCanvas; width: stage.shelfWidth; height: stage.height }
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        visible: stage.emptyShelf && stage.returnReady
        source: "go-previous-symbolic"
        isMask: true
        color: "white"
        width: 28; height: 28
    }
    Rectangle {
        parent: shelfCanvas
        visible: !!stage.picker
        opacity: stage.spread
        width: 32; height: 32; y: 6; radius: 16
        anchors.horizontalCenter: parent.horizontalCenter
        color: back.containsMouse || stage.carryTile===back ? "#ec485766" : "#cb242a33"
        Rectangle {
            visible: stage.carryTile===back
            anchors.bottom: parent.bottom
            width: parent.width*stage.carryProgress
            height: 3; radius: 1.5
            color: "#a0f6d3"
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: 19; height: 19
            source: "go-previous-symbolic"
            isMask: true
            color: "white"
        }
        MouseArea {
            id: back
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: stage.chooseStack("")
        }
    }
    ListView {
        id: list
        parent: shelfCanvas
        enabled: !stage.concealed
        visible: stage.running && !stage.emptyShelf
        anchors.fill: parent
        anchors.topMargin: stage.running && !stage.emptyShelf ? (stage.height-stage.viewport)/2 : 0
        anchors.bottomMargin: anchors.topMargin
        clip: !stage.picker || stage.spread===1
        boundsBehavior: Flickable.StopAtBounds
        model: tiles
        displaced: Transition {
            NumberAnimation { properties:"x,y"; duration:stage.picker ? 0 : 285; easing.type:Easing.OutCubic }
        }
        delegate: Item {
            id: tile
            required property string gid
            required property int index
            readonly property var metrics: stage.layoutData.rows[index] ||
                 ({height:1,center:0,level:0,bottom:0})
            readonly property var members: stage.cardLookup[gid] || []
            // Both app stacks and manually grouped windows use the same picker.
            readonly property bool canExpand: members.length>1
            readonly property var topWindow: members.length ? members[0] : null
            readonly property int depth: Math.max(0,Math.min(2,members.length-1))
            readonly property alias surface: face
            readonly property alias badge: icons
            readonly property Item frontLayer: layers.count ? layers.itemAt(layers.count-1) : null
            readonly property bool lifted: (mouse.containsMouse && stage.exposure>.96) || stage.carryTile===tile
            readonly property bool dragged: !!topWindow && stage.dragWindow===topWindow
            width: stage.shelfWidth
            height: metrics.height
            // Stagger the fan continuously, with zero velocity at both ends.
            // Start at the same geometry used for the folded backing plates.
            readonly property real folded: stage.picker ?
                (1-stage.spread)*(1+stage.spread*Math.min(index,5)*.095) : 0
            readonly property int plate: Math.min(index,stage.fanDepth)
            z: stage.picker ? (list.count-index) : 0
            opacity: stage.opening && stage.opening!==gid ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 95 } }
            transform: Translate {
                y: tile.folded*(stage.fanOrigin+list.height/2-tile.y+list.contentY-tile.metrics.center)
            }
            Item {
                id: face
                anchors.centerIn: parent
                anchors.verticalCenterOffset: tile.metrics.center-tile.height*.5
                anchors.horizontalCenterOffset: stage.picker ? stage.fanOffset*tile.folded :
                                                tile.lifted ? 0 : -1
                Behavior on anchors.horizontalCenterOffset {
                    enabled: !stage.picker
                    NumberAnimation { duration: 185; easing.type: Easing.InOutSine }
                }
                width: stage.cardW
                height: stage.cardH
                opacity: tile.dragged ? .12 : 1
                scale: stage.picker ? 1+(stage.fanScale-1)*tile.folded :
                       tile.dragged ? .87 : mouse.pressed ? .97 : tile.lifted ? 1.016 : 1
                Behavior on opacity { NumberAnimation { duration: 105; easing.type: Easing.InOutQuad } }
                Behavior on scale { enabled: !stage.picker; NumberAnimation { duration: 195; easing.type: Easing.InOutSine } }
                // Perspective around the centre. Keep the taper proportional at every DPI.
                property real yaw: stage.picker ? stage.fanYaw*tile.folded : tile.lifted ? 0 : stage.tilt
                Behavior on yaw { enabled: !stage.picker; NumberAnimation { duration: 215; easing.type: Easing.InOutSine } }
                readonly property real radians: yaw*Math.PI/180
                // The upper and lower previews lean toward one shared vanishing point.
                readonly property real level: stage.picker ? stage.fanLevel : tile.metrics.level
                readonly property real slope: level*Math.sin(radians)*.128
                // Slide the card itself. Keep the app badge on the visible strip.
                readonly property real stripX: Math.min(0,stage.exposedWidth-(tile.width+icons.frontWidth)/2)
                transform: [
                    Translate { x: -face.width*.5; y: -face.height*.5 },
                    Matrix4x4 {
                        matrix: Qt.matrix4x4(Math.cos(face.radians),0,0,0,
                                             face.slope,1,0,0,
                                             0,0,1,0,
                                             Math.sin(face.radians)/(face.width*3.4),0,0,1)
                    },
                    Translate { x: face.width*.5+face.stripX; y: face.height*.5 }
                ]
                Repeater {
                    id: layers
                    model: tile.members.slice(0,3).reverse()
                    delegate: Item {
                        required property var modelData
                        required property int index
                        readonly property int layerIndex: Math.min(3,tile.members.length)-1-index
                        readonly property real ratio: tile.topWindow ?
                            Math.max(.05,tile.topWindow.width/Math.max(1,tile.topWindow.height)) : 1
                        readonly property real maxW: face.width-tile.depth*9
                        readonly property real maxH: {
                            const height=face.height-tile.depth*6
                            if(!stage.carryLayout || stage.picker) return height
                            const room=Math.min(tile.metrics.center,tile.height-tile.metrics.center)
                            return Math.min(height,Math.max(1,(room-stage.gap/2)*1.86-tile.depth*6))
                        }
                        readonly property real openW: Math.min(maxW,maxH*ratio)-2*layerIndex
                        readonly property real openH: Math.min(maxH,maxW/ratio)-2*layerIndex
                        readonly property real shift: layerIndex-tile.depth*.5+
                                                      tile.folded*(tile.plate-stage.fanDepth*.5)
                        width: Math.max(1,openW+tile.folded*(stage.fanWidth-2*tile.plate-openW))
                        height: Math.max(1,openH+tile.folded*(stage.fanCardHeight-2*tile.plate-openH))
                        x: (face.width-width)*.5+shift*9
                        y: (face.height-height)*.5-shift*6
                        readonly property int band: stage.picker && tile.folded>.01 ? tile.plate : layerIndex
                        opacity: stage.picker && tile.index>stage.fanDepth ? Math.min(1,(1-tile.folded)*3) : 1
                        id: plateItem
                        readonly property real cornerSize: Math.min(9,Math.min(width,height)*.25)
                        readonly property color plateColor: band===2 ? "#27303d" : band===1 ? "#404c5b" : "#1b2029"
                        readonly property bool useShader: GraphicsInfo.api!==GraphicsInfo.Software
                        ShaderEffect {
                            visible: plateItem.useShader
                            anchors.fill: parent
                            anchors.margins: -padding
                            property real padding: 4
                            property size extent: Qt.size(plateItem.width,plateItem.height)
                            property real corner: plateItem.cornerSize
                            property color base: plateItem.plateColor
                            property real rim: plateItem.band ? .33 : .46
                            fragmentShader: Qt.resolvedUrl("frame.frag.qsb")
                        }
                        Rectangle {
                            visible: !plateItem.useShader
                            anchors.fill: parent
                            antialiasing: true
                            radius: plateItem.cornerSize
                            color: plateItem.plateColor
                            border.color: plateItem.band ? "#66dae2ef" : "#83eef5ff"
                        }
                        // Render one live client per compact stack. Additional
                        // windows become live as their individual rows fan out.
                        Loader {
                            anchors.fill: parent; anchors.margins: plateItem.useShader ? 0 : 1
                            active: parent.layerIndex===0 && !!parent.modelData
                            opacity: stage.picker && tile.index>0 ? Math.min(1,(1-tile.folded)*2.6) : 1
                            sourceComponent: K.WindowThumbnail {
                                wId: tile.topWindow ? tile.topWindow.internalId : ""
                                layer.enabled: plateItem.useShader
                                // Keep a stable texture size while the picker moves.
                                layer.textureSize: Qt.size(
                                    Math.ceil(Math.min(stage.cardW*4, tile.topWindow ? tile.topWindow.width : stage.cardW)),
                                    Math.ceil(Math.min(stage.cardH*4, tile.topWindow ? tile.topWindow.height : stage.cardH)))
                                layer.smooth: true
                                layer.effect: ShaderEffect {
                                    property size extent: Qt.size(width,height)
                                    property real corner: plateItem.cornerSize
                                    fragmentShader: Qt.resolvedUrl("card.frag.qsb")
                                }
                            }
                        }
                    }
                }
            }
            Row {
                id: icons
                readonly property real frontWidth: tile.frontLayer ? tile.frontLayer.width : stage.cardW
                x: Math.max(6,(tile.width-frontWidth)/2-7-tile.depth*4.5+face.stripX)
                y: Math.max(0,tile.metrics.center+tile.metrics.bottom-height*.81)
                visible: !stage.picker
                z: 3
                spacing: -5
                opacity: face.opacity * (tile.topWindow===stage.returning ? Math.min(1,Math.max(0,(glide.progress-.8)*5)) : 1)
                Repeater {
                    model: tile.members.filter((w,i,a)=>w && a.findIndex(o=>o && stage.appId(o)===stage.appId(w))===i).slice(0,3)
                    delegate: Kirigami.Icon {
                        required property var modelData
                        width: Math.min(42,Math.round(stage.shelfWidth*.126)); height: width
                        source: modelData ? modelData.icon : "application-x-executable"
                        HoverHandler { id: badgeHover; cursorShape: Qt.PointingHandCursor }
                        z: badgeHover.hovered ? 2 : 0
                        scale: badgeHover.hovered ? 1.19 : 1
                        Behavior on scale { NumberAnimation { duration: 175; easing.type: Easing.OutBack } }
                        transform: Translate {
                            y: badgeHover.hovered ? -6 : 0
                            Behavior on y { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: tile.canExpand
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: stage.chooseStack(tile.gid)
                        }
                    }
                }
            }
            MouseArea {
                id: mouse
                property real startX: 0
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: event => { startX=event.x; stage.dragDistance=0 }
                onPositionChanged: event => {
                    if (!pressed || !(pressedButtons & Qt.LeftButton) || !tile.topWindow) return
                    if (!tile.dragged && event.x-startX<12) return
                    preventStealing=true
                    if(!stage.dragWindow) {
                        stage.finishReturn()
                        glide.progress=0
                    }
                    stage.dragDistance=Math.max(stage.dragDistance,event.x-startX)
                    stage.dragPoint=Qt.point(stage.x+event.x,stage.y+list.y+tile.y-list.contentY+event.y)
                    stage.dragWindow=tile.topWindow
                }
                onCanceled: { if(tile.dragged) stage.releasePreview(false); preventStealing=false }
                onReleased: event => {
                    const w=tile.topWindow
                    preventStealing=false
                    if(!w) return
                    if(tile.dragged) {
                        stage.releasePreview(event.x>width)
                    } else if(event.button===Qt.RightButton || event.modifiers & Qt.ShiftModifier) {
                        stage.combine(w)
                    } else if(containsMouse) stage.openCard(w,tile.gid)
                }
            }
            Rectangle {
                visible: stage.carryTile===tile
                anchors.horizontalCenter: parent.horizontalCenter
                y: tile.metrics.center+tile.metrics.bottom-10
                width: Math.min(104,icons.frontWidth*.55)
                height: 5; radius: 2.5
                color: "#cf0b1017"
                Rectangle {
                    width: parent.width*stage.carryProgress
                    height: parent.height; radius: parent.radius
                    color: "#a0f6d3"
                }
            }
            DropArea {
                anchors.fill: parent
                onEntered: event => {
                    if(event.hasUrls) stage.externalCarry(true)
                    else event.accepted=false
                }
                onExited: stage.externalCarry(false)
                onDropped: event => { stage.externalCarry(false); event.accepted=false }
            }
        }
    }
    // A single click-through surface for the entire drag and return. Changing
    // its native geometry during the drag would trigger desktop resize effects.
    Window {
        id: glide
        objectName: "StageShelfReturn"
        title: stage.surfaceTag+"-preview"
        transientParent: null
        flags: Qt.FramelessWindowHint | Qt.BypassWindowManagerHint | Qt.WindowDoesNotAcceptFocus |
               Qt.WindowStaysOnTopHint | Qt.WindowTransparentForInput
        color: "transparent"
        readonly property var ownerShelf: stage
        property var prepared: null
        readonly property var previewWindow: stage.dragWindow || stage.returning || prepared
        readonly property rect startFrame: stage.dragWindow ? ghost.preview : source
        visible: !!previewWindow && stage.running &&
                 (!stage.covered || stage.peeking || !!stage.returning)
        property rect source: Qt.rect(0,0,1,1)
        property rect fallback: Qt.rect(0,0,1,1)
        property var destination: null
        property real progress: 0
        x: stage.area.x
        y: stage.area.y
        width: Math.max(1,stage.area.width)
        height: Math.max(1,stage.area.height)
        function mix(a,b) { return a+(b-a)*progress }
        NumberAnimation {
            id: swapShrink
            target: glide
            property: "progress"
            from: 0; to: 1
            duration: stage.slideDuration
            easing.type: Easing.InOutSine
            onFinished: stage.finishReturn()
        }
        NumberAnimation {
            id: shrink
            target: glide
            property: "progress"
            from: 0; to: 1
            duration: 510
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.33,0.04,0.36,1,1,1]
            onFinished: stage.finishReturn()
        }
        Item {
            id: travel
            opacity: stage.approach>0 && !stage.maskReady ? .005 : 1
            readonly property var tile: glide.destination
            readonly property var face: tile ? tile.surface : null
            readonly property real p: glide.progress
            readonly property real depth: tile ? tile.depth : 0
            readonly property real zoom: face ? face.scale : 1
            readonly property real ratio: stage.returning ?
                stage.returning.width/Math.max(1,stage.returning.height) : 1
            readonly property real fit: Math.min((stage.cardW-depth*9)/ratio,stage.cardH-depth*6)
            readonly property real endW: face ? fit*ratio*zoom : glide.fallback.width
            readonly property real endH: face ? fit*zoom : glide.fallback.height
            readonly property real cx: stage.slideX+(face ? stage.x+face.x+face.width/2+face.stripX :
                glide.fallback.x+glide.fallback.width/2)
            readonly property real cy: face ? stage.y+list.y+tile.y-list.contentY+face.y+face.height/2 :
                glide.fallback.y+glide.fallback.height/2
            width: glide.mix(glide.startFrame.width,endW)
            height: glide.mix(glide.startFrame.height,endH)
            x: glide.mix(glide.startFrame.x+glide.startFrame.width/2,cx)-glide.x-width/2
            y: glide.mix(glide.startFrame.y+glide.startFrame.height/2,cy)-glide.y-height/2
            // Reproduce the front layer's projection, including its stack
            // offset, hover scale and yaw, at the exact end of the flight.
            readonly property real radians: (face ? face.radians : 0)*p
            readonly property real slope: (face ? face.level : 0)*Math.sin(radians)*.128
            transform: [
                Translate { x: -travel.width/2-travel.depth*4.5*travel.zoom*travel.p
                            y: -travel.height/2+travel.depth*3*travel.zoom*travel.p },
                Matrix4x4 {
                    matrix: Qt.matrix4x4(Math.cos(travel.radians),0,0,0,
                                         travel.slope,1,0,0,
                                         0,0,1,0,
                                         Math.sin(travel.radians)/(stage.cardW*travel.zoom*3.4),0,0,1)
                },
                Translate { x: travel.width/2; y: travel.height/2 }
            ]
            Rectangle {
                anchors.fill: parent
                opacity: stage.returning || stage.approach>0 ? 1 : 0
                radius: 7*travel.p
                color: "#2b313d"
                border.color: "#83eef5ff"
                border.width: travel.p>.75 ? 1 : 0
            }
            Loader {
                anchors.fill: parent
                anchors.margins: travel.p
                active: !!glide.previewWindow
                sourceComponent: K.WindowThumbnail { wId:glide.previewWindow ? glide.previewWindow.internalId : "" }
            }
        }
    }
    // These are coordinates within the fixed overlay, not a moving window.
    Item {
        id: ghost
        visible: stage.running && !!stage.dragWindow
        readonly property real fit: stage.dragWindow ?
            Math.min(1,stage.area.width*.78/stage.dragWindow.width,stage.area.height*.85/stage.dragWindow.height) : 0
        width: stage.dragWindow ? Math.round(stage.dragWindow.width*fit) : 1
        height: stage.dragWindow ? Math.round(stage.dragWindow.height*fit) : 1
        scale: !stage.dragWindow ? .2 : Math.min(1,Math.max(.2,stage.cardW/width+stage.dragDistance/(stage.shelfWidth*1.4)))
        Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
        readonly property rect preview: Qt.rect(Math.round(stage.dragPoint.x-width*scale*.5),
                                                Math.round(stage.dragPoint.y-height*scale*.24),
                                                width*scale,height*scale)
    }
}
