import io, os, sys, resvg_py, shutil
from PIL import Image
L='C:/Users/Aleman/AppData/Local/Temp/claude/s/617843735934/scratchpad/re/base/assets/flutter_assets/assets'
R=sys.argv[1]  # repo chessmind dir
def render(path, scale):
    b=resvg_py.svg_to_bytes(svg_path=path, zoom=scale)
    return Image.open(io.BytesIO(bytes(b))).convert('RGBA')
def out(im, rel):
    p=os.path.join(R, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p, lossless=True, method=6)
ranks=['starter','beginner','novice','apprentice','graduate','adept','expert','master','grandmaster','legend']
for r in ranks:
    if r=='starter':
        im=render(f'{L}/icons/achievements/starter.svg',4); out(im,'assets/icons/achievements/starter_active.webp'); 
        g=im.convert('LA').convert('RGBA'); a=im.getchannel('A'); g.putalpha(a.point(lambda v:int(v*0.55))); out(g,'assets/icons/achievements/starter_inactive.webp')
        continue
    for st in ['active','inactive']:
        out(render(f'{L}/icons/achievements/{r}_{st}.svg',4), f'assets/icons/achievements/{r}_{st}.webp')
for n,sc in [('medal_gold',2),('medal_silver',2),('medal_bronze',2),('trophy_gold',2),('trophy_silver',2),('trophy_bronze',2),('flame_new',3),('star_active',3),('star_inactive',3),('rating_wreath',2),('post_won',2),('post_marathon',2),('post_sprinter',2),('post_giant_slayer',2),('lesson_finish',3)]:
    im=render(f'{L}/icons/{n}.svg',sc); out(im, f'assets/icons/badges/{n}.webp'); print(n, im.size)
# player card textures
os.makedirs(f'{R}/assets/branding/player_card', exist_ok=True)
for n in ['bands_gold','bands_silver','bands_rainbow','petals']:
    shutil.copy(f'{L}/player_card/{n}.webp', f'{R}/assets/branding/player_card/{n}.webp')
Image.open(f'{L}/player_card/clouds.webp').save(f'{R}/assets/branding/player_card/clouds.webp', quality=70, method=6)
print('ok')
