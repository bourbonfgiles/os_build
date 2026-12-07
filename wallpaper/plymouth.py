# Sprites for the synthwave Plymouth theme, in the wallpaper's colours. Needs Pillow:
#   python3 wallpaper/plymouth.py system_files/usr/share/plymouth/themes/synthwave
import sys

from PIL import Image, ImageDraw, ImageFilter

out = sys.argv[1]
BG_DIM, RED, ORANGE = (0x16, 0x16, 0x1D), (0xE4, 0x68, 0x76), (0xFF, 0xA0, 0x66)
YELLOW, PURPLE, MUTED = (0xE6, 0xC3, 0x84), (0x95, 0x7F, 0xB8), (0x54, 0x54, 0x6D)
S = 4  # supersample


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def save(img, name, size):
    img.resize(size, Image.LANCZOS).save(f'{out}/{name}')


def glow(img, radius):
    """img with a blurred copy of itself underneath."""
    halo = img.filter(ImageFilter.GaussianBlur(radius))
    return Image.alpha_composite(halo, img)


# Password box: dark glass with a red-to-purple neon edge.
w, h, r, pad = 620, 132, 18, 24
box = Image.new('RGBA', ((w + 2 * pad) * S, (h + 2 * pad) * S))
edge = Image.new('RGBA', box.size)
for x in range(box.width):  # the edge's gradient, masked to the outline below
    ImageDraw.Draw(edge).line([(x, 0), (x, box.height)], fill=lerp(RED, PURPLE, x / box.width) + (255,))
rect = [pad * S, pad * S, (pad + w) * S, (pad + h) * S]
outline = Image.new('L', box.size)
ImageDraw.Draw(outline).rounded_rectangle(rect, r * S, outline=255, width=2 * S)
neon = Image.new('RGBA', box.size)
neon.paste(edge, mask=outline)
ImageDraw.Draw(box).rounded_rectangle(rect, r * S, fill=BG_DIM + (225,))
box = Image.alpha_composite(box, glow(neon, 10 * S))
save(box, 'box.png', (w + 2 * pad, h + 2 * pad))

# Password bullet: a glowing orange dot.
d = 40
dot = Image.new('RGBA', (d * S, d * S))
ImageDraw.Draw(dot).ellipse([14 * S, 14 * S, 26 * S, 26 * S], fill=ORANGE + (255,))
save(glow(dot, 4 * S), 'bullet.png', (d, d))

# The streak that sweeps the horizon: bright in the middle, fading out.
sw, sh = 900, 24
streak = Image.new('RGBA', (sw * S, sh * S))
for x in range(streak.width):
    t = x / streak.width
    a = round(255 * (1 - abs(2 * t - 1)) ** 2)
    ImageDraw.Draw(streak).line([(x, 9 * S), (x, 15 * S)], fill=lerp(RED, YELLOW, t) + (a,))
    ImageDraw.Draw(streak).line([(x, 11 * S), (x, 13 * S)], fill=lerp(YELLOW, (255, 255, 255), 0.5) + (a,))
save(glow(glow(streak, 6 * S), 3 * S), 'streak.png', (sw, sh))

# Progress: a muted track and its sun-coloured fill (scaled to the progress).
pw, ph = 640, 4
track = Image.new('RGBA', (pw, ph), MUTED + (160,))
track.save(f'{out}/track.png')
fill = Image.new('RGBA', (pw, ph))
for x in range(pw):
    ImageDraw.Draw(fill).line([(x, 0), (x, ph)], fill=lerp(RED, YELLOW, x / pw) + (255,))
fill.save(f'{out}/progress.png')
print(out)
