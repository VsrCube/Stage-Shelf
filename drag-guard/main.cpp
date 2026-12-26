// SPDX-License-Identifier: GPL-3.0-or-later
// Give the Wayland compositor a native surface under the internal thumbnails
// during a drag. It never accepts a drop or requests the offered data.
#include <QApplication>
#include <QDBusConnectionInterface>
#include <QDBusContext>
#include <QDBusMessage>
#include <QDragEnterEvent>
#include <QScreen>
#include <QTimer>
#include <QWidget>
#include <QWindow>
#include <LayerShellQt/Window>

class Guard : public QWidget, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "local.StageShelf.DragGuard")
    using Layer = LayerShellQt::Window;
    QTimer lease, idle;
    Layer *layer;
    void dismiss() {
        lease.stop();
        hide();
        idle.start();
    }
    void dragEnterEvent(QDragEnterEvent *event) override { event->ignore(); }
public:
    Guard() {
        setAttribute(Qt::WA_TranslucentBackground);
        setAttribute(Qt::WA_ShowWithoutActivating);
        setWindowFlags(Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);
        setAcceptDrops(true);
        winId();
        layer=Layer::get(windowHandle());
        layer->setScope("stage-shelf-drag-guard");
        layer->setLayer(Layer::LayerOverlay);
        layer->setAnchors(Layer::Anchors(Layer::AnchorTop) | Layer::AnchorLeft);
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(Layer::KeyboardInteractivityNone);
        lease.setInterval(2400);
        idle.setInterval(15000);
        connect(&lease,&QTimer::timeout,this,&Guard::dismiss);
        connect(&idle,&QTimer::timeout,qApp,&QApplication::quit);
        idle.start();
    }
public slots:
    Q_SCRIPTABLE bool Place(int x, int y, int width, int height) {
        if (!calledFromDBus() || message().service()!=connection().interface()->serviceOwner("org.kde.KWin").value())
            return false;
        if (width<=0 || height<=0) { dismiss(); return false; }
        QScreen *screen=QGuiApplication::screenAt({x,y});
        if (!screen || width>384 || !screen->geometry().contains(QRect(x,y,width,height))) {
            dismiss();
            return false;
        }
        idle.stop();
        lease.start();
        if (screen!=windowHandle()->screen()) {
            hide();
            windowHandle()->setScreen(screen);
        }
        auto pos=QPoint(x,y)-screen->geometry().topLeft();
        layer->setMargins({pos.x(),pos.y(),0,0});
        resize(width,height);
        show();
        return true;
    }
};
int main(int argc,char **argv) {
    QApplication app(argc,argv);
    if (app.platformName()!="wayland") return 1;
    app.setQuitOnLastWindowClosed(false);
    Guard guard;
    auto bus=QDBusConnection::sessionBus();
    if (!bus.registerObject("/DragGuard",&guard,QDBusConnection::ExportScriptableSlots) ||
        !bus.registerService("local.StageShelf.DragGuard")) return 2;
    return app.exec();
}
#include "main.moc"
