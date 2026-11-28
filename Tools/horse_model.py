"""A horse for the towns (28.11.26): a jointed 3D model rendered into monster sprites, like the thrown
weapons (Tools/thrown_models.py, whose renderer it uses).

Model space: x forward (the head), y up, z to the horse's left; the ground is y = 0; 1 unit is a game
unit (a man is about 180 tall; the horse is about 160 at the withers).

The trunk is one lofted body (TRUNK stations along its length, with the shoulder and hip muscles as
swellings of the sides); neck, head (with a jaw and cheek), tail and the legs are tapered capsules,
with knee / hock and fetlock joints as small swellings. Each leg has three joints posed by angles, so
walking, rearing and falling are poses of the same model. The model is built twice, in the pose and at
rest: the rest positions are each point's texture place, so the coat (painted per pixel by COATS)
stays on the body whatever the pose. Coats after the reference pictures: a chestnut with a blaze and
two socks, a dark draught horse with a blaze and white feathering, an appaloosa (dark forehand, white
spotted hindquarters).
"""
import math, os, sys
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from thrown_models import Mesh

# ---------------------------------------------------------------- geometry recorder

class Geo:
    """Collects triangles as (p0, p1, p2, part); built twice (pose, rest) with the same topology."""
    def __init__(self):
        self.t = []
    def tri(self, a, b, c, part):
        self.t.append((np.asarray(a, float), np.asarray(b, float), np.asarray(c, float), part))
    def quad(self, a, b, c, d, part):
        self.tri(a, b, c, part); self.tri(a, c, d, part)

def frame_from(axis):
    a = np.asarray(axis, float); a = a / np.linalg.norm(a)
    up = np.array([0, 0, 1.0]) if abs(a[2]) < 0.9 else np.array([0, 1.0, 0])
    u = np.cross(a, up); u /= np.linalg.norm(u)
    v = np.cross(a, u)
    return a, u, v

def limb(g, p0, p1, r0, r1, part, n=12, k=9, flat=1.0, cap=0.35):
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    a, u, v = frame_from(p1 - p0)
    rings = []
    for i in range(k + 1):
        t = i / k
        r = (r0 + (r1 - r0) * t) * max(0.05, math.sin(math.pi * (0.04 + 0.92 * t))) ** cap
        c = p0 + (p1 - p0) * t
        ring = []
        for j in range(n):
            ang = 2 * math.pi * j / n
            d = u * math.cos(ang) * r + v * math.sin(ang) * r
            d[2] *= flat
            ring.append(c + d)
        rings.append(ring)
    for i in range(k):
        for j in range(n):
            g.quad(rings[i][j], rings[i + 1][j], rings[i + 1][(j + 1) % n], rings[i][(j + 1) % n], part)
    for ring, ctr in ((rings[0], p0), (rings[-1], p1)):
        for j in range(n):
            g.tri(ctr, ring[j], ring[(j + 1) % n], part)

def ellipsoid(g, c, rx, ry, rz, part, n=10, k=6):
    c = np.asarray(c, float); pts = []
    for i in range(k + 1):
        th = math.pi * i / k
        pts.append([c + (rx * math.cos(th), ry * math.sin(th) * math.cos(2 * math.pi * j / n),
                         rz * math.sin(th) * math.sin(2 * math.pi * j / n)) for j in range(n)])
    for i in range(k):
        for j in range(n):
            g.quad(pts[i][j], pts[i + 1][j], pts[i + 1][(j + 1) % n], pts[i][(j + 1) % n], part)

def cone(g, base, tip, r, part, n=8, flat=1.0):
    base, tip = np.asarray(base, float), np.asarray(tip, float)
    a, u, v = frame_from(tip - base)
    ring = []
    for j in range(n):
        d = u * math.cos(2 * math.pi * j / n) * r + v * math.sin(2 * math.pi * j / n) * r * flat
        ring.append(base + d)
    for j in range(n):
        g.tri(tip, ring[j], ring[(j + 1) % n], part)
        g.tri(base, ring[(j + 1) % n], ring[j], part)

def ribbon(g, pts, offs, part):
    for i in range(len(pts) - 1):
        a, b = np.asarray(pts[i], float), np.asarray(pts[i + 1], float)
        g.quad(a, b, b + offs[i + 1], a + offs[i], part)

# trunk stations: x, centre height, radius up, radius down, half width
TRUNK = [(-92, 128, 9, 11, 8), (-89, 131, 22, 26, 20), (-83, 134, 29, 35, 27), (-72, 137, 31, 39, 31),
         (-56, 137, 29, 40, 32), (-38, 134, 24, 39, 32), (-16, 132, 23, 43, 33), (8, 132, 24, 46, 33),
         (28, 135, 27, 48, 31), (46, 138, 30, 47, 28), (61, 140, 27, 43, 25), (72, 141, 20, 35, 20),
         (80, 142, 11, 22, 13), (85, 143, 3, 7, 4)]
# the shoulder (front) and the hip (back) stand out from the sides: (x, y, rx, ry, extra width)
MUSCLES = [(48, 120, 20, 26, 3.5), (-60, 124, 26, 30, 4.5)]

def trunk(g, xf, heavy, n=32, k=46):
    st = np.array(TRUNK, float)
    xs = np.linspace(st[0, 0], st[-1, 0], k)
    prof = np.stack([np.interp(xs, st[:, 0], st[:, i]) for i in range(5)], 1)
    rings = []
    for x, cy, ru, rd, rz in prof:
        ring = []
        for j in range(n):
            ang = 2 * math.pi * j / n
            s, c = math.sin(ang), math.cos(ang)
            y = cy + (ru if s > 0 else rd) * heavy * s
            w = rz * heavy
            for mx, my, mrx, mry, mw in MUSCLES:
                q = ((x - mx) / mrx) ** 2 + ((y - my) / mry) ** 2
                if q < 1: w += mw * heavy * (1 - q) ** 2
            ring.append(xf((x, y, w * c)))
        rings.append(ring)
    for i in range(k - 1):
        for j in range(n):
            g.quad(rings[i][j], rings[i + 1][j], rings[i + 1][(j + 1) % n], rings[i][(j + 1) % n], 'body')
    for ring in (rings[0], rings[-1]):
        ctr = np.mean(ring, axis=0)
        for j in range(n):
            g.tri(ctr, ring[j], ring[(j + 1) % n], 'body')

# ---------------------------------------------------------------- the horse

FRONT_X, HIND_X, LEG_Z = 50, -58, 15
FRONT = (46, 38, 22)          # forearm, cannon, pastern (elbow to the ground)
HIND = (46, 40, 21)           # gaskin, cannon, pastern (stifle to the ground)
HIP_Y, STIFLE = 132, np.array((18.0, -40.0))     # the stifle lies forward and below the hip

def leg_points(top, lengths, angles):
    """angles: absolute, from straight down (+ forward)"""
    pts = [np.asarray(top, float)]
    for L, a in zip(lengths, angles):
        pts.append(pts[-1] + (L * math.sin(a), -L * math.cos(a), 0))
    return pts

def leg_angles(name, theta, flex):
    """theta swings the whole leg (+ forward), flex folds it (0 straight .. 1 folded for a step):
    the foreleg's knee bends the cannon back, the hind hock bends it forward; the hoof flips back."""
    if name[1] == 'f':
        return (theta, theta - 1.05 * flex, theta + 0.1 - 1.4 * flex)
    return (theta - 0.6 - 0.25 * flex, theta + 0.07 + 0.45 * flex, theta + 0.34 - 0.5 * flex)

def geometry(pose, heavy=1.0, feathers=False):
    g = Geo()
    pitch = pose.get('body', 0.0); lift = pose.get('height', 0.0)
    piv = np.array(pose.get('pivot', (0, 120, 0)), float)

    def xf(p):
        p = np.asarray(p, float) - piv
        c, s = math.cos(pitch), math.sin(pitch)
        return np.array([p[0] * c - p[1] * s, p[0] * s + p[1] * c, p[2]]) + piv + (0, lift, 0)

    trunk(g, xf, heavy)
    # neck
    na, ha = pose.get('neck', 0.0), pose.get('head', 0.0)
    base = xf((68, 148, 0))
    a1 = math.radians(47) + na + pitch
    ndir = np.array([math.cos(a1), math.sin(a1), 0])
    nup = np.array([-ndir[1], ndir[0], 0])                  # towards the crest
    top = base + ndir * 70
    limb(g, base - ndir * 26 - nup * 10, top, 37 * heavy, 16 * heavy, 'neck', n=20, k=14, flat=0.52, cap=0.1)
    # head: skull to muzzle, with the round cheek (jaw) below and behind the eye
    a2 = math.radians(-52) + ha + na + pitch
    hd = np.array([math.cos(a2), math.sin(a2), 0])
    up = np.array([-hd[1], hd[0], 0])
    if up[1] < 0: up = -up                                  # towards the forehead
    muzzle = top + hd * 62
    limb(g, top - hd * 5 + up * 1, muzzle, 13.5, 9.5, 'head', n=16, k=12, flat=0.66, cap=0.3)
    ellipsoid(g, top + hd * 12 - up * 7, 13, 11, 9.5 * 0.9, 'head', n=14, k=8)
    limb(g, muzzle - hd * 12 - up * 1, muzzle + hd * 3, 9.8, 8.2, 'muzzle', n=14, k=6, flat=0.84, cap=0.55)
    for zs in (1, -1):
        ellipsoid(g, top + hd * 15 + up * 4 + (0, 0, zs * 8.0), 3.0, 3.0, 1.6, 'eye', n=10, k=5)
        ellipsoid(g, muzzle + hd * 1.5 + up * 3 + (0, 0, zs * 5.2), 2.0, 2.6, 1.2, 'nostril', n=8, k=4)
        ear = top - hd * 3 + up * 8 + (0, 0, zs * 5)
        cone(g, ear, ear + up * 12 - hd * 3 + (0, 0, zs * 1.8), 3.4, 'ear', n=8, flat=0.6)
    # mane: strands falling from the crest to both sides, and a forelock
    n0 = base - ndir * 26 - nup * 10                          # the neck limb's axis, n0 .. top
    for side, drop in ((1, 26), (-1, 20)):
        for s in range(4):
            crest, offs = [], []
            for t in np.linspace(0.3, 1.0, 12):
                axis = n0 + (top - n0) * t
                r = (37 + (16 - 37) * t) * heavy * max(0.05, math.sin(math.pi * (0.04 + 0.92 * t))) ** 0.1
                crest.append(axis + nup * (r - 3) + (0, 0, side * (s - 1.5) * 1.2))
                # the hair falls over the side of the neck: out to its width (0.52 of r), then down
                offs.append(-nup * drop * (0.6 + 0.4 * (1 - t)) + (0, 0, side * (r * 0.52 + 1.5 + 0.8 * s)))
            ribbon(g, crest, offs, 'mane')
    f0 = top + up * 8
    ribbon(g, [f0, f0 + hd * 14], [np.array((0, 0, 4.5)), np.array((0, 0, -4.5))], 'mane')
    # tail: a dock and a fall of hair
    ta, ts = pose.get('tail', 0.0), pose.get('tail_side', 0.0)
    t0 = xf((-88, 156, 0))
    t1 = t0 + np.array([-math.sin(math.radians(62) + ta), -math.cos(math.radians(62) + ta), ts * 0.3]) * 16
    t2 = t1 + np.array([-0.16 + 0.4 * math.sin(ta), -1, ts]) / 1.013 * 116
    limb(g, t0, t1, 6, 8, 'tail', n=8, k=5)
    limb(g, t1, t2, 7, 10, 'tail', n=12, k=12, flat=0.6, cap=0.5)
    # legs
    for name, x, z in (('lf', FRONT_X, LEG_Z), ('rf', FRONT_X, -LEG_Z), ('lh', HIND_X, LEG_Z), ('rh', HIND_X, -LEG_Z)):
        theta, flex = pose['legs'][name]
        part = 'leg_' + name
        if name[1] == 'f':
            top = xf((x, 102, z))
            pts = leg_points(top, FRONT, leg_angles(name, theta + pitch, flex))
            limb(g, top + (2, 30, 0), pts[1], 18 * heavy, 8.2 * heavy, part, n=14, k=10, cap=0.25)   # forearm
        else:
            hip = xf((x, HIP_Y, z))
            c, s_ = math.cos(theta + pitch), math.sin(theta + pitch)
            stifle = hip + (STIFLE[0] * c - STIFLE[1] * s_, STIFLE[0] * s_ + STIFLE[1] * c, 0)
            pts = leg_points(stifle, HIND, leg_angles(name, theta + pitch, flex))
            # the thigh: the hip's muscle mass down to the stifle and the back of the gaskin
            mid = stifle * 0.55 + pts[1] * 0.45
            limb(g, hip + (-8, 14, 0), mid + (-4, 0, 0), 32 * heavy, 14 * heavy, part, n=16, k=12, flat=0.72, cap=0.2)
            limb(g, stifle, pts[1], 14 * heavy, 7.5 * heavy, part, n=14, k=8, cap=0.3)               # gaskin
            ellipsoid(g, pts[1] + (-2.5, 1, 0), 5.5 * heavy, 7.5 * heavy, 5.0 * heavy, part, n=10, k=6)  # point of hock
        u1 = (pts[2] - pts[1]) / np.linalg.norm(pts[2] - pts[1])
        limb(g, pts[1] - u1 * 5, pts[2] + u1 * 3, 7.6 * heavy, 6.4 * heavy, part, n=12, k=7, cap=0.45)   # cannon
        limb(g, pts[2] - u1 * 3, pts[3] + (pts[2] - pts[3]) * 0.12, 7.0 * heavy, 6.4 * heavy, part, n=12, k=5, cap=0.45)
        d = pts[3] - pts[2]; d /= np.linalg.norm(d)
        limb(g, pts[3] - d * 5, pts[3] + d * 2.5, 7.4 * heavy, 8.6 * heavy, 'hoof', n=14, k=3, cap=0.12)
        if feathers:
            limb(g, pts[2] + (pts[1] - pts[2]) * 0.5, pts[3] + d * 1.2, 6.5 * heavy, 13 * heavy, 'feather',
                 n=16, k=7, cap=0.08)
    return g

# ---------------------------------------------------------------- coats (per pixel, at rest)

def _hash(c, seed):
    c = c.astype(np.int64)
    h = (c[:, 0] * 73856093) ^ (c[:, 1] * 19349663) ^ (c[:, 2] * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    return ((h ^ (h >> 16)) & 0xffff) / 65535.0

def spots(P, size, density, seed=1, rmin=0.18, rmax=0.42):
    cell = np.floor(P / size)
    hit = np.zeros(len(P), bool)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = cell + (dx, dy, dz)
                ok = _hash(c, seed) < density
                o = (c + np.stack([_hash(c, seed + 11), _hash(c, seed + 23), _hash(c, seed + 37)], 1)) * size
                r = size * (rmin + (rmax - rmin) * _hash(c, seed + 51))
                hit |= ok & (np.linalg.norm(P - o, axis=1) < r)
    return hit

def mix(mask, a, b):
    return np.where(mask[:, None], np.array(a, float), np.array(b, float))

REST = {'legs': {'lf': (0.0, 0.0), 'rf': (0.0, 0.0), 'lh': (0.0, 0.0), 'rh': (0.0, 0.0)}}
_a1 = math.radians(47); _a2 = math.radians(-52)
REST_HEAD_TOP = np.array((68, 148, 0)) + np.array([math.cos(_a1), math.sin(_a1), 0]) * 70
REST_HD = np.array([math.cos(_a2), math.sin(_a2), 0])
REST_UP = np.array([-REST_HD[1], REST_HD[0], 0]) * (1 if REST_HD[0] >= 0 else -1)

def blaze(P, width):
    d = P - REST_HEAD_TOP
    along = d @ REST_HD; upness = d @ REST_UP
    return (np.abs(P[:, 2]) < width * (0.7 + 0.5 * np.clip(1 - along / 50, 0, 1))) & (upness > -2) & (along > -4)

def shade_y(base, P, lo=0.9):
    return base * (lo + (1 - lo) * np.clip((P[:, 1] - 90) / 70, 0, 1))[:, None]

def coat_chestnut(P, part):
    n = len(P); base = shade_y(np.tile((176, 90, 46), (n, 1)).astype(float), P)
    if part == 'hoof': return np.tile((76, 64, 54), (n, 1))
    if part in ('mane', 'tail'): return np.tile((96, 50, 30), (n, 1))
    if part == 'eye': return np.tile((25, 18, 14), (n, 1))
    if part == 'nostril': return np.tile((60, 36, 30), (n, 1))
    if part == 'muzzle': return mix(blaze(P, 3.5), (214, 190, 176), np.tile((130, 78, 56), (n, 1)))
    if part == 'head': return mix(blaze(P, 4.5), (238, 232, 222), base)
    if part in ('leg_lf', 'leg_rh'): return mix(P[:, 1] < 24, (232, 226, 214), base * 0.9)
    if part.startswith('leg_'): return base * 0.9
    return base

def coat_draught(P, part):
    n = len(P); base = shade_y(np.tile((48, 36, 34), (n, 1)).astype(float), P, 0.85)
    if part == 'hoof': return np.tile((84, 74, 64), (n, 1))
    if part in ('mane', 'tail'): return np.tile((32, 25, 23), (n, 1))
    if part == 'eye': return np.tile((14, 10, 10), (n, 1))
    if part == 'nostril': return np.tile((90, 60, 56), (n, 1))
    if part == 'feather': return np.tile((236, 232, 226), (n, 1))
    if part == 'muzzle': return mix(blaze(P, 3.8), (196, 160, 150), np.tile((140, 104, 94), (n, 1)))
    if part == 'head': return mix(blaze(P, 5.2), (236, 232, 226), base)
    if part.startswith('leg_'): return mix(P[:, 1] < 34, (236, 232, 226), base)
    return base

def coat_appaloosa(P, part):
    n = len(P); dark = np.array((42, 33, 31), float); white = np.array((236, 232, 224), float)
    if part == 'hoof': return np.tile((206, 178, 140), (n, 1))
    if part in ('mane', 'tail'): return np.tile((30, 24, 22), (n, 1))
    if part == 'eye': return np.tile((14, 10, 10), (n, 1))
    if part == 'nostril': return np.tile((20, 16, 14), (n, 1))
    if part in ('head', 'muzzle', 'ear'): return np.tile(dark, (n, 1))
    x, y = P[:, 0], P[:, 1]
    if part.startswith('leg_'):
        w = np.full(n, 0.02) + (part[-1] == 'h') * np.clip((y - 80) / 30, 0, 0.8)
        w = w + (part in ('leg_lh', 'leg_rh')) * (y < 20) * 0.95                # white hind socks
    elif part == 'neck':
        w = np.full(n, 0.22)
    else:
        w = np.clip(0.5 + 0.5 * np.tanh((22 - x) / 9 + (y - 122) / 20), 0, 1)
    patch = _hash(np.floor(P / 2.2), 7) < w                                       # roaned blanket edge
    out = mix(patch, white, dark)
    dark_spots = spots(P, 9, 0.6, seed=3, rmin=0.16, rmax=0.34)
    flecks = spots(P, 7, 0.25, seed=5, rmin=0.1, rmax=0.2)
    out = np.where((patch & dark_spots)[:, None], dark, out)
    out = np.where((~patch & flecks)[:, None], white, out)
    return out

COATS = {'a': (coat_chestnut, 1.0, False), 'b': (coat_draught, 1.1, True), 'c': (coat_appaloosa, 1.0, False)}

def build(coat, pose):
    """The horse in a pose: 'roll' (radians, the whole horse turned over about its length (negative: onto
    the right side, the legs towards the left), for falling), then set on the ground (the lowest point at y = 0)."""
    shader, heavy, feathers = COATS[coat]
    g = geometry(pose, heavy, feathers)
    r = geometry(REST, heavy, feathers)
    pts = np.array([[a, b, c] for a, b, c, _ in g.t])
    roll = pose.get('roll', 0.0)
    if roll:
        cy = 70.0
        c, s_ = math.cos(roll), math.sin(roll)
        y, z = pts[..., 1] - cy, pts[..., 2]
        pts[..., 1], pts[..., 2] = y * c - z * s_ + cy, y * s_ + z * c
    pts[..., 1] -= pts[..., 1].min()
    m = Mesh()
    for (a, b, c), (_, _, _, part), (ra, rb, rc, _) in zip(pts, g.t, r.t):
        m.tri(a, b, c, (128, 128, 128), 0.0, (ra, rb, rc), part)
    return m, shader

# ---------------------------------------------------------------- poses

STAND = REST['legs']

def walk_pose(phase):
    """Four-beat walk: left hind, left fore, right hind, right fore a quarter apart; a leg spends
    35% of the cycle in the air (swinging forward, folded), and the rest on the ground, swinging
    back as the body passes over the hoof."""
    legs = {}
    for name, off in (('lh', 0.0), ('lf', 0.25), ('rh', 0.5), ('rf', 0.75)):
        ph = (phase + off) % 1.0
        if ph < 0.35:
            u = ph / 0.35
            legs[name] = (-0.3 + 0.6 * u, math.sin(math.pi * u))
        else:
            u = (ph - 0.35) / 0.65
            legs[name] = (0.3 - 0.6 * u, 0.0)
    return {'legs': legs, 'neck': 0.05 * math.sin(4 * math.pi * phase), 'head': 0.0,
            'tail': 0.06 * math.sin(2 * math.pi * phase), 'height': 1.2 * math.cos(4 * math.pi * phase)}

def stand_pose():
    return {'legs': dict(STAND)}

def fidget_pose(i):
    """Grazing: the head goes down to the grass and comes back up, the tail swishes."""
    neck = (-0.5, -1.35, -1.3, -0.5)[i]; head = (-0.1, -0.15, -0.1, -0.1)[i]
    legs = dict(STAND); legs['lf'] = (0.12 if i in (1, 2) else 0.0, 0.0)
    return {'legs': legs, 'neck': neck, 'head': head, 'tail_side': (0.35, -0.35, 0.35, 0.0)[i]}

def attack_pose(i):
    """Rearing: the forehand rises on the hind legs, the forelegs fold and strike."""
    p = (0.28, 0.6, 0.6, 0.28)[i]; f = (0.6, 1.0, 0.8, 0.6)[i]
    legs = {'lf': (0.5, f), 'rf': (0.35, f * 0.9), 'lh': (-p + 0.05, 0.15), 'rh': (-p + 0.1, 0.15)}
    return {'legs': legs, 'body': p, 'pivot': (-58, 20, 0), 'neck': 0.15, 'head': 0.25,
            'tail': 0.3}

def hit_pose(i):
    """Flinching: the head is thrown up, the body jerks back, the tail goes up."""
    a = (0.6, 1.0)[i]
    return {'legs': dict(STAND), 'neck': 0.25 * a, 'head': 0.35 * a, 'body': 0.06 * a, 'tail': 0.4 * a}

def die_pose(i):
    """Falling: the forelegs buckle, then the horse goes over onto its side and lies still."""
    if i == 0:
        return {'legs': {'lf': (0.3, 0.8), 'rf': (0.25, 0.7), 'lh': (0.05, 0.2), 'rh': (0.0, 0.2)},
                'body': -0.18, 'neck': -0.2, 'head': -0.1}
    roll = -(0.0, 0.55, 1.0, 1.35, 1.57)[i]          # over onto the right side, the legs towards view 2
    flex = (0, 0.9, 0.7, 0.45, 0.25)[i]
    legs = {'lf': (0.35, flex), 'rf': (0.25, flex), 'lh': (-0.2, flex * 0.6), 'rh': (-0.1, flex * 0.6)}
    return {'legs': legs, 'roll': roll, 'body': -0.1 + 0.1 * i / 4, 'neck': -0.25 + 0.1 * i / 4,
            'head': 0.0, 'tail': 0.5 * i / 4}

def dead_pose():
    return die_pose(4)

# group letter (MonList: stand, walk, attack, shoot, stun, die, dead, fidget), frames, frame time
ANIMATIONS = {
    's': ([stand_pose()], 2),
    'w': ([walk_pose(i / 8) for i in range(8)], 2),
    'f': ([fidget_pose(i) for i in range(4)], 6),
    'a': ([attack_pose(i) for i in range(4)], 3),
    'n': ([hit_pose(i) for i in range(2)], 3),
    'd': ([die_pose(i) for i in range(5)], 3),
    'x': ([dead_pose()], 2),
}
