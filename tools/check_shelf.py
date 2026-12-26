"""Report shelf dimensions, counts or optional app identifiers. No input, titles or pixels."""
import tempfile, uuid, sys
from pathlib import Path
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SESSION,None)
loop = GLib.MainLoop()
tag='stagedimensions'+uuid.uuid4().hex
received=[]
def report(conn,sender,path,iface,method,params,reply):
    received.append(params.unpack()[0])
    reply.return_value(None)
    loop.quit()
node=Gio.DBusNodeInfo.new_for_xml('<node><interface name="local.Stage.Check"><method name="Size"><arg name="size" type="s" direction="in"/></method></interface></node>')
reg=bus.register_object('/Check',node.interfaces[0],report,None,None)
def kw(path,interface,method,args=None):
    return bus.call_sync('org.kde.KWin',path,'org.kde.kwin.'+interface,method,args,None,0,2200,None).unpack()
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'check.js'
    query = """const ws=workspace.stackingOrder.filter(w=>w.normalWindow && !w.skipTaskbar && !w.specialWindow && !w.transient && !w.keepAbove && !w.skipSwitcher && !w.onAllDesktops && w.minimizable && w.output===workspace.activeScreen && w.desktops.indexOf(workspace.currentDesktop)>=0 && (!w.activities.length || w.activities.indexOf(workspace.currentActivity)>=0));
const f=workspace.activeWindow;
const result={eligible:ws.length,minimized:ws.filter(w=>w.minimized).length,fullScreen:!!(f && f.fullScreen),overlap:!!(f && f.normalWindow && f.x<336),visibleShelf:workspace.stackingOrder.some(w=>w.onAllDesktops && !w.minimizable && /^StageShelf-[0-9]+$/.test(w.caption))};
""" if "--counts" in sys.argv else """const result = [];
for (const w of workspace.stackingOrder) {
  if (w.onAllDesktops && !w.minimizable && /^StageShelf-[0-9]+$/.test(w.caption))
    result.push([w.width,w.height]);
}
"""
    if "--apps" in sys.argv:
        query = """const result=workspace.stackingOrder.filter(w=>w.normalWindow && !w.skipTaskbar && !w.transient && !w.specialWindow && w.output===workspace.activeScreen && w.desktops.indexOf(workspace.currentDesktop)>=0).map(w=>[w.resourceClass,w.resourceName,String(w.desktopFileName).split("/").pop(),w.minimized]);"""
    p.write_text(query+'''callDBus("%s","/Check","local.Stage.Check","Size",JSON.stringify(result));''' %bus.get_unique_name())
    idx=kw('/Scripting','Scripting','loadScript',GLib.Variant('(ss)',(str(p),tag)))[0]
    assert idx>=0
    try:
        kw('/Scripting/Script'+str(idx),'Script','run')
        GLib.timeout_add(1600,loop.quit)
        if not received: loop.run()
        print('Shelf app IDs' if '--apps' in sys.argv else 'Shelf counts' if '--counts' in sys.argv else 'Shelf dimensions',received or 'unavailable')
    finally:
        kw('/Scripting','Scripting','unloadScript',GLib.Variant('(s)',(tag,)))
