"""Measure the painted shelf during both slide directions in the virtual test compositor."""
from pathlib import Path
import sys
from PySide6.QtGui import QImage
from collections import defaultdict

frames=defaultdict(list)
for p in sorted(Path(sys.argv[1]).glob("*-*-*.png")):
    kind,number,ts=p.stem.split("-")
    if kind not in ("slide","reveal"): continue
    im=QImage(str(p))
    assert not im.isNull()
    # Sample a grid excluding the most transparent shadow pixels.
    edge=-1
    peak=0
    for y in range(10,im.height(),20):
        for x in range(im.width()-1,-1,-3):
            a=im.pixelColor(x,y).alpha()
            if a>70:
                edge=max(edge,x)
                peak=max(peak,a)
                if a>248: break
    frames[kind,int(number)].append((int(ts),edge,peak))
# The first hide is fullscreen entry or window overlap. The second
# follows the pointer leaving a revealed shelf. Both must visibly travel.
checks=[("slide",1),("reveal",1),("slide",2),("reveal",2)]
if len(sys.argv)>2 and sys.argv[2] in ("peek-swap-full","peek-swap-max"):
    checks.append(("slide",3))
for kind, number in checks:
    group=frames[kind,number]
    lit=[(t,x,a) for t,x,a in group if x>=0]
    assert lit, (number, "no rendered frames")
    direction=1 if kind=="reveal" else -1
    travel=direction*(lit[-1][1]-lit[0][1])
    elapsed=lit[-1][0]-lit[0][0]
    distinct=len(set(x for _,x,_ in lit))
    print(kind,number,distinct,"positions",elapsed,"ms",travel,"px")
    # Only the 64px strip outside the floating app moves on initial approach.
    narrow=sys.argv[2:3]==["peek-floating"] and (kind,number)==("slide",1)
    if narrow:
        assert elapsed>=240 and distinct>=11 and 44<travel<=64,(number,lit)
    else:
        assert elapsed>=255 and distinct>=14 and travel>150,(number,lit)
    assert max(abs(b[1]-a[1]) for a,b in zip(lit,lit[1:]))<travel*.25,("jump",lit)
    assert all(a>=245 for _,x,a in lit if x>30),("fading early",lit)
    assert all(direction*(b[1]-a[1])>=-4 for a,b in zip(lit,lit[1:])), ("reversed",lit)
