# Draws every icon size. Original artwork: three cards in a row over a Control Center grid.
# pip install cairocffi && python3 docs/make_icon.py
import cairocffi as c, math, os
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
def rr(x, a, b, w, h, r):
    x.new_sub_path()
    for cx, cy, s in ((a+w-r,b+r,-.5),(a+w-r,b+h-r,0),(a+r,b+h-r,.5),(a+r,b+r,1)): x.arc(cx, cy, r, s*math.pi, (s+.5)*math.pi)
    x.close_path()
def draw(path, px, rounded=True):
    s = c.ImageSurface(c.FORMAT_ARGB32, px, px); x = c.Context(s); x.scale(px/100, px/100)
    if rounded: rr(x, 0, 0, 100, 100, 22.5); x.clip()
    g = c.LinearGradient(0, 0, 0, 100); g.add_color_stop_rgb(0, 166/255, 112/255, 249/255); g.add_color_stop_rgb(1, 96/255, 42/255, 200/255)
    x.set_source(g); x.paint()
    # cards: tall like a phone screen, close to the top, the middle one in blue. Only purple, white and blue
    blue = (107/255, 200/255, 1)
    for a in (-9, 75):
        rr(x, a, 13, 34, 52, 5); x.set_source_rgb(1, 1, 1); x.fill()
    rr(x, 32, 9, 36, 60, 6); x.set_source_rgb(*blue); x.fill()
    # control center tiles, one of them switched on
    w, gap = 9, 4.6; left = (100 - 4*w - 3*gap)/2
    for r in range(1 if px < 40 else 2):
        for k in range(4):
            on = (r, k) in ((0, 1), (1, 2))
            top = (78 if px < 40 else 74.5) + r*(w + 2.4)
            rr(x, left + k*(w+gap), top, w, w, 2.6)
            x.set_source_rgb(*(blue if on else (1, 1, 1))); x.fill()
    s.write_to_png(path)
for k in (1, 2, 3): draw(f'Prefs/Resources/icon{"" if k == 1 else f"@{k}x"}.png', 29*k)   # settings
draw('Prefs/Resources/package.png', 288)                                                    # package managers
draw('docs/icon.png', 512)                                                                  # GitHub
