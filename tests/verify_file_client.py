# Synthetic client, used only by verify_files.sh on a private Wayland display.
import sys,os,shutil
from pathlib import Path
from PySide6.QtWidgets import QApplication,QWidget
from PySide6.QtCore import Qt,QTimer,QUrl,QMimeData
from PySide6.QtGui import QDrag
app=QApplication([])
mode=sys.argv[1]
case=os.environ['CLICK_CASE']
app_id={"files-multi-same": "middle", "files-multi-merge": "target"}.get(case,mode) if mode=="source" else mode
app.setDesktopFileName("local.stage."+app_id)
files=[Path.home()/'Source/Transfer.txt']
if case=="files-multi-batch": files.extend([Path.home()/'Source/second file.bin',Path.home()/'Source/Image.svg'])
class Client(QWidget):
    def mousePressEvent(self,e):
        self.start=e.position()
    def mouseMoveEvent(self,e):
        if case=="files-plain" or mode!="source" or not e.buttons() or not getattr(self,"start",None):return
        if (e.position()-self.start).manhattanLength()<15: return
        self.start=None
        mime=QMimeData()
        mime.setUrls([QUrl.fromLocalFile(str(path)) for path in files])
        mime.setData('application/x-kde4-urilist',b''.join(bytes(url.toEncoded())+b'\r\n' for url in mime.urls()))
        drag=QDrag(self)
        drag.setMimeData(mime)
        if case.startswith("files-label"):
            from PySide6.QtGui import QPixmap,QColor
            pix=QPixmap(72,28)
            pix.fill(QColor('#ff00af'))
            drag.setPixmap(pix)
        print("START")
        print("END",drag.exec(Qt.CopyAction))
    def dragEnterEvent(self,e):
        print("ENTER",e.mimeData().formats())
        e.acceptProposedAction()
    def dropEvent(self,e):
        # Dolphin also supplies KDE URLs when the disposable session lacks
        # a mounted document portal. Only the private fixture is accepted.
        mime=e.mimeData()
        if mime.hasFormat("application/x-kde4-urilist"):
            urls=[QUrl.fromEncoded(line) for line in bytes(mime.data("application/x-kde4-urilist")).splitlines() if line]
        else:
            urls=mime.urls()
        assert [Path(url.toLocalFile()) for url in urls]==files
        print("DROP",self.isActiveWindow())
        for path in files: shutil.copyfile(path,Path.home()/'Received'/path.name)
        e.setDropAction(Qt.CopyAction)
        e.accept()
w=Client()
w.setWindowTitle(mode)
w.resize(920,600)
w.setAcceptDrops(mode=="target")
if mode=="target" and case.startswith("files-stack"):
    sibling=Client()
    sibling.setWindowTitle("other target")
    # Either sibling may map first. Keep the badge at the same test coordinate.
    sibling.resize(w.size())
    sibling.setAcceptDrops(True)
    sibling.show()
if (mode=="source" and case in ("files-full","files-label-full")) or (mode=="middle" and case=="files-multi-full"):
    w.showFullScreen()
else:
    w.show()
QTimer.singleShot(18000,app.quit)
app.exec()
