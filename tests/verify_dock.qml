// Only on the private stage-test compositor. Publish a real Wayland icon
// rectangle, move it while the client is hidden, then activate that task.
import QtQuick
import QtQuick.Window
import org.kde.taskmanager as Tasks
Window {
    id: panel
    visible: true
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    width: 60; height: 360
    title: "Test Dock"
    color: "#282b35"
    Tasks.TasksModel { id: tasks; groupMode: Tasks.TasksModel.GroupDisabled }
    Rectangle {
        id: slot
        x: 5; y: 50; width: 50; height: 50; color: "#50bdff"
    }
    Timer {
        interval: 80; running: true; repeat: true
        property int ticks: 0
        onTriggered: {
            ticks++
            for (let i=0; i<tasks.count; ++i) {
                const idx=tasks.makeModelIndex(i)
                const title=tasks.data(idx, Qt.DisplayRole)
                if (String(title).startsWith("Test 2")) {
                    if (ticks===24) slot.y=214
                    if (ticks<12 || ticks===24 || ticks===26) {
                        const pos=slot.mapToGlobal(0,0)
                        console.warn("DOCK_SLOT",pos.x,pos.y)
                        tasks.requestPublishDelegateGeometry(idx,Qt.rect(pos.x,pos.y,50,50),slot)
                    }
                    if (ticks===31) {
                        console.warn("DOCK_RESTORE",title)
                        tasks.requestActivate(idx)
                        stop()
                        done.start()
                    }
                    break
                }
            }
        }
    }
    Timer { id: done; interval: 1200; onTriggered: Qt.quit() }
}
