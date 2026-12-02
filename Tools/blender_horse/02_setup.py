# Waffel Edition horse sprites - step 2: materials, animation, and the five sprite directions
# Run 02_setup.bat (or open "Horse Rigged All Gaits.blend", Scripting tab > Open > Run Script).
# Writes R:\Horse model\out\report2.txt and dir_0..4.png. Saves nothing into the .blend.
import bpy, os, math, mathutils, traceback

OUT = r"R:\Horse model\out"
os.makedirs(OUT, exist_ok=True)
L = []
def p(*a): L.append(" ".join(str(x) for x in a))
sc = bpy.context.scene

def node_dump(nt, indent="  ", seen=None):
    seen = seen or set()
    for n in nt.nodes:
        vals = []
        for i in n.inputs:
            if i.is_linked:
                lk = i.links[0]
                vals.append("%s<-%s.%s" % (i.name, lk.from_node.name, lk.from_socket.name))
            elif hasattr(i, "default_value"):
                v = i.default_value
                try:
                    v = tuple(round(x, 3) for x in v)
                except TypeError:
                    v = round(v, 3) if isinstance(v, float) else v
                vals.append("%s=%s" % (i.name, v))
        extra = ""
        if n.type == 'TEX_IMAGE' and n.image:
            extra = " IMAGE %s %s %s" % (n.image.name, n.image.filepath, tuple(n.image.size))
        if n.type == 'VALTORGB':
            extra = " RAMP " + str([(round(e.position, 3), tuple(round(c, 3) for c in e.color)) for e in n.color_ramp.elements])
        p(indent + "NODE %s [%s] label=%r%s | %s" % (n.name, n.type, n.label, extra, "; ".join(vals)))
        if n.type == 'GROUP' and n.node_tree and n.node_tree.name not in seen:
            seen.add(n.node_tree.name)
            p(indent + "  GROUP " + n.node_tree.name)
            node_dump(n.node_tree, indent + "    ", seen)

try:
    for name in ("horse.body.pattern", "horse.hair.black", "horse_hooves", "horse.eyes"):
        m = bpy.data.materials.get(name)
        if m and m.use_nodes:
            p("MATERIAL", name)
            node_dump(m.node_tree)
    for m in bpy.data.materials:
        p("MAT", m.name, "users", m.users)
    for im in bpy.data.images:
        p("IMG", im.name, im.filepath, "packed" if im.packed_file else "", tuple(im.size))
except Exception:
    p("ERROR materials", traceback.format_exc())

try:
    p("markers", [(m.name, m.frame) for m in sc.timeline_markers])
    for a in bpy.data.actions:
        p("ACTION", a.name, "range", tuple(a.frame_range), "users", a.users, "fake", a.use_fake_user)
    rig = bpy.data.objects.get("horse.rig")
    ad = rig.animation_data if rig else None
    if ad:
        p("rig action", ad.action.name if ad.action else None,
          "nla", [(t.name, t.mute, [(s.name, s.action.name if s.action else None, s.frame_start, s.frame_end) for s in t.strips]) for t in ad.nla_tracks])
    h = bpy.data.objects.get("horse")
    for md in h.modifiers:
        if md.type == 'PARTICLE_SYSTEM':
            ps = md.particle_system.settings
            p("PSYS", md.name, ps.name, ps.type, "count", ps.count, "children", ps.child_type, ps.rendered_child_count,
              "mat", ps.material_slot, "show_render", md.show_render)
except Exception:
    p("ERROR anim", traceback.format_exc())

# --- render the five directions of the old sprites (front, front 3/4, side facing right, back 3/4, back)
try:
    keep = {"horse", "bit", "bridle", "bridle.body", "reins", "saddle", "saddle.pad", "saddle.stirrup",
            "saddle.stirrup.strap", "Torus.002"}
    for o in sc.objects:
        if o.type in ('MESH', 'CURVE'):
            o.hide_render = o.name not in keep
    h = bpy.data.objects["horse"]
    sc.frame_set(0)
    dg = bpy.context.evaluated_depsgraph_get()
    he = h.evaluated_get(dg)
    pts = [he.matrix_world @ mathutils.Vector(c) for c in he.bound_box]
    lo = mathutils.Vector([min(v[i] for v in pts) for i in range(3)])
    hi = mathutils.Vector([max(v[i] for v in pts) for i in range(3)])
    ctr = (lo + hi) / 2
    p("horse bbox frame 0", tuple(round(v, 3) for v in lo), tuple(round(v, 3) for v in hi))

    for o in list(bpy.data.objects):
        if o.name.startswith("WE_"):
            bpy.data.objects.remove(o)
    cd = bpy.data.cameras.new("WE_cam")
    cd.type = 'ORTHO'
    cd.ortho_scale = 3.3
    cam = bpy.data.objects.new("WE_cam", cd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x = sc.render.resolution_y = 512
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    elev = math.radians(20)
    dist = 12
    # the horse faces -Y; camera angle measured from straight ahead of it towards its right side (-X),
    # so that the side view shows it facing right on screen
    for d, ang in enumerate((0, 45, 90, 135, 180)):
        a = math.radians(ang)
        direction = mathutils.Vector((-math.sin(a), -math.cos(a), 0))
        flat = direction * math.cos(elev)
        cam.location = ctr + (flat + mathutils.Vector((0, 0, math.sin(elev)))) * dist
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(OUT, "dir_%d.png" % d)
        bpy.ops.render.render(write_still=True)
    p("renders done")
except Exception:
    p("ERROR render", traceback.format_exc())

with open(os.path.join(OUT, "report2.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(L))
