# Waffel Edition horse sprites - step 4: coats, breathing, renders and the game sprites
#
# 04_test.bat   -> frames a and h only, every coat and direction, plus a contact sheet
#                  (R:\Horse model\out\test_sheet.png) and timings in report4.txt.
# 04_render.bat -> all 15 frames x 5 directions x 5 coats, then the 8-bit BMP sprites in
#                  R:\Horse model\out\sprites\Xhorse{coat}{frame a-o}{direction 0-4}.bmp
#
# Optional arguments after "--":  test | full    and any coat names (default: all five).
# Saves nothing into the .blend.
import bpy, os, sys, math, time, struct, traceback, mathutils
import numpy as np

BASE = r"R:\Horse model"
OUT = os.path.join(BASE, "out")
COATDIR = os.path.join(BASE, "coats")
RENDER = os.path.join(OUT, "render")
SPRITES = os.path.join(OUT, "sprites")

COATS = ["palomino", "leopard", "blanket", "buckskin", "shire", "chestnut"]   # sprite numbers 1..5 in this order
FRAMES = "abcdefghijklmno"
ANGLES = (0, 45, 90, 135, 180)
ELEV = 12            # camera elevation, degrees
RES = 1024           # render size; the sprites are halved from this to 512
ORTHO = 3.15         # metres across the 1024 render (the old sprites: horse 336 px tall)
FUR = True           # body fur strands on/off

# mane / tail colours per coat: (ramp interpolation, [(position, sRGB colour), ...])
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
sel = [a for a in args if a in COATS] or COATS
frames = "ah" if MODE == "test" else FRAMES

L = []
def p(*a):
    L.append(" ".join(str(x) for x in a)); print(*a)
def flush():
    with open(os.path.join(OUT, "report4.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(L))

def lin(c):
    out = []
    for v in c:
        v = v / 255.0
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)

def breath(i):
    # inhale over a..h (peak at h), exhale over h..o, then back to a
    return 0.5 - 0.5 * math.cos(math.pi * i / 7) if i <= 7 else 0.5 + 0.5 * math.cos(math.pi * (i - 7) / 8)

def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

sc = bpy.context.scene
os.makedirs(RENDER, exist_ok=True)
t0 = time.time()

# ---------------------------------------------------------------- scene setup
try:
    rig = bpy.data.objects["horse.rig"]
    rig.data.pose_position = 'REST'
    h = bpy.data.objects["horse"]
    keep = {"horse", "bit", "bridle", "bridle.body", "reins", "saddle", "saddle.pad", "saddle.stirrup",
            "saddle.stirrup.strap", "Torus.002"}
    for o in sc.objects:
        if o.type in ('MESH', 'CURVE', 'SURFACE', 'META', 'FONT'):
            o.hide_render = o.name not in keep
        for m in getattr(o, "modifiers", []):
            if m.type == 'CLOTH':
                m.show_render = m.show_viewport = False
    for m in h.modifiers:
        if m.type == 'PARTICLE_SYSTEM' and m.particle_system.settings.count >= 100000:   # the body fur
            m.show_render = FUR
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
    try:
        sc.view_settings.view_transform = 'Standard'
        sc.view_settings.look = 'None'
    except Exception:
        p("view transform", traceback.format_exc())
    p("scene ready; fur", FUR, "pose", rig.data.pose_position)

    # breathing shape key: the barrel swells, the head dips a little
    me = h.data
    if me.shape_keys is None:
        h.shape_key_add(name="Basis", from_mix=False)
    kb = me.shape_keys.key_blocks.get("WE_breath")
    if kb is None:
        kb = h.shape_key_add(name="WE_breath", from_mix=False)
    n = len(me.vertices)
    co = np.zeros(n * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    nr = np.zeros(n * 3, np.float32); me.vertices.foreach_get("normal", nr); nr = nr.reshape(-1, 3)
    x, y, z = co[:, 0], co[:, 1], co[:, 2]
    barrel = smooth(-0.85, -0.6, y) * (1 - smooth(0.15, 0.45, y)) * smooth(0.95, 1.15, z) * (1 - smooth(1.6, 1.8, z))
    off = np.zeros_like(co)
    off[:, 0] = nr[:, 0] * 0.016 * barrel
    off[:, 2] = np.minimum(nr[:, 2], 0) * 0.008 * barrel          # belly drops a touch
    head = smooth(-0.75, -1.15, y) * smooth(1.2, 1.5, z)
    off[:, 2] += -0.014 * head
    off[:, 1] += -0.004 * head
    kb.data.foreach_set("co", (co + off).ravel())
    kb.value = 0
    p("breath key set; barrel verts", int((barrel > 0.5).sum()), "head verts", int((head > 0.5).sum()))
except Exception:
    p("ERROR setup", traceback.format_exc()); flush(); raise

# ---------------------------------------------------------------- materials
def body_material(coat):
    m = bpy.data.materials["horse.body.pattern"]
    nt = m.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == 'BSDF_PRINCIPLED')
    tex = nt.nodes.get("WE_coat") or nt.nodes.new("ShaderNodeTexImage")
    tex.name = "WE_coat"
    path = os.path.join(COATDIR, "coat_%s.png" % coat)
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = 'sRGB'
    tex.image = img
    uvn = nt.nodes.get("WE_uv") or nt.nodes.new("ShaderNodeUVMap")
    uvn.name = "WE_uv"; uvn.uv_map = "UVMap"
    nt.links.new(uvn.outputs["UV"], tex.inputs["Vector"])
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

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
    h = bpy.data.objects["horse"]
    for s in h.material_slots:
        if s.material and (s.material.name == "horse.hair.black" or s.material.name.startswith("WE_hair_")):
            s.material = m

# ---------------------------------------------------------------- camera
for o in list(bpy.data.objects):
    if o.name.startswith("WE_"):
        bpy.data.objects.remove(o)
cd = bpy.data.cameras.new("WE_cam"); cd.type = 'ORTHO'; cd.ortho_scale = ORTHO
cam = bpy.data.objects.new("WE_cam", cd); sc.collection.objects.link(cam); sc.camera = cam
sc.frame_set(1)
dg = bpy.context.evaluated_depsgraph_get()
he = h.evaluated_get(dg)
pts = [he.matrix_world @ mathutils.Vector(c) for c in he.bound_box]
lo = mathutils.Vector([min(v[i] for v in pts) for i in range(3)])
hi = mathutils.Vector([max(v[i] for v in pts) for i in range(3)])
ctr = (lo + hi) / 2
p("bbox", tuple(round(v, 3) for v in lo), tuple(round(v, 3) for v in hi))

fd = bpy.data.lights.new("WE_fill", 'SUN'); fd.energy = 1.2
fill = bpy.data.objects.new("WE_fill", fd); sc.collection.objects.link(fill)

def place_camera(ang):
    a = math.radians(ang); e = math.radians(ELEV)
    d = mathutils.Vector((-math.sin(a), -math.cos(a), 0))
    cam.location = ctr + (d * math.cos(e) + mathutils.Vector((0, 0, math.sin(e)))) * 12
    cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
    # soft fill light from the viewer's side, a little to the left and above, so no view is left in shadow
    a2 = a + math.radians(35)
    fpos = ctr + mathutils.Vector((-math.sin(a2), -math.cos(a2), 0.8)) * 10
    fill.location = fpos
    fill.rotation_euler = (ctr - fpos).to_track_quat('-Z', 'Y').to_euler()

# ---------------------------------------------------------------- image helpers (numpy only)
def load_rgba(path):
    img = bpy.data.images.load(path)
    w, hh = img.size
    a = np.empty(w * hh * 4, np.float32); img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(hh, w, 4)[::-1]          # top row first

def save_png(arr, path):
    hh, w = arr.shape[:2]
    img = bpy.data.images.new("WE_tmp", w, hh, alpha=True)
    img.pixels.foreach_set(np.ascontiguousarray(arr[::-1]).astype(np.float32).ravel())
    img.filepath_raw = path; img.file_format = 'PNG'; img.save()
    bpy.data.images.remove(img)

def half(a):
    # 2x2 downsample, premultiplied
    al = a[..., 3:4]
    pm = np.concatenate([a[..., :3] * al, al], -1)
    s = (pm[0::2, 0::2] + pm[1::2, 0::2] + pm[0::2, 1::2] + pm[1::2, 1::2]) / 4
    rgb = s[..., :3] / np.maximum(s[..., 3:4], 1e-6)
    return np.concatenate([rgb, s[..., 3:4]], -1)

def write_bmp8(path, idx, pal):
    hh, w = idx.shape
    palb = b"".join(struct.pack("<BBBB", int(c[2]), int(c[1]), int(c[0]), 0) for c in pal)
    data = np.ascontiguousarray(idx[::-1]).astype(np.uint8).tobytes()
    off = 14 + 40 + 1024
    with open(path, "wb") as f:
        f.write(b"BM" + struct.pack("<IHHI", off + len(data), 0, 0, off))
        f.write(struct.pack("<IiiHHIIiiII", 40, w, hh, 1, 8, 0, len(data), 2835, 2835, 256, 256))
        f.write(palb); f.write(data)

def kmeans(samples, k=255, it=10, seed=1):
    r = np.random.default_rng(seed)
    c = samples[r.choice(len(samples), k, replace=len(samples) < k)].copy()
    for _ in range(it):
        lab = nearest(samples, c)
        for j in range(k):
            sel_ = lab == j
            if sel_.any():
                c[j] = samples[sel_].mean(0)
            else:
                c[j] = samples[r.integers(len(samples))]
    return c

def nearest(x, c):
    out = np.empty(len(x), np.int32)
    cc = (c * c).sum(1)
    for s in range(0, len(x), 65536):
        q = x[s:s + 65536]
        d = cc[None, :] - 2 * q @ c.T
        out[s:s + 65536] = d.argmin(1)
    return out

# ---------------------------------------------------------------- render
def render_coat(coat):
    body_material(coat); hair_material(coat)
    d0 = os.path.join(RENDER, coat); os.makedirs(d0, exist_ok=True)
    kb = h.data.shape_keys.key_blocks["WE_breath"]
    for di, ang in enumerate(ANGLES):
        place_camera(ang)
        for f in frames:
            fi = FRAMES.index(f)
            kb.value = breath(fi)
            sc.render.filepath = os.path.join(d0, "%d_%s.png" % (di, f))
            ts = time.time()
            bpy.ops.render.render(write_still=True)
            p(coat, di, f, "%.1fs" % (time.time() - ts))
        flush()
    kb.value = 0

def sprites_for(coat, num):
    d0 = os.path.join(RENDER, coat)
    os.makedirs(SPRITES, exist_ok=True)
    imgs = {}
    for di in range(5):
        for f in frames:
            imgs[di, f] = half(load_rgba(os.path.join(d0, "%d_%s.png" % (di, f))))
    # one palette per coat, so frames do not flicker
    samp = []
    r = np.random.default_rng(3)
    for a in imgs.values():
        q = a[a[..., 3] >= 0.5][:, :3]
        if len(q):
            samp.append(q[r.choice(len(q), min(len(q), 6000), replace=False)])
    samp = np.concatenate(samp) * 255
    pal = np.clip(np.rint(kmeans(samp.astype(np.float32))), 0, 255)
    pal = np.vstack([[0, 255, 0], pal])          # index 0 = transparent green
    sheet = []
    for di in range(5):
        # one placement per direction (union of all frames): hooves on the bottom row, centred
        al = np.max([imgs[di, f][..., 3] for f in frames], 0) >= 0.5
        ys, xs = np.nonzero(al)
        dy = 511 - ys.max()
        dx = 256 - (xs.min() + xs.max() + 1) // 2
        row = []
        for f in frames:
            a = imgs[di, f]
            S = a.shape[0]
            out = np.zeros((512, 512, 4), np.float32)
            ys0, ys1 = max(0, -dy), min(S, 512 - dy)
            xs0, xs1 = max(0, -dx), min(S, 512 - dx)
            out[ys0 + dy:ys1 + dy, xs0 + dx:xs1 + dx] = a[ys0:ys1, xs0:xs1]
            fg = out[..., 3] >= 0.5
            idx = np.zeros((512, 512), np.int32)
            idx[fg] = nearest(out[..., :3][fg] * 255, pal[1:].astype(np.float32)) + 1
            write_bmp8(os.path.join(SPRITES, "Xhorse%d%s%d.bmp" % (num, f, di)), idx, pal)
            row.append(pal[idx] / 255.0)
        sheet.append(np.concatenate(row, 1))
    return np.concatenate(sheet, 0)

try:
    sheets = []
    for coat in sel:
        tc = time.time()
        render_coat(coat)
        sh = sprites_for(coat, COATS.index(coat) + 1)
        sheets.append(sh)
        p("coat", coat, "done in %.0fs" % (time.time() - tc)); flush()
    # contact sheet: rows = coat x direction, columns = frames (quarter size)
    big = np.concatenate(sheets, 0)
    small = big[0::4, 0::4] if MODE == "full" else big[0::2, 0::2]
    rgba = np.concatenate([small, np.ones(small.shape[:2] + (1,), np.float32)], -1)
    save_png(rgba, os.path.join(OUT, "%s_sheet.png" % MODE))
    p("all done in %.0fs" % (time.time() - t0))
except Exception:
    p("ERROR", traceback.format_exc())
flush()
