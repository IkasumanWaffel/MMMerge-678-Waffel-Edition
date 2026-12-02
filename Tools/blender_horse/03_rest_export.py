# Waffel Edition horse sprites - step 3: the standing (rest) pose, and the horse's mesh for coat painting
# Run 03_rest_export.bat. Writes R:\Horse model\out\horse_mesh.npz, report3.txt, rest_0..4.png.
# Saves nothing into the .blend.
import bpy, os, math, mathutils, traceback
import numpy as np

OUT = r"R:\Horse model\out"
os.makedirs(OUT, exist_ok=True)
L = []
def p(*a): L.append(" ".join(str(x) for x in a))
sc = bpy.context.scene

try:
    rig = bpy.data.objects["horse.rig"]
    ad = rig.animation_data
    for t in ad.nla_tracks:
        t.mute = True
    ad.action = None
    for pb in rig.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.scale = (1, 1, 1)
    sc.frame_set(0)
    p("rest pose set")

    h = bpy.data.objects["horse"]
    me = h.data
    n = len(me.vertices)
    co = np.zeros(n * 3, dtype=np.float32); me.vertices.foreach_get("co", co)
    nl = len(me.loops)
    lv = np.zeros(nl, dtype=np.int32); me.loops.foreach_get("vertex_index", lv)
    uv = np.zeros(nl * 2, dtype=np.float32); me.uv_layers["UVMap"].data.foreach_get("uv", uv)
    npo = len(me.polygons)
    ls = np.zeros(npo, dtype=np.int32); me.polygons.foreach_get("loop_start", ls)
    lt = np.zeros(npo, dtype=np.int32); me.polygons.foreach_get("loop_total", lt)
    mi = np.zeros(npo, dtype=np.int32); me.polygons.foreach_get("material_index", mi)
    # deformed (rest pose, armature applied, no subsurf) positions in world space
    dg = bpy.context.evaluated_depsgraph_get()
    he = h.evaluated_get(dg)
    tmp = he.to_mesh()
    wco = np.array([(he.matrix_world @ v.co)[:] for v in tmp.vertices], dtype=np.float32) if len(tmp.vertices) == n else np.zeros((0, 3))
    he.to_mesh_clear()
    groups = {g.index: g.name for g in h.vertex_groups}
    # per-vertex strongest group (for body-part masks)
    vg = np.full(n, -1, dtype=np.int32); vw = np.zeros(n, dtype=np.float32)
    for v in me.vertices:
        for g in v.groups:
            if g.weight > vw[v.index]:
                vw[v.index] = g.weight; vg[v.index] = g.group
    np.savez_compressed(os.path.join(OUT, "horse_mesh.npz"), co=co.reshape(-1, 3), wco=wco, lv=lv, uv=uv.reshape(-1, 2),
                        ls=ls, lt=lt, mi=mi, vg=vg, vw=vw, mats=np.array([s.material.name if s.material else "" for s in h.material_slots]),
                        groups=np.array([groups.get(i, "") for i in range(max(groups) + 1)] if groups else []))
    p("mesh saved", n, "verts", npo, "faces", "world co", len(wco), "matrix", [list(r) for r in h.matrix_world])
    p("uv images", [(nd.image.name, nd.image.size[:]) for m in me.materials if m and m.use_nodes for nd in m.node_tree.nodes if nd.type == 'TEX_IMAGE' and nd.image])
    # the body's grey detail texture, for the coats
    img = bpy.data.images.get("horse_body Base Color.001")
    if img:
        img.filepath_raw = os.path.join(OUT, "horse_body_flat.png")
        img.file_format = 'PNG'
        img.save()
        p("saved horse_body_flat.png")
    img = bpy.data.images.get("horse bump.jpg.001")
    if img:
        img.filepath_raw = os.path.join(OUT, "horse_bump.png"); img.file_format = 'PNG'; img.save()
except Exception:
    p("ERROR export", traceback.format_exc())

try:
    keep = {"horse", "bit", "bridle", "bridle.body", "reins", "saddle", "saddle.pad", "saddle.stirrup",
            "saddle.stirrup.strap", "Torus.002"}
    for o in sc.objects:
        if o.type in ('MESH', 'CURVE'):
            o.hide_render = o.name not in keep
    h = bpy.data.objects["horse"]
    dg = bpy.context.evaluated_depsgraph_get()
    he = h.evaluated_get(dg)
    pts = [he.matrix_world @ mathutils.Vector(c) for c in he.bound_box]
    lo = mathutils.Vector([min(v[i] for v in pts) for i in range(3)])
    hi = mathutils.Vector([max(v[i] for v in pts) for i in range(3)])
    ctr = (lo + hi) / 2
    p("rest bbox", tuple(round(v, 3) for v in lo), tuple(round(v, 3) for v in hi))
    for o in list(bpy.data.objects):
        if o.name.startswith("WE_"):
            bpy.data.objects.remove(o)
    cd = bpy.data.cameras.new("WE_cam"); cd.type = 'ORTHO'; cd.ortho_scale = 3.3
    cam = bpy.data.objects.new("WE_cam", cd); sc.collection.objects.link(cam); sc.camera = cam
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = sc.render.resolution_y = 512
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGBA'
    elev = math.radians(20); dist = 12
    for d, ang in enumerate((0, 45, 90, 135, 180)):
        a = math.radians(ang)
        direction = mathutils.Vector((-math.sin(a), -math.cos(a), 0))
        cam.location = ctr + (direction * math.cos(elev) + mathutils.Vector((0, 0, math.sin(elev)))) * dist
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(OUT, "rest_%d.png" % d)
        bpy.ops.render.render(write_still=True)
    p("renders done")
except Exception:
    p("ERROR render", traceback.format_exc())

with open(os.path.join(OUT, "report3.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(L))
