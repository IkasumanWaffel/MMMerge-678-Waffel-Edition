# Waffel Edition horse sprites - step 5: the town horse monster's animations
#   stand 1, walk 8, graze 4 (fidget), rear 4 (attack), flinch 2 (stun), fall 5 (die), dead 1
#   x 5 views x 5 coats, 256 x 256, ground on the bottom row, the horse's middle in the middle
#   (the same poses, views and framing as the earlier hrs* monster sprites).
#
# 05_test.bat    -> palomino only, views 1 and 2, every pose: out\monster_test_sheet.png
# 05_monster.bat -> everything: out\monster\<coat>.npz (packed into the game's sprite file by Claude)
#                   and out\monster_sheet.png
# Saves nothing into the .blend.
import bpy, os, sys, math, time, traceback, mathutils
import numpy as np
from mathutils import Matrix, Vector, Euler

BASE = r"R:\Horse model"
OUT = os.path.join(BASE, "out")
COATDIR = os.path.join(BASE, "coats")
TMP = os.path.join(OUT, "monster_tmp")
MON = os.path.join(OUT, "monster")

COATS = ["palomino", "leopard", "blanket", "buckskin", "shire", "chestnut"]
ANGLES = (0, 45, 90, 135, 180)
ELEV = 4             # the old monster sprites' camera pitch
RES = 512            # rendered at 512, halved to the 256 sprite
ORTHO = 3.18         # metres across the sprite: about 80 px per metre, like the old horse (168 px tall)
WALK_ACTION = "horse.walk"
WALK_LEN = 40

HAIR = {
    "palomino": ('LINEAR',   [(0.0, (206, 186, 140)), (0.6, (236, 222, 186)), (1.0, (246, 238, 214))]),
    "leopard":  ('CONSTANT', [(0.0, (226, 218, 204)), (0.55, (128, 74, 46)), (0.8, (60, 44, 36))]),
    "blanket":  ('LINEAR',   [(0.0, (14, 12, 12)), (1.0, (40, 34, 32))]),
    "buckskin": ('LINEAR',   [(0.0, (14, 12, 11)), (1.0, (42, 33, 28))]),
    "shire":    ('LINEAR',   [(0.0, (14, 12, 12)), (1.0, (40, 36, 36))]),
    "chestnut": ('LINEAR',   [(0.0, (92, 40, 22)), (0.5, (132, 58, 28)), (1.0, (168, 78, 36))]),
}

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MODE = "test" if "test" in args else "full"
sel = [a for a in args if a in COATS] or (["palomino"] if MODE == "test" else COATS)
views = (1, 2) if MODE == "test" else (0, 1, 2, 3, 4)

L = []
def p(*a):
    L.append(" ".join(str(x) for x in a)); print(*a)
def flush():
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "report5.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(L))

def lin(c):
    out = []
    for v in c:
        v = v / 255.0
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)

sc = bpy.context.scene
t0 = time.time()
os.makedirs(TMP, exist_ok=True); os.makedirs(MON, exist_ok=True)

# ---------------------------------------------------------------- scene
rig = bpy.data.objects["horse.rig"]
h = bpy.data.objects["horse"]
try:
    rig.data.pose_position = 'POSE'
    for o in sc.objects:
        if o.type in ('MESH', 'CURVE', 'SURFACE', 'META', 'FONT'):
            o.hide_render = o.name != "horse"          # no tack on the town horses
    sc.render.engine = 'BLENDER_EEVEE'
    try:
        sc.eevee.taa_render_samples = 32
    except Exception:
        pass
    sc.render.resolution_x = sc.render.resolution_y = RES
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.render.image_settings.color_depth = '8'
    sc.view_settings.view_transform = 'Standard'
    sc.view_settings.look = 'None'
    for ps in h.particle_systems:          # no hair simulation: the strands keep their groomed shape
        try:
            ps.use_hair_dynamics = False
        except Exception:
            pass
    ad = rig.animation_data
    # the file's own animation setup: the walk on an NLA track under the rig's base action
    ORIG_ACTION = ad.action
    ORIG_SLOT = getattr(ad, "action_slot", None)
    ORIG_MUTE = [t.mute for t in ad.nla_tracks]
    p("rig action", ORIG_ACTION.name if ORIG_ACTION else None, "tracks", [(t.name, t.mute, [(st.name, st.frame_start, st.frame_end, st.repeat, st.scale, st.blend_type) for st in t.strips]) for t in ad.nla_tracks])
except Exception:
    p("ERROR setup", traceback.format_exc()); flush(); raise

# ---------------------------------------------------------------- materials (as in step 4)
def body_material(coat):
    m = bpy.data.materials["horse.body.pattern"]
    nt = m.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == 'BSDF_PRINCIPLED')
    tex = nt.nodes.get("WE_coat") or nt.nodes.new("ShaderNodeTexImage")
    tex.name = "WE_coat"
    img = bpy.data.images.load(os.path.join(COATDIR, "coat_%s.png" % coat), check_existing=True)
    img.colorspace_settings.name = 'sRGB'
    tex.image = img
    uvn = nt.nodes.get("WE_uv") or nt.nodes.new("ShaderNodeUVMap")
    uvn.name = "WE_uv"; uvn.uv_map = "UVMap"
    nt.links.new(uvn.outputs["UV"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    try:                                   # less sheen on the black coat, so it reads black, not charcoal
        bsdf.inputs["Specular IOR Level"].default_value = 0.2 if coat == "shire" else 0.5
    except Exception:
        pass

def hair_material(coat):
    name = "WE_hair_" + coat
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name); m.use_nodes = True
        nt = m.node_tree; nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        info = nt.nodes.new("ShaderNodeHairInfo")
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        interp, stops = HAIR[coat]
        ramp.color_ramp.interpolation = interp
        els = ramp.color_ramp.elements
        while len(els) < len(stops):
            els.new(0.5)
        for e, (pos, c) in zip(els, stops):
            e.position = pos; e.color = lin(c)
        dif = nt.nodes.new("ShaderNodeBsdfDiffuse")
        gl = nt.nodes.new("ShaderNodeBsdfGlossy")
        gl.inputs["Roughness"].default_value = 0.3
        mix = nt.nodes.new("ShaderNodeMixShader"); mix.inputs[0].default_value = 0.12
        nt.links.new(info.outputs["Random"], ramp.inputs["Fac"])
        nt.links.new(ramp.outputs["Color"], dif.inputs["Color"])
        nt.links.new(ramp.outputs["Color"], gl.inputs["Color"])
        nt.links.new(dif.outputs[0], mix.inputs[1])
        nt.links.new(gl.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], out.inputs["Surface"])
    for s in h.material_slots:
        if s.material and (s.material.name == "horse.hair.black" or s.material.name.startswith("WE_hair_")):
            s.material = m

# ---------------------------------------------------------------- posing
PB = rig.pose.bones
DEF = [b.name for b in rig.data.bones if b.name.startswith("DEF-")]
REST = {b.name: b.matrix_local.copy() for b in rig.data.bones}
SEGS = {n: rig.data.bones[n].bbone_segments for n in DEF}
CONS = [(pb.name, c) for pb in PB for c in pb.constraints]
CONS_ON = {(n, c.name): c.mute for n, c in CONS}
BASIS = {pb.name: pb.matrix_basis.copy() for pb in PB}

def logical_parent(name):
    b = rig.data.bones[name].parent
    while b is not None:
        if b.name.startswith("DEF-"):
            return b.name
        if b.name.startswith("ORG-"):
            cand = "DEF-" + b.name[4:]
            if cand in REST and cand != name:
                return cand
        b = b.parent
    return None

LP = {n: logical_parent(n) for n in DEF}
def depth(n):
    d = 0
    while LP[n]:
        n = LP[n]; d += 1
    return d
ORDER = sorted(DEF, key=depth)

def rig_mode(native):
    """native: the rig as the file has it (its base action, the walk on the NLA, constraints on);
    otherwise every bone at rest with its constraints muted, and the DEF bones posed directly."""
    for n, c in CONS:
        c.mute = CONS_ON[(n, c.name)] if native else True
    for n in DEF:
        rig.data.bones[n].bbone_segments = SEGS[n] if native else 1
    for pb in PB:
        pb.matrix_basis = BASIS[pb.name] if native else Matrix.Identity(4)
    if native:
        ad.action = ORIG_ACTION
        if ORIG_SLOT is not None:
            try:
                ad.action_slot = ORIG_SLOT
            except Exception:
                pass
        for t, m in zip(ad.nla_tracks, ORIG_MUTE):
            t.mute = m
    else:
        for t in ad.nla_tracks:
            t.mute = True
        ad.action = None

def about(pt, rot3):
    return Matrix.Translation(pt) @ rot3.to_4x4() @ Matrix.Translation(-pt)

def desired(pose):
    G = pose.get("G", Matrix.Identity(4))
    rots = pose.get("rot", {})
    D = {}
    for n in ORDER:
        base = D[LP[n]] if LP[n] else G
        r = rots.get(n)
        if r is not None:
            base = base @ about(REST[n].to_translation(), Euler(r, 'XYZ').to_matrix())
        D[n] = base
    return {n: D[n] @ REST[n] for n in DEF}

def apply_pose(pose):
    want = desired(pose)
    for n in ORDER:
        par = rig.data.bones[n].parent
        if par is None:
            PB[n].matrix_basis = REST[n].inverted() @ want[n]
            continue
        pp = want[par.name] if par.name in want else REST[par.name]
        PB[n].matrix_basis = (REST[par.name].inverted() @ REST[n]).inverted() @ pp.inverted() @ want[n]
    return want

def point(want, name, tail=True):
    b = rig.data.bones[name]
    loc = Vector((0, b.length, 0)) if tail else Vector((0, 0, 0))
    return want[name] @ loc

# --- pose library (angles in radians; +X lowers a forward-pointing bone and swings a hanging one back)
def leg(rot, kind, side, swing=0.0, fold=0.0, splay=0.0):
    s = "." + side
    if kind == "fore":
        rot["DEF-upper_arm" + s] = (-swing, 0, splay)
        rot["DEF-forearm" + s] = (-0.55 * fold, 0, 0)
        rot["DEF-forefoot" + s] = (1.9 * fold, 0, 0)
        rot["DEF-f_toe" + s] = (0.5 * fold, 0, 0)
    else:
        rot["DEF-thigh" + s] = (-swing - 0.3 * fold, 0, splay)
        rot["DEF-lower_leg" + s] = (0.9 * fold, 0, 0)
        rot["DEF-hind_foot" + s] = (-0.9 * fold, 0, 0)
        rot["DEF-r_toe" + s] = (0.6 * fold, 0, 0)

NECK = ["DEF-spine.006", "DEF-neck.001", "DEF-neck.002", "DEF-neck.003", "DEF-neck.004"]
NECK_W = [0.36, 0.3, 0.14, 0.1, 0.1]       # the neck bends mostly at its base
TAIL = ["DEF-tail.%03d" % i for i in range(1, 6)]

def neck(rot, amount, head=0.0):
    for n, w in zip(NECK, NECK_W):
        x = rot.get(n, (0, 0, 0))
        rot[n] = (x[0] + amount * w, x[1], x[2])
    rot["DEF-head"] = (head, 0, 0)

def tail(rot, lift=0.0, side=0.0):
    for i, n in enumerate(TAIL):
        rot[n] = (-lift / 5 * (1.6 if i == 0 else 1), 0, side / 5)

HIND_HOOF = (REST["DEF-r_hoof.L"].to_translation() + REST["DEF-r_hoof.R"].to_translation()) / 2
BODY_MID = REST["DEF-spine.003"].to_translation()

def pitch(angle, pivot):          # body rotation about the lateral axis; negative lifts the forehand
    return about(pivot, Matrix.Rotation(angle, 3, 'X'))

def graze_amount():
    lo, hi = 0.0, 1.6
    for _ in range(30):
        k = (lo + hi) / 2
        r = {}; neck(r, k, 0.15 * k)
        z = point(desired({"rot": r}), "DEF-skull")[2]
        if z > 0.12:
            lo = k
        else:
            hi = k
    return (lo + hi) / 2

def custom_poses():
    P = {}
    P[("s", 0)] = {}
    # grazing: the neck drops from the withers, the head hangs straight down, the muzzle at the grass
    GRAZE = {"DEF-spine.006": 1.1, "DEF-neck.001": 0.5, "DEF-neck.002": 0.1, "DEF-head": -0.7}
    for i, f in enumerate((0.35, 1.0, 0.95, 0.35)):
        r = {n: (v * f, 0, 0) for n, v in GRAZE.items()}
        if i in (1, 2):
            leg(r, "fore", "L", swing=0.15)
        tail(r, 0.1, (0.35, -0.35, 0.35, 0.0)[i])
        P[("f", i)] = {"rot": r}
    for i in range(4):
        b = (0.32, 0.62, 0.62, 0.32)[i]; f = (0.6, 1.0, 0.8, 0.6)[i]
        r = {}
        leg(r, "fore", "L", swing=0.45, fold=f); leg(r, "fore", "R", swing=0.35, fold=f * 0.9)
        leg(r, "hind", "L", swing=-b * 0.55, fold=0.15); leg(r, "hind", "R", swing=-b * 0.55 + 0.05, fold=0.15)
        neck(r, -0.35, 0.25); tail(r, 0.35)
        # the hind legs step in under the body as it rises, so the croup stays inside the picture
        P[("a", i)] = {"G": Matrix.Translation((0, -0.5 * b / 0.62, 0)) @ pitch(-b, HIND_HOOF), "rot": r}
    for i, a in enumerate((0.6, 1.0)):
        r = {}; neck(r, -0.45 * a, -0.35 * a); tail(r, 0.5 * a)
        P[("n", i)] = {"G": pitch(-0.06 * a, HIND_HOOF), "rot": r}
    for i in range(5):
        r = {}
        if i == 0:
            leg(r, "fore", "L", swing=0.3, fold=0.8); leg(r, "fore", "R", swing=0.25, fold=0.7)
            leg(r, "hind", "L", fold=0.2); leg(r, "hind", "R", fold=0.2)
            neck(r, 0.25, 0.1)
            G = pitch(0.18, HIND_HOOF)
        else:
            roll = (0.0, 0.55, 1.0, 1.35, 1.57)[i]        # over onto the left side, legs towards view 2
            flex = (0, 0.9, 0.7, 0.45, 0.25)[i]
            leg(r, "fore", "L", swing=0.35, fold=flex); leg(r, "fore", "R", swing=0.25, fold=flex)
            leg(r, "hind", "L", swing=-0.2, fold=flex * 0.6); leg(r, "hind", "R", swing=-0.1, fold=flex * 0.6)
            neck(r, 0.25 - 0.4 * i / 4, 0.0); tail(r, 0.5 * i / 4)
            G = about(BODY_MID, Matrix.Rotation(roll, 3, 'Y')) @ pitch(0.1 - 0.1 * i / 4, HIND_HOOF)
        P[("d", i)] = {"G": G, "rot": r}
    P[("x", 0)] = P[("d", 4)]
    return P

# ---------------------------------------------------------------- camera, light
for o in list(bpy.data.objects):
    if o.name.startswith("WE_"):
        bpy.data.objects.remove(o)
cd = bpy.data.cameras.new("WE_cam"); cd.type = 'ORTHO'; cd.ortho_scale = ORTHO
cam = bpy.data.objects.new("WE_cam", cd); sc.collection.objects.link(cam); sc.camera = cam
fd = bpy.data.lights.new("WE_fill", 'SUN'); fd.energy = 0.6
fill = bpy.data.objects.new("WE_fill", fd); sc.collection.objects.link(fill)
ZC = ORTHO / (2 * math.cos(math.radians(ELEV)))

def place_camera(ang, anchor):
    a = math.radians(ang); e = math.radians(ELEV)
    tgt = Vector((anchor[0], anchor[1], anchor[2] + ZC))     # anchor z: the ground under the horse
    d = Vector((-math.sin(a), -math.cos(a), 0))
    cam.location = tgt + (d * math.cos(e) + Vector((0, 0, math.sin(e)))) * 12
    cam.rotation_euler = (tgt - cam.location).to_track_quat('-Z', 'Y').to_euler()
    a2 = a + math.radians(35)
    fpos = tgt + Vector((-math.sin(a2), -math.cos(a2), 0.8)) * 10
    fill.location = fpos
    fill.rotation_euler = (tgt - fpos).to_track_quat('-Z', 'Y').to_euler()

for m in h.modifiers:                     # measure the deformed base mesh (same vertex order); renders keep subdivision
    if m.type == 'SUBSURF':
        m.show_viewport = False

def measure():
    """World positions of the horse's deformed vertices, as the renderer sees them."""
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    he = h.evaluated_get(dg)
    me = he.to_mesh()
    n = len(me.vertices)
    co = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co)
    M = np.array(he.matrix_world, dtype=np.float64)
    he.to_mesh_clear()
    co = co.reshape(-1, 3).astype(np.float64)
    return co @ M[:3, :3].T + M[:3, 3]

# ---------------------------------------------------------------- render
def shot(key, anchor):
    g, fi = key
    for coat in sel:
        body_material(coat); hair_material(coat)
        for v in views:
            place_camera(ANGLES[v], anchor)
            sc.render.filepath = os.path.join(TMP, "%s_%s%d_%d.png" % (coat, g, fi, v))
            bpy.ops.render.render(write_still=True)

KEYS = [("s", 0)] + [("w", i) for i in range(8)] + [("f", i) for i in range(4)] + [("a", i) for i in range(4)] + \
       [("n", i) for i in range(2)] + [("d", i) for i in range(5)] + [("x", 0)]

try:
    P = custom_poses()
    ORDER_R = [k for k in KEYS if k[0] != "w"] + [k for k in KEYS if k[0] == "w"]   # the walk last
    for key in ORDER_R:
        ts = time.time()
        if key[0] == "w":
            rig_mode(True)
            sc.frame_set(int(round(key[1] * WALK_LEN / 8)))
            W = measure()
            ring = W[RING].mean(0)
            anchor = Vector((C0[0] + ring[0] - RING0[0], C0[1] + ring[1] - RING0[1], W[:, 2].min()))
        else:
            rig_mode(False)
            sc.frame_set(0)
            want = apply_pose(P[key])
            W = measure()
            err = max((PB[n].matrix.to_translation() - want[n].to_translation()).length for n in DEF)
            if err > 1e-3:
                p("pose", key, "bone error", round(err, 4))
            if key == ("s", 0):
                lo, hi = W.min(0), W.max(0)
                C0 = (lo + hi) / 2
                RING = np.nonzero((np.abs(W[:, 1] - C0[1]) < 0.2) & (W[:, 2] > lo[2] + 1.0))[0]
                RING0 = W[RING].mean(0)
                p("stand bbox", np.round(lo, 3).tolist(), np.round(hi, 3).tolist(), "ring verts", len(RING))
            anchor = Vector((C0[0], C0[1], W[:, 2].min()))
        shot(key, anchor)
        p("pose", key, "%.1fs" % (time.time() - ts), "anchor", tuple(round(c, 3) for c in anchor))
        flush()
except Exception:
    p("ERROR render", traceback.format_exc()); flush(); raise

# ---------------------------------------------------------------- pack
def load_rgba(path):
    img = bpy.data.images.load(path)
    w, hh = img.size
    a = np.empty(w * hh * 4, np.float32); img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(hh, w, 4)[::-1]

def half(a):
    al = a[..., 3:4]
    pm = np.concatenate([a[..., :3] * al, al], -1)
    s = (pm[0::2, 0::2] + pm[1::2, 0::2] + pm[0::2, 1::2] + pm[1::2, 1::2]) / 4
    rgb = s[..., :3] / np.maximum(s[..., 3:4], 1e-6)
    return np.concatenate([rgb, s[..., 3:4]], -1)

def save_png(arr, path):
    hh, w = arr.shape[:2]
    img = bpy.data.images.new("WE_tmp", w, hh, alpha=True)
    img.pixels.foreach_set(np.ascontiguousarray(arr[::-1]).astype(np.float32).ravel())
    img.filepath_raw = path; img.file_format = 'PNG'; img.save()
    bpy.data.images.remove(img)

try:
    rows = []
    for coat in sel:
        names = []; frames = []
        for v in views:
            imgs = [(key, half(load_rgba(os.path.join(TMP, "%s_%s%d_%d.png" % (coat, key[0], key[1], v))))) for key in KEYS]
            # hooves of the standing horse on the bottom row; the same shift for every pose of this view
            ys = np.nonzero(imgs[0][1][..., 3] >= 0.5)[0]
            dy = 255 - ys.max()
            for key, a in imgs:
                out = np.zeros_like(a)
                if dy >= 0:
                    out[dy:] = a[:256 - dy]
                else:
                    out[:256 + dy] = a[-dy:]
                frames.append(np.clip(out * 255 + 0.5, 0, 255).astype(np.uint8))
                names.append("%s%s%d" % (key[0], "abcdefgh"[key[1]], v))
        np.savez_compressed(os.path.join(MON, "%s.npz" % coat), names=np.array(names), frames=np.stack(frames))
        # sheet: one row per view, poses left to right
        nv = len(views)
        for vi in range(nv):
            row = [frames[vi * len(KEYS) + k] for k in range(len(KEYS))]
            rows.append(np.concatenate(row, 1))
        p("packed", coat, len(frames))
    sheet = np.concatenate(rows, 0).astype(np.float32) / 255
    bg = np.array([1.0, 0.0, 1.0])
    rgb = sheet[..., :3] * (sheet[..., 3:4] >= 0.5) + bg * (sheet[..., 3:4] < 0.5)
    rgba = np.concatenate([rgb, np.ones(rgb.shape[:2] + (1,))], -1)
    if MODE == "full":
        rgba = rgba[0::2, 0::2]
    save_png(rgba, os.path.join(OUT, "monster_%s_sheet.png" % MODE))
    p("all done in %.0fs" % (time.time() - t0))
except Exception:
    p("ERROR pack", traceback.format_exc())
flush()
