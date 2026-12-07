# Synthwave wallpaper in Kanagawa Wave colours: a striped sun setting behind two
# mountain ranges, over a glowing perspective grid. Needs Pillow and NumPy:
#   python3 wallpaper/synthwave.py system_files/usr/share/backgrounds/os_build/synthwave.png 5120 1440 \
#     system_files/usr/share/backgrounds/os_build/synthwave
# The optional last argument, a folder, also gets the animated wallpaper's
# layers: back.png, the scene without the sun's disc, stars, grid, horizon line
# or vignette (synthwave.frag draws those), and aux.png: mountain cover (R) and
# the far (G) and near (B) rims' glow.
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

out, W, H = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
layers = sys.argv[4] if len(sys.argv) > 4 else None
S = 2  # supersample, for smooth edges
w, h = W * S, H * S
rng = random.Random(7)


def rgb(x):
    return np.array([(x >> 16) & 255, (x >> 8) & 255, x & 255], dtype=np.float32)


BG, BG_DIM = rgb(0x1F1F28), rgb(0x16161D)
YELLOW, ORANGE, RED = rgb(0xE6C384), rgb(0xFFA066), rgb(0xE46876)
PURPLE, BLUE, FG = rgb(0x957FB8), rgb(0x7E9CD8), rgb(0xDCD7BA)
HZ = int(h * 0.6)  # horizon
cx = w // 2


def lerp(a, b, t):
    return a + (b - a) * t


def add_glow(img, layer, radius, strength):
    """Adds a blurred copy of layer (RGB, black elsewhere) to img."""
    g = np.asarray(layer.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32)
    return img + g * strength


# Sky: dim at the top, warming to purple at the horizon.
y = np.linspace(0, 1, HZ, dtype=np.float32)[:, None]
sky = lerp(BG_DIM, lerp(BG, PURPLE * 0.55, 1), y ** 2.2)
img = np.zeros((h, w, 3), np.float32)
img[:HZ] = sky[:, None, :]
back = img.copy()

# Stars, sparser and dimmer towards the horizon.
stars = Image.new('RGB', (w, h))
d = ImageDraw.Draw(stars)
for _ in range(int(W * H / 2600)):
    sx, sy = rng.uniform(0, w), rng.uniform(0, HZ * 0.85) ** 1.15 / (HZ * 0.85) ** 0.15
    r = rng.choice([1, 1, 1.5, 2]) * S
    c = tuple(int(v) for v in lerp(FG, BLUE, rng.random()) * lerp(1, 0.3, sy / HZ) * rng.uniform(0.4, 1))
    d.ellipse([sx - r, sy - r, sx + r, sy + r], fill=c)
img[:HZ] += np.asarray(stars, np.float32)[:HZ]

# Sun: yellow to orange to red, with gaps that widen and drift downward.
R = int(h * 0.3)
sy0 = HZ - int(R * 0.3)
yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
dist = np.sqrt((xx - cx) ** 2 + (yy - sy0) ** 2)
f = np.clip((yy - (sy0 - R)) / (2 * R), 0, 1)
fv = np.clip((yy - (sy0 - R)) / (HZ - (sy0 - R)), 0, 1)  # 0 top, 1 at the horizon
sun_col = np.where(fv[..., None] < 0.5, lerp(YELLOW, ORANGE, (fv / 0.5)[..., None]),
                   lerp(ORANGE, RED, ((fv - 0.5) / 0.5)[..., None]))
band = R * 0.085
phase = ((yy - (sy0 - R * 0.05)) % band) / band
gap_w = np.clip((f - 0.36) * 2.0, 0, 0.6)
inside = (dist < R) & ~((f > 0.36) & (phase < gap_w)) & (yy < HZ)
sun_layer = np.zeros((h, w, 3), np.float32)
sun_layer[inside] = sun_col[inside]
del dist, phase, gap_w, sun_col
halo = Image.fromarray(np.clip(sun_layer * 0.9, 0, 255).astype(np.uint8))
for b in (R * 0.35, 0.55), (R * 0.9, 0.35):
    img, back = add_glow(img, halo, *b), add_glow(back, halo, *b)
img[inside] = sun_layer[inside]
del sun_layer, inside


# Mountains: overlapping peaks with jagged slopes, low in the middle so the sun
# shows, taller towards the edges; the far range lighter, the near one darker.
def ridge(n, peak_h, count, seed, centre_dip=0.12):
    r = random.Random(seed)
    hts = np.zeros(n + 1, np.float32)
    xs = np.arange(n + 1, dtype=np.float32) / n
    for _ in range(count):
        px, ph = r.random(), r.uniform(0.35, 1)
        slope = r.uniform(2.2, 4.5)
        hts = np.maximum(hts, ph - np.abs(xs - px) * slope * (1 + r.uniform(-0.3, 0.3)))
    # Jagged detail: small random steps added along the slopes.
    jag = np.cumsum(np.array([r.uniform(-1, 1) for _ in range(n + 1)], np.float32))
    jag = (jag - np.convolve(jag, np.ones(25) / 25, mode='same')) * 0.012
    env = centre_dip + (1 - centre_dip) * np.abs(xs - 0.5) ** 1.1 * 2 ** 1.1
    return list(np.clip(hts + jag, 0, None) * env * peak_h)


def mountains(imgs, heights, fill, rim, rim_glow):
    """Returns each image with the range over it, its cover and its rim's glow (0-1)."""
    n = len(heights) - 1
    poly = [(i * w / n, HZ - heights[i]) for i in range(n + 1)]
    mask = Image.new('L', (w, h))
    ImageDraw.Draw(mask).polygon(poly + [(w, HZ), (0, HZ)], fill=255)
    m = np.asarray(mask, np.float32)[..., None] / 255
    # Shade from the rim down so the range reads as a solid shape.
    top = HZ - max(heights)
    shade = lerp(fill * 1.3, fill * 0.75, np.clip((yy[..., None] - top) / (HZ - top), 0, 1))
    line = Image.new('L', (w, h))
    ImageDraw.Draw(line).line(poly, fill=255, width=2 * S)
    lm = np.asarray(line, np.float32)[..., None] / 255
    glow = np.asarray(line.filter(ImageFilter.GaussianBlur(6 * S)), np.float32)[..., None] / 255 * rim_glow
    out = []
    for im in imgs:
        im = im * (1 - m) + shade * m + glow * rim
        out.append(np.maximum(im, lm * rim * 0.9))
    return out, m[..., 0], np.maximum(glow, lm * 0.9)[..., 0]


(img, back), m1, g1 = mountains((img, back), ridge(1200, h * 0.32, 40, 3), lerp(BG, PURPLE, 0.3), PURPLE, 1.2)
(img, back), m2, g2 = mountains((img, back), ridge(1200, h * 0.14, 30, 11, 0.02), BG_DIM * 1.05, BLUE, 1.0)
aux = np.stack([np.maximum(m1, m2), g1, g2], -1)
del m1, m2, g1, g2

# Ground and grid: rows close in towards the horizon; columns fan out from the
# vanishing point. Both brighten and turn from purple to blue as they near.
gy = np.linspace(0, 1, h - HZ, dtype=np.float32)[:, None]
img[HZ:] = back[HZ:] = lerp(BG_DIM * 0.9, BG, gy)[:, None, :]
grid = Image.new('RGB', (w, h))
d = ImageDraw.Draw(grid)
cam = 1.0
for k in range(1, 60):
    z = k * 0.55
    t = cam / (z + cam * 0.35)  # 0 at the horizon, ~1 near
    yk = HZ + (h - HZ) * t * 0.98
    if yk >= h:
        continue
    c = lerp(PURPLE, BLUE, min(1, t)) * lerp(0.25, 1, min(1, t * 1.6))
    d.line([(0, yk), (w, yk)], fill=tuple(int(v) for v in c), width=max(1, int(S * (1 + 2 * t))))
for i in range(-40, 41):
    xb = cx + i * w * 0.07  # where the column meets the bottom edge
    c = lerp(PURPLE, BLUE, 0.4) * 0.85
    d.line([(cx + i * w * 0.0025, HZ), (xb, h)], fill=tuple(int(v) for v in c), width=2 * S)
g = np.asarray(grid, np.float32)
fade = np.clip((yy[..., None] - HZ) / ((h - HZ) * 0.35), 0, 1) ** 1.2
g = g * fade
gimg = Image.fromarray(np.clip(g, 0, 255).astype(np.uint8))
img = add_glow(img, gimg, 5 * S, 1.3)
img = np.maximum(img, g)
# Horizon line and the sun's reflection on the ground.
hl = Image.new('RGB', (w, h))
ImageDraw.Draw(hl).line([(0, HZ), (w, HZ)], fill=tuple(int(v) for v in lerp(RED, PURPLE, 0.4)), width=2 * S)
img = add_glow(img, hl, 10 * S, 1.2)
img = np.maximum(img, np.asarray(hl, np.float32))
refl = np.exp(-((xx - cx) / (R * 1.1)) ** 2) * np.exp(-np.clip(yy - HZ, 0, None) / (R * 0.5))
img[HZ:] += (refl[HZ:, :, None] * ORANGE * 0.18)
back[HZ:] += (refl[HZ:, :, None] * ORANGE * 0.18)

# Vignette, then back to the target size.
v = 1 - 0.35 * (((xx - cx) / (w / 2)) ** 2) * 0.5 - 0.25 * ((yy - h / 2) / (h / 2)) ** 2
img *= v[..., None]


def save(a, path):
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).resize((W, H), Image.LANCZOS).save(path)
    print(path)


save(img, out)
if layers:
    os.makedirs(layers, exist_ok=True)
    save(back, os.path.join(layers, 'back.png'))
    save(aux * 255, os.path.join(layers, 'aux.png'))
