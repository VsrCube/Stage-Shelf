"""Package the stage script and the optional compositor effect for this KDE version."""
from pathlib import Path
import subprocess
from zipfile import ZipFile,ZIP_DEFLATED
root=Path(__file__).resolve().parent
for name in ('card.frag','frame.frag'):
    shader=root/'stage/contents/ui'/name
    subprocess.run(['/usr/lib/qt6/bin/qsb','--glsl','100 es,120,150',
                    '-o',str(shader)+'.qsb',str(shader)],check=True)
squash=Path('/usr/share/kwin/effects/squash/contents/code/main.js').read_text()
hook='window.minimizedChanged.connect(() => {'
if squash.count(hook)!=1 or squash.count('squashEffect.init();')!=1:
    raise SystemExit("Unsupported KDE Squash version. Keep the original effect.")
code=squash.replace(hook,hook+'''
            try {
                if (fly(window)) return;
            } catch (err) {
                console.warn("Stage Shelf transition unavailable", String(err));
            }''')
code=code.replace('squashEffect.init();',(root/'motion/stage-motion.js').read_text()+'\nsquashEffect.init();')
(root/'motion/contents/code/main.js').write_text(code)
output=root/'packages'
output.mkdir(exist_ok=True)
for folder,stem in [('stage','Stage-Shelf.kwinscript'),('motion','Stage-Shelf-Motion.kwineffect')]:
    base=root/folder
    with ZipFile(output/stem,'w',ZIP_DEFLATED) as z:
        for path in sorted([base/'metadata.json', *(base/'contents').rglob('*')]):
            if path.is_file() and path.suffix in ('.json','.qml','.js','.qsb'):
                z.write(path,path.relative_to(base))
