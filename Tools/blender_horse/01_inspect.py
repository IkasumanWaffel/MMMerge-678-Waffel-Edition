# Waffel Edition horse sprites - step 1: look at BlendSwapHorse.blend
# Run: open the horse .blend in Blender, Scripting tab > Open this file > Run Script
# (or 01_inspect.bat). Writes R:\Horse model\out\report.txt and preview renders.
import bpy, os, math, mathutils, traceback

OUT = r"R:\Horse model\out"
os.makedirs(OUT, exist_ok=True)
lines = []
def p(*a): lines.append(" ".join(str(x) for x in a))

try:
    sc = bpy.context.scene
    p("Blender", bpy.app.version_string, "file", bpy.data.filepath)
    p("unit scale", sc.unit_settings.scale_length, "fps", sc.render.fps, "frames", sc.frame_start, sc.frame_end)
    for o in bpy.data.objects:
      try:
        d = o.dimensions
        p("OBJ", o.name, o.type, "parent", o.parent.name if o.parent else "-",
          "loc", tuple(round(v, 3) for v in o.location), "rot", tuple(round(v, 3) for v in o.rotation_euler),
          "scale", tuple(round(v, 3) for v in o.scale), "dims", tuple(round(v, 3) for v in d),
          "hidden", o.hide_get() if o.name in bpy.context.view_layer.objects else "n/a", "render_hidden", o.hide_render)
        if o.type == 'MESH':
            m = o.data
            p("   mesh", m.name, "verts", len(m.vertices), "faces", len(m.polygons), "uv", [u.name for u in m.uv_layers],
              "vgroups", len(o.vertex_groups), "shapekeys", [k.name for k in m.shape_keys.key_blocks] if m.shape_keys else [])
            p("   modifiers", [(md.name, md.type) for md in o.modifiers])
            p("   materials", [s.material.name if s.material else None for s in o.material_slots])
            bb = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
            p("   world bbox min", tuple(round(min(v[i] for v in bb), 3) for i in range(3)),
              "max", tuple(round(max(v[i] for v in bb), 3) for i in range(3)))
        if o.type == 'ARMATURE':
            p("   bones", len(o.data.bones))
            for b in o.data.bones:
                p("     bone", b.name, "parent", b.parent.name if b.parent else "-",
                  "head", tuple(round(v, 3) for v in (o.matrix_world @ b.head_local)),
                  "tail", tuple(round(v, 3) for v in (o.matrix_world @ b.tail_local)), "deform", b.use_deform)
            if o.animation_data and o.animation_data.action:
                p("   action", o.animation_data.action.name)
      except Exception:
        p("ERROR obj", o.name, traceback.format_exc())
    for a in bpy.data.actions:
        try:
            n = len(a.fcurves)
        except Exception:   # Blender 5: layered actions
            n = sum(len(cb.fcurves) for l in a.layers for st in l.strips for cb in st.channelbags)
        p("ACTION", a.name, "range", tuple(a.frame_range), "fcurves", n, "users", a.users)
    for o in bpy.data.objects:
        ad = o.animation_data
        if ad:
            p("ANIMDATA", o.name, "action", ad.action.name if ad.action else "-",
              "nla", [(t.name, [(s.name, s.action.name if s.action else None, s.frame_start, s.frame_end) for s in t.strips]) for t in ad.nla_tracks])
    for mat in bpy.data.materials:
        imgs = []
        if mat.use_nodes:
            for n in mat.node_tree.nodes:
                if n.type == 'TEX_IMAGE' and n.image:
                    imgs.append((n.image.name, n.image.filepath, n.image.packed_file is not None, tuple(n.image.size)))
        p("MAT", mat.name, "nodes" if mat.use_nodes else "no nodes", imgs)
    for im in bpy.data.images:
        p("IMG", im.name, im.filepath, "packed" if im.packed_file else "", tuple(im.size))
except Exception:
    p("ERROR", traceback.format_exc())

# previews: 8 views around the horse, transparent background
try:
    meshes = [o for o in bpy.data.objects if o.type == 'MESH' and not o.hide_render]
    pts = []
    for o in meshes:
        pts += [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    lo = mathutils.Vector([min(v[i] for v in pts) for i in range(3)])
    hi = mathutils.Vector([max(v[i] for v in pts) for i in range(3)])
    ctr = (lo + hi) / 2
    size = max(hi - lo)
    p("scene bbox", tuple(round(v, 3) for v in lo), tuple(round(v, 3) for v in hi))

    for o in list(bpy.data.objects):
        if o.name.startswith("WE_"):
            bpy.data.objects.remove(o)
    cam_data = bpy.data.cameras.new("WE_cam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = size * 1.15
    cam = bpy.data.objects.new("WE_cam", cam_data)
    sc.collection.objects.link(cam)
    sun_data = bpy.data.lights.new("WE_sun", 'SUN')
    sun_data.energy = 3
    sun = bpy.data.objects.new("WE_sun", sun_data)
    sun.rotation_euler = (math.radians(45), 0, math.radians(30))
    sc.collection.objects.link(sun)
    sc.camera = cam
    for eng in ('BLENDER_EEVEE_NEXT', 'BLENDER_EEVEE', 'BLENDER_WORKBENCH'):
        try:
            sc.render.engine = eng
            break
        except Exception:
            pass
    p("engine", sc.render.engine)
    sc.render.resolution_x = sc.render.resolution_y = 512
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    dist = size * 3
    for k in range(8):
        a = math.radians(45 * k)
        cam.location = ctr + mathutils.Vector((math.sin(a) * dist, -math.cos(a) * dist, size * 0.35))
        direction = ctr - cam.location
        cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(OUT, "view_%d.png" % (45 * k))
        bpy.ops.render.render(write_still=True)
    p("renders done")
except Exception:
    p("ERROR render", traceback.format_exc())

with open(os.path.join(OUT, "report.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(lines))
print("\n".join(lines[:40]))
