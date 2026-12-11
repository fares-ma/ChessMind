import io, os, sys, resvg_py
from PIL import Image
A='C:/Users/Aleman/AppData/Local/Temp/claude/s/617843735934/scratchpad/re/base/assets/flutter_assets/assets/pieces'
OUT=sys.argv[1]
names={'K':'king','Q':'queen','N':'knight','B':'bishop','R':'rook','P':'pawn'}
def render(path, size):
    b=resvg_py.svg_to_bytes(svg_path=path, width=size, height=size)
    return Image.open(io.BytesIO(bytes(b))).convert('RGBA')
def save(im, d, fn):
    os.makedirs(d, exist_ok=True); im.save(os.path.join(d, fn), optimize=True)
for c,cn in (('w','white'),('b','black')):
    for k,n in names.items():
        fn=f'{c}{k}.png'
        # bubblegum (SVG -> PNG)
        save(render(f'{A}/bubblegum/{cn}_{n}.svg',128), f'{OUT}/bubblegum', fn)
        save(render(f'{A}/bubblegum/{cn}_{n}.svg',256), f'{OUT}/bubblegum/2.0x', fn)
        # wood3d (PNG 272 -> tight square crop so pieces fill a board square)
        im=Image.open(f'{A}/wood3d/{cn}_{n}.png').convert('RGBA').crop((21,22,251,252))
        save(im.resize((128,128), Image.LANCZOS), f'{OUT}/wood3d', fn)
        save(im.resize((256,256), Image.LANCZOS), f'{OUT}/wood3d/2.0x', fn)
print('done')
