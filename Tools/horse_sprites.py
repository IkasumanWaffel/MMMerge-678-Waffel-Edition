"""Horse monster sprites (28.11.26): renders Tools/horse_model.py in every animation (ANIMATIONS) and
view, three coats (a chestnut, b draught, c appaloosa), into waffel.sprites.lod, with a palette per
coat made from its own frames (pal2106-2108 in waffel.bitmaps.lod), and writes the SFT rows.

Sprites: hrs<coat><group><frame><view>, e.g. hrsawc2 (chestnut, walk, third frame, side view); SFT
groups zhrs<coat><group> (MonList); the picture is 256 x 256, the ground on its bottom row and the
horse's middle in its middle, at PPU pixels per game unit (SFT scale 65536 / PPU).
usage: horse_sprites.py waffel.sprites.lod waffel.bitmaps.lod outdir [preview.png]
"""
import math, os, sys
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from thrown_weapons import lod_entries, lod_write, sprite
from thrown_models import render
from horse_model import build, ANIMATIONS

PPU = 0.75
FRAME = (-128, 128, 0, 256)
PITCH = math.radians(4)
PALETTES = {'a': 2106, 'b': 2107, 'c': 2108}
LETTERS = 'abcdefghijklmnop'

def render_coat(coat):
    shots = {}
    for g, (poses, _) in ANIMATIONS.items():
        for fi, pose in enumerate(poses):
            m, sh = build(coat, pose)
            for v in range(5):
                rgb, mask = render(m, math.radians(45 * v), 0.0, PPU, 0.0, PITCH, smooth=True, shader=sh, frame=FRAME)
                shots[(g, fi, v)] = (rgb.astype(np.uint8), mask)
    return shots

def make_palette(shots):
    px = np.concatenate([rgb[mask] for rgb, mask in shots.values()])
    rng = np.random.default_rng(1)
    if len(px) > 400000:
        px = px[rng.choice(len(px), 400000, replace=False)]
    side = int(math.ceil(math.sqrt(len(px))))
    buf = np.zeros((side * side, 3), np.uint8); buf[:len(px)] = px; buf[len(px):] = px[0]
    q = Image.fromarray(buf.reshape(side, side, 3)).quantize(255, method=Image.Quantize.MEDIANCUT)
    pal = q.getpalette()[:255 * 3]
    return [0, 252, 252] + pal + [0] * (768 - 3 - len(pal))      # index 0: transparent

def index_frame(rgb, mask, palette):
    p = np.array(palette, float).reshape(256, 3)[1:]
    flat = rgb.reshape(-1, 3).astype(float)
    out = np.zeros(len(flat), np.int64)
    sel = mask.reshape(-1)
    d = flat[sel]
    best = np.zeros(len(d), np.int64)
    for i in range(0, len(d), 20000):
        chunk = d[i:i + 20000]
        best[i:i + 20000] = ((chunk[:, None, :] - p[None, :, :]) ** 2).sum(-1).argmin(1) + 1
    out[sel] = best
    return [list(map(int, r)) for r in out.reshape(mask.shape)]

def main(sprites_lod, bitmaps_lod, outdir, preview=None):
    sb = open(sprites_lod, 'rb').read(); sprites = lod_entries(sb)
    bb = open(bitmaps_lod, 'rb').read(); bitmaps = lod_entries(bb)
    for k in [k for k in sprites if k.startswith('hrs')]:
        del sprites[k]
    sft = []; prev = []
    for coat, palid in PALETTES.items():
        shots = render_coat(coat)
        pal = make_palette(shots)
        bitmaps['pal%d' % palid] = ('pal%d' % palid).encode().ljust(48, b'\0') + bytes(pal)
        for (g, fi, v), (rgb, mask) in shots.items():
            name = 'hrs%s%s%s%d' % (coat, g, LETTERS[fi], v)
            sprites[name] = sprite(name, index_frame(rgb, mask, pal), palid)
            if preview and v == 2 or (preview and g == 's'):
                prev.append((coat, g, fi, v, rgb, mask))
        for g, (poses, t) in ANIMATIONS.items():
            for fi in range(len(poses)):
                sft.append(['zhrs%s%s' % (coat, g) if fi == 0 else '', 'hrs%s%s%s' % (coat, g, LETTERS[fi]),
                            str(round(65536 / PPU)), '-', 'x' if fi == 0 else '-', '-', '-', '-', '-', '-', '-',
                            '-', '-', '-', 'x', 'x', 'x', '-', '-', '-', '0', str(palid), str(t)])
        print('coat', coat, 'done', file=sys.stderr)
    os.makedirs(outdir, exist_ok=True)
    lod_write(os.path.join(outdir, 'waffel.sprites.lod'), sb, sprites)
    lod_write(os.path.join(outdir, 'waffel.bitmaps.lod'), bb, bitmaps)
    if preview:
        tiles = []
        for coat, g, fi, v, rgb, mask in prev:
            a = np.zeros(rgb.shape, np.uint8) + np.array([255, 0, 255], np.uint8); a[mask] = rgb[mask]
            tiles.append(Image.fromarray(a).resize((128, 128)))
        cols = 12; rows = (len(tiles) + cols - 1) // cols
        out = Image.new('RGB', (cols * 130, rows * 130), (255, 255, 255))
        for i, t in enumerate(tiles):
            out.paste(t, ((i % cols) * 130, (i // cols) * 130))
        out.save(preview)
    return sft

if __name__ == '__main__':
    for row in main(*sys.argv[1:5]):
        print('\t'.join(row))
