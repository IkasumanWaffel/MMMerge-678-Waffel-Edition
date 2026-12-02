"""Town horse sprites from the Blender renders (02.12.26): R:\\Horse model\\05_monster.py renders the CC0
"Horse Rigged All Gaits" model in the town horse's 25 poses (stand, walk 8, graze 4, rear 4, flinch 2,
fall 5, dead) x 5 views, 256 x 256 RGBA, one .npz per coat; this packs them into waffel.sprites.lod
(hrs<coat><group><frame><view>, as Tools/horse_sprites.py did for the older model) with a palette per
coat (pal2106-2111 in waffel.bitmaps.lod) and prints the SFT rows.

usage: horse_sprites_blender.py npzdir waffel.sprites.lod waffel.bitmaps.lod outdir [preview.png]
"""
import os, sys
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from thrown_weapons import lod_entries, lod_write, sprite

# coat letter: (render name, palette); a-c keep the old coats' places (chestnut, draught, appaloosa)
COATS = {'a': ('chestnut', 2106), 'b': ('shire', 2107), 'c': ('leopard', 2108),
         'd': ('palomino', 2109), 'e': ('blanket', 2110), 'f': ('buckskin', 2111)}
GROUPS = [('s', 1, 2), ('w', 8, 2), ('f', 4, 6), ('a', 4, 3), ('n', 2, 3), ('d', 5, 3), ('x', 1, 2)]
SCALE = 87381                 # 65536 / 0.75 px per game unit, as before
LETTERS = 'abcdefgh'

def palette(frames):
    px = np.concatenate([f[..., :3][f[..., 3] >= 128] for f in frames])
    rng = np.random.default_rng(1)
    if len(px) > 400000:
        px = px[rng.choice(len(px), 400000, replace=False)]
    side = int(np.ceil(np.sqrt(len(px))))
    buf = np.zeros((side * side, 3), np.uint8); buf[:len(px)] = px; buf[len(px):] = px[0]
    q = Image.fromarray(buf.reshape(side, side, 3)).quantize(255, method=Image.Quantize.MEDIANCUT)
    pal = q.getpalette()[:255 * 3]
    return [0, 252, 252] + pal + [0] * (768 - 3 - len(pal))      # index 0: transparent

def index(frame, pal):
    p = np.array(pal, np.float32).reshape(256, 3)[1:]
    sel = frame[..., 3] >= 128
    out = np.zeros(frame.shape[:2], np.uint8)
    d = frame[..., :3][sel].astype(np.float32)
    best = np.empty(len(d), np.int64)
    pp = (p * p).sum(1)
    for i in range(0, len(d), 32768):
        c = d[i:i + 32768]
        best[i:i + 32768] = (pp[None, :] - 2 * c @ p.T).argmin(1) + 1
    out[sel] = best
    return out

def main(npzdir, sprites_lod, bitmaps_lod, outdir, preview=None):
    sb = open(sprites_lod, 'rb').read(); sprites = lod_entries(sb)
    bb = open(bitmaps_lod, 'rb').read(); bitmaps = lod_entries(bb)
    for k in [k for k in sprites if k.startswith('hrs')]:
        del sprites[k]
    sft = []; prev = []
    for coat, (render, palid) in COATS.items():
        z = np.load(os.path.join(npzdir, render + '.npz'))
        names = [str(n) for n in z['names']]; frames = z['frames']
        pal = palette(frames)
        bitmaps['pal%d' % palid] = ('pal%d' % palid).encode().ljust(48, b'\0') + bytes(pal)
        for n, f in zip(names, frames):
            img = index(f, pal)
            sprites['hrs' + coat + n] = sprite('hrs' + coat + n, img, palid)
            if preview and n[2] == '2':
                rgb = np.array(pal, np.uint8).reshape(256, 3)[img]; rgb[img == 0] = (255, 0, 255)
                prev.append(Image.fromarray(rgb).resize((128, 128)))
        for g, count, t in GROUPS:
            for fi in range(count):
                sft.append(['zhrs%s%s' % (coat, g) if fi == 0 else '', 'hrs%s%s%s' % (coat, g, LETTERS[fi]),
                            str(SCALE), '-', 'x' if fi == 0 else '-', '-', '-', '-', '-', '-', '-',
                            '-', '-', '-', 'x', 'x', 'x', '-', '-', '-', '0', str(palid), str(t)])
        print('coat', coat, render, len(names), file=sys.stderr)
    os.makedirs(outdir, exist_ok=True)
    lod_write(os.path.join(outdir, 'waffel.sprites.lod'), sb, sprites)
    lod_write(os.path.join(outdir, 'waffel.bitmaps.lod'), bb, bitmaps)
    if preview:
        cols = 25; rows = (len(prev) + cols - 1) // cols
        out = Image.new('RGB', (cols * 128, rows * 128), (255, 255, 255))
        for i, t in enumerate(prev):
            out.paste(t, ((i % cols) * 128, (i // cols) * 128))
        out.save(preview)
    return sft

if __name__ == '__main__':
    for row in main(*sys.argv[1:6]):
        print('\t'.join(row))
