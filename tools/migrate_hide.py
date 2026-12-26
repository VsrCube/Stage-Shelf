"""Move Stage Shelf's existing KDE hide binding to Alt+S without taking another action's key."""
from gi.repository import Gio, GLib
import sys
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
def call(method, signature, *args):
    return bus.call_sync('org.kde.kglobalaccel', '/kglobalaccel', 'org.kde.KGlobalAccel',
                         method, GLib.Variant(signature, args), None,
                         Gio.DBusCallFlags.NONE, 2500, None).unpack()[0]
def bindings(key):
    return call('getGlobalShortcutsByKey', '(i)', key)
def ours(row):
    return row[0]=='StageShelfHide' and row[2]=='kwin'
alt,meta = 0x08000053,0x10000053
current=bindings(alt)
previous=list(filter(ours,bindings(meta)))
if any(not ours(row) for row in current):
    sys.exit('Alt+S is already assigned to a different action')
if previous and '--check' not in sys.argv:
    name,label,component,title=previous[0][:4]
    keys=[key for key in previous[0][6] if key!=meta and key!=alt]
    # KGlobalAccel NoAutoloading. Keep any unrelated alternate sequences.
    call('setShortcut','(asaiu)',[component,name,title,label],[alt]+keys,4)
if not any(map(ours,bindings(alt))) or any(map(ours,bindings(meta))):
    sys.exit('StageShelfHide shortcut check failed')
print('StageShelfHide bound to Alt+S, Meta+S released')
