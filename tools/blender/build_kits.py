"""Body kits: the bolt-on parts that make a robot's body match how it fights.

    blender --background --python tools/blender/build_kits.py -- [sniper hunter ...]

Writes assets/models/robots/kits/kit_<robot>.glb. A kit is modelled in the
robot's BODY frame as it stands in the first frame of its idle clip (primkit's
axes: +X right, +Y ahead, +Z up, metres). tools/pose_dump.tscn writes that pose
and the bones' places; tools/robot_portrait.tscn photographs the result in the
game. Each part is one mesh with its origin on its hinge and the bone it rides
in its extras; scripts/enemies/body_kit.gd mounts it and the robot's script
moves it. A material with emission is a lamp the script can drive.
"""
import bpy, sys, os, math
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import primkit as pk
from primkit import mat, box, cyl, ball, beam, rod, join

OUT = os.path.join("assets", "models", "robots", "kits")
SIDES = ((-1, "L"), (1, "R"))


class Kit:
    def __init__(self, name):
        pk.reset()
        self.name = name
        self.parts = []
        self.dark = mat("Gunmetal", (0.045, 0.048, 0.056), 0.85, 0.42)
        self.steel = mat("Steel", (0.30, 0.32, 0.35), 0.95, 0.32)
        self.edge = mat("Edge", (0.62, 0.64, 0.68), 1.0, 0.2)
        self.rubber = mat("Rubber", (0.012, 0.012, 0.014), 0.0, 0.8)

    def part(self, name, bone, hinge=(0, 0, 0), parent=None):
        g = []
        self.parts.append((name, bone, Vector(hinge), parent, g))
        return g

    def export(self):
        made, hinges, tris = {}, {}, 0
        for name, bone, hinge, parent, g in self.parts:
            o = join(g, name)
            o.data.transform(Matrix.Translation(-hinge) @ o.matrix_world)
            o.matrix_world = Matrix.Identity(4)
            if parent:
                o.parent = made[parent]
                o.location = hinge - hinges[parent]
            else:
                o.location = hinge
                o["bone"] = bone
            made[name], hinges[name] = o, hinge
            tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
        os.makedirs(OUT, exist_ok=True)
        path = os.path.join(OUT, "kit_%s.glb" % self.name)
        bpy.ops.object.select_all(action='SELECT')
        bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True,
                                  export_extras=True, export_animations=False, export_apply=False,
                                  export_texcoords=False, export_yup=True)
        print("KIT %-9s %2d parts %6d tris %7d bytes" % (self.name, len(made), tris, os.path.getsize(path)))


# ---------- shapes primkit does not have ----------

def ring(g, loc, major, minor, m, axis='Y', segs=20, tube=6, rot=None):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, location=loc,
                                     major_segments=segs, minor_segments=tube)
    o = bpy.context.active_object
    if rot is not None:
        o.rotation_euler = [math.radians(a) for a in rot]
    elif axis == 'Y':
        o.rotation_euler = (math.radians(90), 0, 0)
    elif axis == 'X':
        o.rotation_euler = (0, math.radians(90), 0)
    return pk._finish(o, m, g, 0.0)


def mesh(g, verts, faces, m):
    me = bpy.data.meshes.new("m")
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.validate()
    o = bpy.data.objects.new("m", me)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode='OBJECT')
    me.materials.append(m)
    g.append(o)
    return o


def smooth(pts, n):
    """Catmull-Rom through `pts`, n points a span."""
    p = [Vector(q) for q in pts]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        for k in range(n):
            t = k / n
            a, b, c, d = p[i - 1], p[i], p[i + 1], p[i + 2]
            out.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
                              + (3 * b - a - 3 * c + d) * t ** 3))
    out.append(p[-2])
    return out


def sabre(g, pts, edge_dir, width, thick, m, glow=None, n=5, belly=0.35, tip=0.04):
    """A curved blade through `pts`: a diamond section, the cutting edge on the
    `edge_dir` side, full `width` a third of the way along and tapering to the
    tip. `glow` lays a hot strip along the edge."""
    path = smooth(pts, n)
    edge_dir = Vector(edge_dir)
    verts, strip = [], []
    last = len(path) - 1
    for i, p in enumerate(path):
        t = i / last
        tan = (path[min(i + 1, last)] - path[max(i - 1, 0)]).normalized()
        e = (edge_dir - tan * edge_dir.dot(tan)).normalized()
        up = tan.cross(e).normalized()
        k = (0.55 + 0.45 * min(t / belly, 1.0)) if t < belly else max(1.0 - ((t - belly) / (1 - belly)) ** 1.6, tip)
        w, h = width * k, thick * (0.35 + 0.65 * (1 - t))
        verts += [p + e * w * 0.62, p + up * h * 0.5, p - e * w * 0.38, p - up * h * 0.5]
        strip += [p + e * w * 0.64, p + e * w * 0.5 + up * h * 0.14, p + e * w * 0.5 - up * h * 0.14]
    def tube(count, sect):
        f = []
        for i in range(count - 1):
            for k in range(sect):
                a, b = i * sect + k, i * sect + (k + 1) % sect
                f.append((a, b, b + sect, a + sect))
        f.append(tuple(range(sect)))
        f.append(tuple(reversed(range((count - 1) * sect, count * sect))))
        return f
    mesh(g, verts, tube(len(path), 4), m)
    if glow:
        mesh(g, strip, tube(len(path), 3), glow)


def lathe(g, profile, m, origin, axis, segs=20):
    """Revolve (radius, along) points about `axis` through `origin`."""
    q = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized())
    verts, faces = [], []
    for r, h in profile:
        for s in range(segs):
            a = 2 * math.pi * s / segs
            verts.append(Vector(origin) + q @ Vector((r * math.cos(a), r * math.sin(a), h)))
    for i in range(len(profile) - 1):
        for s in range(segs):
            a, b = i * segs + s, i * segs + (s + 1) % segs
            faces.append((a, b, b + segs, a + segs))
    return mesh(g, verts, faces, m)


def bell(g, origin, axis, r0, r1, length, metal, hot):
    """A rocket nozzle: flared skin with a throat, and the hot disc inside it."""
    lathe(g, [(r0 * 0.8, 0), (r0, 0.02), (r0 * 1.08, length * 0.35), (r1, length),
              (r1 * 0.9, length), (r0 * 0.75, length * 0.35)], metal, origin, axis)
    lathe(g, [(0.0001, length * 0.42), (r0 * 0.8, length * 0.4)], hot, origin, axis, 14)


def flame(g, origin, axis, r, length, m):
    lathe(g, [(0.0001, 0), (r * 0.8, 0.02), (r, length * 0.18), (r * 0.55, length * 0.55), (0.0001, length)], m, origin, axis, 12)


def lamp(name, col, energy):
    return mat(name, (col[0] * 0.3, col[1] * 0.3, col[2] * 0.3), 0.0, 0.4, col, energy)


def fire(name, col, energy):
    m = lamp(name, col, energy)
    b = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    b.inputs['Alpha'].default_value = 0.55
    m.blend_method = 'BLEND'
    return m


def place(g, origin, axis):
    """Carry parts built along +Y from the world origin onto `axis` at `origin`."""
    y = Vector(axis).normalized()
    x = y.cross(Vector((0, 0, 1))).normalized()
    m = Matrix((x, y, x.cross(y))).transposed().to_4x4()
    m.translation = Vector(origin)
    for o in g:
        o.matrix_world = m @ o.matrix_world


# ---------- the robots ----------

def sniper():
    """A railgun: twin rails telescope out of an open shroud as it charges."""
    k = Kit("sniper")
    red = (1.0, 0.16, 0.08)
    for s, n in SIDES:
        x, z, b = 0.32 * s, 1.353, "Gun." + n
        g = k.part("Shroud" + n, b)
        cyl(g, (x, 0.50, z), 0.135, 0.14, k.dark, 'Y', 12, bevel=0.012)
        cyl(g, (x, 0.96, z), 0.12, 0.08, k.steel, 'Y', 12, bevel=0.01)
        for a in (0, 1):
            zz = z + (0.13 if a else -0.13)
            beam(g, (x, 0.42, zz), (x, 1.30, zz), 0.075, 0.035, k.dark, 0.008)
            for y in (0.62, 0.74, 0.86, 1.08, 1.18):
                box(g, (x, y, zz + (0.022 if a else -0.022)), (0.05, 0.05, 0.02), k.steel, bevel=0.004)
        ring(g, (x, 1.30, z), 0.128, 0.02, k.steel, segs=14)
        rod(g, (x + 0.12 * s, 0.45, z), (x + 0.12 * s, 1.28, z), 0.016, k.steel)
        g = k.part("Rail" + n, b)
        for zz in (z + 0.066, z - 0.066):
            beam(g, (x, 0.72, zz), (x, 1.64, zz), 0.062, 0.05, k.edge, 0.008)
            beam(g, (x, 1.60, zz), (x, 1.78, zz * 1.0 + (0.022 if zz > z else -0.022)), 0.09, 0.055, k.dark, 0.01)
        for y in (0.80, 1.55):
            box(g, (x, y, z), (0.035, 0.06, 0.12), k.dark, bevel=0.006)
        box(g, (x, 1.18, z), (0.014, 0.86, 0.05), lamp("RailCore", red, 3.0), bevel=0)
        for i, y in enumerate((0.95, 1.11, 1.27, 1.43)):
            ring(g, (x, y, z), 0.088, 0.017, lamp("Coil%d" % i, red, 5.0), segs=12, tube=5)
    g = k.part("Scope", "Body", (0, -0.12, 1.75))
    rod(g, (0, -0.12, 1.45), (0, -0.12, 2.06), 0.035, k.steel, 10)
    rod(g, (0.06, -0.16, 1.5), (0.06, -0.16, 2.02), 0.014, k.dark)
    box(g, (0, -0.10, 2.12), (0.30, 0.44, 0.15), k.dark, bevel=0.03)
    box(g, (0, -0.16, 2.205), (0.20, 0.26, 0.03), k.steel, bevel=0.01)
    cyl(g, (0, 0.15, 2.12), 0.075, 0.09, k.steel, 'Y', 16)
    cyl(g, (0, 0.20, 2.12), 0.055, 0.012, lamp("Lens", red, 5.0), 'Y', 16)
    for s in (-1, 1):
        cyl(g, (0.115 * s, 0.13, 2.10), 0.026, 0.05, k.rubber, 'Y', 10)
        box(g, (0.17 * s, -0.12, 2.12), (0.03, 0.22, 0.10), k.steel, bevel=0.008)
    g = k.part("Cells", "Body")
    box(g, (0, -0.70, 1.28), (0.62, 0.16, 0.16), k.dark, bevel=0.03)
    cell = lamp("Cell", red, 2.2)
    for x in (-0.22, 0, 0.22):
        cyl(g, (x, -0.80, 1.36), 0.085, 0.42, k.steel, 'Z', 14, bevel=0.012)
        cyl(g, (x, -0.80, 1.38), 0.09, 0.05, cell, 'Z', 14)
        cyl(g, (x, -0.80, 1.28), 0.09, 0.03, cell, 'Z', 14)
        cyl(g, (x, -0.80, 1.585), 0.05, 0.05, k.rubber, 'Z', 10)
    k.export()


def warmech():
    """A siege gun: recoil spades that swing down off its back, long barrels
    that run back in their cradles, radiators that glow after a salvo."""
    k = Kit("warmech")
    hot = (1.0, 0.36, 0.06)
    warn = mat("Hazard", (0.75, 0.42, 0.03), 0.2, 0.5)
    b = "Torso"
    for s, n in SIDES:
        x, z = 1.05 * s, 2.52
        g = k.part("Cradle" + n, b)
        cyl(g, (x, 0.86, z), 0.245, 0.30, k.dark, 'Y', 16, bevel=0.02)
        cyl(g, (x, 1.02, z), 0.20, 0.06, k.steel, 'Y', 16)
        box(g, (x + 0.16 * s, 0.78, z - 0.02), (0.14, 0.46, 0.26), k.dark, bevel=0.03)
        for dz in (0.19, -0.19):
            rod(g, (x, 0.62, z + dz), (x, 1.22, z + dz), 0.032, k.steel, 10)
        g = k.part("Barrel" + n, b)
        cyl(g, (x, 1.10, z), 0.155, 0.40, k.steel, 'Y', 16, bevel=0.012)
        cyl(g, (x, 1.45, z), 0.118, 0.70, k.dark, 'Y', 16)
        for i, y in enumerate((1.36, 1.47, 1.58)):
            ring(g, (x, y, z), 0.124, 0.02, lamp("Coil%d" % i, hot, 5.0), segs=16)
        cyl(g, (x, 1.82, z), 0.165, 0.24, k.steel, 'Y', 16, bevel=0.02)
        for y in (1.76, 1.85):
            box(g, (x, y, z), (0.36, 0.035, 0.12), k.rubber, bevel=0.005)
        cyl(g, (x, 1.942, z), 0.10, 0.01, k.rubber, 'Y', 16)
        hx, hy, hz = 0.62 * s, -1.0, 2.05
        g = k.part("Spade" + n, b, (hx, hy, hz))
        cyl(g, (hx, hy, hz), 0.15, 0.30, k.steel, 'X', 16, bevel=0.015)
        box(g, (hx, hy, hz + 0.70), (0.20, 0.17, 1.24), k.dark, bevel=0.025)
        box(g, (hx, hy - 0.09, hz + 0.72), (0.13, 0.03, 0.92), warn, bevel=0.01)
        for i in range(4):
            box(g, (hx, hy - 0.108, hz + 0.42 + 0.2 * i), (0.14, 0.012, 0.07), k.rubber, (0, 35, 0), 0)
        box(g, (hx, hy, hz + 1.30), (0.25, 0.22, 0.10), k.steel, bevel=0.02)
        rod(g, (hx + 0.13 * s, hy + 0.04, hz + 0.12), (hx + 0.13 * s, hy + 0.04, hz + 0.95), 0.035, k.steel, 10)
        rod(g, (hx + 0.13 * s, hy + 0.04, hz + 0.6), (hx + 0.13 * s, hy + 0.04, hz + 1.25), 0.02, k.edge, 8)
        g = k.part("SpadeFoot" + n, b, (hx, hy, hz + 1.30), "Spade" + n)
        box(g, (hx, hy, hz + 0.98), (0.12, 0.10, 1.10), k.edge, bevel=0.01)
        cyl(g, (hx, hy, hz + 1.53), 0.08, 0.26, k.steel, 'X', 12)
        box(g, (hx, hy, hz + 1.60), (0.50, 0.30, 0.07), k.dark, bevel=0.02)
        for dx in (-0.18, 0, 0.18):
            for dy in (-0.09, 0.09):
                rod(g, (hx + dx, hy + dy, hz + 1.62), (hx + dx, hy + dy, hz + 1.84), 0.05, k.edge, 6, 0.004)
    g = k.part("Radiator", b)
    box(g, (0, -0.93, 2.05), (1.02, 0.18, 0.24), k.dark, bevel=0.03)
    box(g, (0, -0.96, 2.50), (0.86, 0.10, 0.56), k.dark, bevel=0.03)
    box(g, (0, -1.0, 2.50), (0.76, 0.04, 0.46), lamp("Heat", hot, 3.5), bevel=0)
    for i in range(6):
        box(g, (0, -1.03, 2.30 + 0.08 * i), (0.82, 0.10, 0.03), k.steel, (-28, 0, 0), 0.004)
    k.export()


def hunter():
    """A slasher: scythes swept back like wings, thrown forward in the dash;
    two thrusters on gimbals that lean into the strafe."""
    k = Kit("hunter")
    amber = (1.0, 0.42, 0.06)
    shell = mat("Shell", (0.55, 0.50, 0.44), 0.5, 0.4)
    b = "Head"
    for s, n in SIDES:
        g = k.part("Shoulder" + n, b)
        beam(g, (0.60 * s, -0.24, 1.36), (1.06 * s, -0.24, 1.42), 0.34, 0.30, k.dark, 0.05)
        box(g, (1.06 * s, -0.24, 1.76), (0.46, 0.62, 0.09), shell, (0, 14 * s, 0), 0.035)
        box(g, (1.30 * s, -0.24, 1.66), (0.10, 0.54, 0.20), shell, (0, 24 * s, 0), 0.03)
        for z in (1.17, 1.67):
            cyl(g, (1.10 * s, -0.24, z), 0.17, 0.08, k.steel, 'Z', 16, bevel=0.012)
        h = (1.10 * s, -0.24, 1.42)
        g = k.part("Scythe" + n, b, h)
        cyl(g, h, 0.12, 0.42, k.edge, 'Z', 16)
        P = lambda dx, dy, dz: (h[0] + dx * s, h[1] + dy, h[2] + dz)
        beam(g, P(0, 0, 0.0), P(0.20, -0.62, 0.05), 0.15, 0.20, k.dark, 0.03)
        beam(g, P(0.12, -0.08, 0.0), P(0.25, -0.50, 0.05), 0.12, 0.24, shell, 0.03)
        rod(g, P(0.02, -0.10, -0.13), P(0.17, -0.58, -0.07), 0.03, k.steel, 8)
        cyl(g, P(0.21, -0.64, 0.05), 0.12, 0.28, k.steel, 'Z', 14, bevel=0.012)
        sabre(g, [P(0.18, -0.46, 0.04), P(0.28, -1.05, 0.10), P(0.58, -1.66, 0.20), P(1.16, -2.12, 0.34)],
              (1.0 * s, 0.25, -0.9), 0.50, 0.10, k.edge, lamp("BladeEdge", amber, 4.0), 6)
        g = k.part("Pod" + n, b)
        box(g, (0.70 * s, -0.66, 0.92), (0.20, 0.44, 0.24), k.dark, bevel=0.05)
        beam(g, (0.56 * s, -0.5, 1.05), (0.70 * s, -0.6, 0.95), 0.14, 0.16, k.steel, 0.02)
        cyl(g, (0.70 * s, -0.42, 0.92), 0.10, 0.07, k.rubber, 'Y', 14)
        t = (0.70 * s, -0.92, 0.92)
        g = k.part("Thruster" + n, b, t)
        ball(g, t, 0.105, k.steel, 12)
        bell(g, (t[0], t[1] - 0.05, t[2]), (0, -1, 0), 0.10, 0.155, 0.24, k.steel, lamp("Nozzle", amber, 6.0))
        f = (t[0], t[1] - 0.18, t[2])
        g = k.part("Flame" + n, b, f, "Thruster" + n)
        flame(g, f, (0, -1, 0), 0.11, 0.75, fire("Fire", amber, 5.0))
    k.export()


def ravager():
    """A leaping pile driver: two jump jets, a ram under the belly that fires
    on landing, jaws that snap on the swipe, stomper feet."""
    k = Kit("ravager")
    red = (1.0, 0.22, 0.05)
    rust = mat("Rust", (0.36, 0.12, 0.05), 0.5, 0.55)
    warn = mat("Hazard", (0.75, 0.42, 0.03), 0.2, 0.5)
    b = "Head"
    for s, n in SIDES:
        p0 = Vector((0.74 * s, -0.66, 2.62)); d = Vector((0.10 * s, -0.34, -0.93)).normalized()
        g = k.part("Jet" + n, b, p0 + d * 0.3)
        for t0, t1, r, m in ((0.0, 0.86, 0.23, k.dark), (0.12, 0.30, 0.255, rust), (0.62, 0.72, 0.25, k.steel)):
            rod(g, p0 + d * t0, p0 + d * t1, r, m, 16)
        lathe(g, [(0.23, 0), (0.17, -0.12), (0.10, -0.10), (0.0001, -0.02)], k.steel, p0, d, 16)
        beam(g, p0 + d * 0.3, (0.45 * s, -0.42, 2.3), 0.22, 0.3, k.steel, 0.03)
        for a in (0.4, 0.5):
            rod(g, p0 + d * a + Vector((0.2 * s, 0, 0.04)), p0 + d * a + Vector((0.25 * s, -0.02, 0)), 0.06, k.rubber, 8)
        bell(g, p0 + d * 0.84, d, 0.18, 0.27, 0.34, k.steel, lamp("Nozzle", red, 6.0))
        g = k.part("Blast" + n, b, p0 + d * 1.05, "Jet" + n)
        flame(g, p0 + d * 1.05, d, 0.21, 1.5, fire("Fire", red, 5.0))
        h = (0.52 * s, 0.62, 1.42)
        g = k.part("Jaw" + n, b, h)
        P = lambda dx, dy, dz: (h[0] + dx * s, h[1] + dy, h[2] + dz)
        cyl(g, h, 0.13, 0.34, k.steel, 'Z', 14, bevel=0.015)
        beam(g, h, P(0.12, 0.36, -0.03), 0.16, 0.2, k.dark, 0.03)
        sabre(g, [P(0.06, 0.18, -0.02), P(0.20, 0.55, -0.06), P(0.10, 0.98, -0.12), P(-0.30, 1.28, -0.16)],
              (-1.0 * s, -0.2, -0.35), 0.34, 0.11, k.edge, lamp("JawEdge", red, 3.0), 5)
        for t, q in ((0.42, -0.02), (0.68, -0.05), (0.92, -0.10)):
            rod(g, P(0.13 - 0.05 * t, t, q), P(-0.10 - 0.05 * t, t + 0.03, q - 0.02), 0.045, k.edge, 5, 0.004)
        fx = 2.74 * s
        g = k.part("Stomper" + n, "Foot." + n)
        cyl(g, (fx, 0.05, 0.11), 0.36, 0.16, k.dark, 'Z', 8, r2=0.28, bevel=0.02)
        cyl(g, (fx, 0.05, 0.215), 0.24, 0.06, rust, 'Z', 8, bevel=0.01)
        for a in range(4):
            q = math.radians(45 + 90 * a)
            c = Vector((fx + 0.30 * math.cos(q), 0.05 + 0.30 * math.sin(q), 0.1))
            beam(g, c, c + Vector((0.20 * math.cos(q), 0.20 * math.sin(q), -0.085)), 0.12, 0.06, k.edge, 0.01)
    g = k.part("Crown", b)
    box(g, (0, 0.80, 2.66), (0.86, 0.34, 0.10), rust, (-24, 0, 0), 0.03)
    box(g, (0, 0.96, 2.56), (0.70, 0.10, 0.12), k.dark, (-24, 0, 0), 0.025)
    for s in (-1, 1):
        sabre(g, [(0.40 * s, 0.28, 2.78), (0.62 * s, 0.32, 3.12), (0.70 * s, 0.62, 3.46), (0.58 * s, 1.02, 3.62)],
              (0, 1, -1), 0.26, 0.20, k.dark, None, 5, tip=0.03)
        ring(g, (0.44 * s, 0.29, 2.86), 0.15, 0.03, k.steel, rot=(25, 30 * s, 0), segs=14)
    for y, z, h in ((-0.30, 3.12, 0.44), (-0.66, 2.86, 0.52), (-0.88, 2.46, 0.44)):
        sabre(g, [(0, y + 0.12, z - 0.16), (0, y - 0.10, z + h * 0.4), (0, y - 0.42, z + h)], (0, -1, -0.6), 0.34, 0.09, k.dark, None, 4, tip=0.03)
    g = k.part("RamHousing", b)
    cyl(g, (0, 0.05, 1.18), 0.36, 0.34, k.dark, 'Z', 12, bevel=0.03)
    cyl(g, (0, 0.05, 1.03), 0.40, 0.07, k.steel, 'Z', 12, bevel=0.012)
    for a in range(6):
        q = math.radians(60 * a)
        rod(g, (0.37 * math.cos(q), 0.05 + 0.37 * math.sin(q), 0.98), (0.37 * math.cos(q), 0.05 + 0.37 * math.sin(q), 1.3), 0.035, k.steel, 8)
    g = k.part("Ram", b, (0, 0.05, 0.9))
    cyl(g, (0, 0.05, 1.05), 0.17, 0.90, k.edge, 'Z', 16)
    cyl(g, (0, 0.05, 0.70), 0.42, 0.16, k.steel, 'Z', 8, bevel=0.02)
    cyl(g, (0, 0.05, 0.60), 0.435, 0.06, warn, 'Z', 8)
    cyl(g, (0, 0.05, 0.52), 0.33, 0.13, k.dark, 'Z', 8, r2=0.42, bevel=0.015)
    cyl(g, (0, 0.05, 0.80), 0.20, 0.03, lamp("RamHeat", red, 4.0), 'Z', 16)
    k.export()


def rollback():
    """A tape machine: two reels over its shoulders, a deck, playback lenses."""
    k = Kit("rollback")
    cyan = (0.18, 0.85, 1.0)
    face = mat("Deck", (0.50, 0.52, 0.53), 0.7, 0.35)
    tape = mat("Tape", (0.055, 0.025, 0.018), 0.2, 0.22)
    b = "Torso"
    g = k.part("Deck", b)
    box(g, (0, -0.66, 2.86), (1.72, 0.16, 0.50), face, bevel=0.04)
    box(g, (0, -0.76, 2.72), (1.30, 0.14, 0.62), k.dark, bevel=0.03)
    vu = lamp("VU", cyan, 2.5) # one material: the script drives the bars together
    for s in (-1, 1):
        beam(g, (0.52 * s, -0.70, 2.4), (0.52 * s, -0.68, 2.8), 0.16, 0.12, k.steel, 0.02)
        cyl(g, (0.54 * s, -0.60, 3.16), 0.07, 0.16, k.steel, 'Y', 12)
        beam(g, (0.54 * s, -0.68, 2.9), (0.54 * s, -0.68, 3.2), 0.16, 0.06, k.dark, 0.02)
        cyl(g, (0.27 * s, -0.55, 2.70), 0.05, 0.10, k.edge, 'Y', 12)   # tension rollers
        beam(g, (0.70 * s, -0.53, 2.83), (0.27 * s, -0.53, 2.655), 0.008, 0.05, tape, 0)  # the tape run
        for i in range(5):
            box(g, (0.56 * s + (i - 2) * 0.075, -0.575, 2.70), (0.05, 0.012, 0.045 + 0.02 * i), vu, bevel=0)
    beam(g, (-0.27, -0.53, 2.655), (0.27, -0.53, 2.655), 0.008, 0.05, tape, 0)
    box(g, (0, -0.56, 2.74), (0.24, 0.10, 0.15), k.steel, bevel=0.02)
    box(g, (0, -0.505, 2.72), (0.15, 0.012, 0.03), lamp("Playhead", cyan, 5.0), bevel=0)
    for s, n in SIDES:
        c = (0.54 * s, -0.52, 3.16)
        g = k.part("Reel" + n, b, c)
        ring(g, (c[0], c[1] + 0.045, c[2]), 0.44, 0.018, k.edge, segs=32)
        ring(g, (c[0], c[1] - 0.045, c[2]), 0.44, 0.018, k.edge, segs=32)
        cyl(g, (c[0], c[1] - 0.045, c[2]), 0.44, 0.008, k.steel, 'Y', 32)
        cyl(g, (c[0], c[1], c[2]), 0.12, 0.13, k.steel, 'Y', 18, bevel=0.012)
        for a in range(3):
            q = math.radians(90 + 120 * a)
            e = Vector((math.cos(q), 0, math.sin(q)))
            beam(g, Vector(c) + Vector((0, 0.048, 0)) + e * 0.09, Vector(c) + Vector((0, 0.048, 0)) + e * 0.43, 0.12, 0.012, face, 0.003)
            ball(g, Vector(c) + Vector((0, 0.07, 0)) + e * 0.075, 0.018, k.edge, 8)
        cyl(g, (c[0], c[1] + 0.068, c[2]), 0.045, 0.01, lamp("Hub", cyan, 3.0), 'Y', 14)
        g = k.part("Tape" + n, b, c, "Reel" + n)
        cyl(g, c, 0.40, 0.062, tape, 'Y', 32)
        x, z = 0.955 * s, 2.29
        g = k.part("Lens" + n, b)
        cyl(g, (x, 0.97, z), 0.215, 0.12, k.dark, 'Y', 20, bevel=0.015)
        ring(g, (x, 1.03, z), 0.185, 0.022, k.steel, segs=20)
        cyl(g, (x, 1.04, z), 0.165, 0.012, lamp("Lens", cyan, 3.0), 'Y', 20)
    k.export()


def reward():
    """A dispenser: the gun is gone; a dish that turns to the robot it pays
    and a halo carrying three coins."""
    k = Kit("reward")
    gold = mat("Gold", (0.95, 0.60, 0.13), 1.0, 0.24)
    white = mat("Porcelain", (0.80, 0.78, 0.74), 0.1, 0.3)
    glow = (1.0, 0.66, 0.14)
    b = "Head"
    c = (0, 0, 1.16)
    g = k.part("Halo", b, c)
    ring(g, c, 0.66, 0.032, gold, 'Z', 40, 8)
    ring(g, c, 0.66, 0.016, lamp("HaloGlow", glow, 2.5), 'Z', 40, 4)
    ring(g, (0, 0, 1.16), 0.60, 0.012, k.dark, 'Z', 40, 4)
    for a in range(12):
        q = math.radians(30 * a)
        if a % 4:
            ball(g, (0.66 * math.cos(q), 0.66 * math.sin(q), 1.16), 0.045, white, 8)
    for i in range(3):
        q = math.radians(120 * i)
        o = Vector((0.66 * math.cos(q), 0.66 * math.sin(q), 1.16))
        g = k.part("Coin%d" % i, b, o, "Halo")
        face = []
        cyl(face, (0, 0, 0), 0.17, 0.035, gold, 'Y', 24, bevel=0.006)
        ring(face, (0, 0, 0), 0.165, 0.018, gold, 'Y', 24)
        up = lamp("CoinMark", glow, 3.0)
        for y in (0.02, -0.02):
            box(face, (0, y, 0), (0.15, 0.012, 0.042), up, bevel=0)
            box(face, (0, y, 0), (0.042, 0.012, 0.15), up, bevel=0)
        place(face, o, (math.cos(q), math.sin(q), 0))
        g += face
    g = k.part("Post", b)
    cyl(g, (0, 0, 0.92), 0.13, 0.14, white, 'Z', 16, r2=0.09, bevel=0.01)
    cyl(g, (0, 0, 1.02), 0.055, 0.16, k.steel, 'Z', 12)
    ring(g, (0, 0, 0.06), 0.27, 0.035, gold, 'Z', 24)
    ring(g, (0, 0, 0.03), 0.20, 0.022, lamp("Lift", glow, 3.0), 'Z', 20)
    h = (0, 0, 1.14)
    g = k.part("Dish", b, h)
    ball(g, h, 0.085, k.steel, 12)
    prof = [(0.0001, 0.06), (0.14, 0.085), (0.25, 0.15), (0.33, 0.25), (0.345, 0.25), (0.26, 0.135), (0.14, 0.062), (0.0001, 0.035)]
    lathe(g, prof, white, h, (0, 1, 0), 24)
    ring(g, (0, 0.25, 1.14), 0.337, 0.016, gold, 'Y', 28)
    for a in range(3):
        q = math.radians(90 + 120 * a)
        rod(g, (0.30 * math.cos(q), 0.22, 1.14 + 0.30 * math.sin(q)), (0, 0.42, 1.14), 0.009, k.steel, 6)
    ball(g, (0, 0.42, 1.14), 0.045, lamp("Feed", glow, 5.0), 10)
    k.export()


def spider():
    """An actual spider: six more legs round the disc, fangs, eyes, abdomen."""
    k = Kit("spider")
    red = (1.0, 0.12, 0.06)
    chitin = mat("Chitin", (0.085, 0.07, 0.07), 0.75, 0.35)
    b = "Body"
    C = Vector((0, -0.2, 0))
    i = 0
    for az, hr, reach in ((28, 0.47, 0.70), (78, 0.50, 0.62), (148, 0.50, 0.70)):
        for s in (-1, 1):
            q = math.radians(az)
            d = Vector((math.sin(q) * s, math.cos(q), 0))
            h = C + d * hr + Vector((0, 0, 0.96))
            knee = C + d * (hr + reach * 0.42) + Vector((0, 0, 1.40))
            shin = C + d * (hr + reach * 0.80) + Vector((0, 0, 0.62))
            foot = C + d * (hr + reach) + Vector((0, 0, 0.01))
            g = k.part("Leg%d" % i, b, h); i += 1
            ball(g, h, 0.085, k.steel, 10)
            rod(g, h, knee, 0.058, chitin, 7, 0.042)
            rod(g, h + (knee - h) * 0.2, h + (knee - h) * 0.75, 0.072, k.dark, 7, 0.05)
            ball(g, knee, 0.062, k.steel, 10)
            rod(g, knee, shin, 0.048, chitin, 7, 0.034)
            rod(g, shin, foot, 0.034, k.steel, 6, 0.004)
            sp = (shin - knee).normalized()
            for t in (0.3, 0.6):
                p = knee + (shin - knee) * t
                rod(g, p, p + d * 0.09 + sp * 0.05, 0.016, k.steel, 5, 0.002)
    for s, n in SIDES:
        h = (0.14 * s, 0.36, 0.90)
        g = k.part("Fang" + n, b, h)
        ball(g, h, 0.085, chitin, 10)
        sabre(g, [h, (h[0] + 0.07 * s, h[1] + 0.20, h[2] - 0.02), (h[0] + 0.07 * s, h[1] + 0.34, h[2] - 0.18),
                  (h[0] - 0.02 * s, h[1] + 0.32, h[2] - 0.42)], (0, -1, -0.4), 0.15, 0.085, k.edge, lamp("Venom", red, 3.0), 5)
    g = k.part("Eyes", b)
    eye = lamp("Eye", red, 5.0)
    for s in (-1, 1):
        for x, y, z, r in ((0.075, 0.375, 1.075, 0.055), (0.20, 0.335, 1.09, 0.036), (0.11, 0.30, 1.165, 0.030), (0.29, 0.27, 1.085, 0.026)):
            ball(g, (x * s, y, z), r, eye, 10)
    box(g, (0, 0.335, 1.05), (0.50, 0.12, 0.10), chitin, bevel=0.03)
    h = (0, -0.76, 1.03)
    g = k.part("Abdomen", b, h)
    cyl(g, h, 0.11, 0.2, k.steel, 'Y', 12)
    ball(g, (0, -1.17, 1.13), 0.36, chitin, 18, (0.92, 1.18, 0.80))
    for y, r in ((-0.98, 0.30), (-1.17, 0.335), (-1.36, 0.29)):
        ring(g, (0, y, 1.13), r, 0.022, k.dark, 'Y', 22)
    mark = lamp("Hourglass", red, 3.0)
    for t in (-1, 1):
        mesh(g, [(0, -1.17, 1.432), (-0.10, -1.17 + 0.20 * t, 1.418), (0.10, -1.17 + 0.20 * t, 1.418),
                 (0, -1.17, 1.38), (-0.10, -1.17 + 0.20 * t, 1.33), (0.10, -1.17 + 0.20 * t, 1.33)],
             [(0, 1, 2), (3, 5, 4), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], mark)
    rod(g, (0, -1.52, 1.10), (0, -1.74, 1.16), 0.075, k.steel, 8, 0.012)
    k.export()


def mauler():
    """A steam hammer: piston gauntlets over both fists, a boiler on its back."""
    k = Kit("mauler")
    hot = (1.0, 0.28, 0.04)
    iron = mat("Iron", (0.10, 0.085, 0.075), 0.8, 0.5)
    brass = mat("Brass", (0.52, 0.30, 0.09), 1.0, 0.32)
    arms = {"L": ((-0.646, -0.094, 1.258), (-0.978, 0.627, 0.675)), "R": ((0.672, 0.047, 1.299), (0.929, 0.673, 0.572))}
    for s, n in SIDES:
        e, p = Vector(arms[n][0]), Vector(arms[n][1])
        d = (p - e).normalized()
        g = k.part("Sleeve" + n, "LowerArm." + n)
        t = []
        for y, r, w, m in ((0.34, 0.335, 0.16, iron), (0.45, 0.35, 0.05, brass), (0.23, 0.32, 0.05, brass)):
            lathe(t, [(r * 0.5, -w / 2), (r, -w / 2 + 0.01), (r, w / 2 - 0.01), (r * 0.5, w / 2)], m, (0, y, 0), (0, 1, 0), 10)
        for x in (-1, 1):
            cyl(t, (0.36 * x, 0.42, 0), 0.075, 0.52, k.steel, 'Y', 12, bevel=0.01)
            cyl(t, (0.36 * x, 0.68, 0), 0.09, 0.05, brass, 'Y', 12)
            rod(t, (0.36 * x, 0.18, 0), (0.30 * x, 0.02, 0.14), 0.035, brass, 8)
        place(t, e, d); g += t
        g = k.part("Ram" + n, "LowerArm." + n, e + d * 1.4)
        t = []
        for x in (-1, 1):
            cyl(t, (0.36 * x, 1.02, 0), 0.042, 0.92, k.edge, 'Y', 12)
        box(t, (0, 1.50, 0), (0.92, 0.20, 0.46), iron, bevel=0.05)
        box(t, (0, 1.61, 0), (0.70, 0.06, 0.34), k.steel, bevel=0.02)
        for x in (-0.24, 0, 0.24):
            for z in (-0.09, 0.09):
                cyl(t, (x, 1.665, z), 0.055, 0.07, k.edge, 'Y', 6, r2=0.03)
        box(t, (0, 1.50, 0), (0.94, 0.05, 0.48), lamp("RamGlow", hot, 3.5), bevel=0)
        place(t, e, d); g += t
    b = "Torso_2"
    g = k.part("Boiler", b)
    cyl(g, (0, -0.62, 1.46), 0.30, 0.78, iron, 'Z', 18, bevel=0.03)
    ball(g, (0, -0.62, 1.84), 0.28, iron, 16, (1, 1, 0.4))
    for z in (1.16, 1.76):
        ring(g, (0, -0.62, z), 0.30, 0.03, brass, 'Z', 22)
    box(g, (0, -0.40, 1.5), (0.44, 0.22, 0.5), k.dark, bevel=0.03)
    box(g, (0, -0.90, 1.46), (0.34, 0.06, 0.40), lamp("Furnace", hot, 5.0), bevel=0)
    for i in range(4):
        box(g, (0, -0.935, 1.31 + 0.10 * i), (0.36, 0.02, 0.022), k.dark, bevel=0)
    mouth = lamp("Stack", hot, 5.0)
    for s in (-1, 1):
        p0, p1, p2 = Vector((0.20 * s, -0.66, 1.75)), Vector((0.62 * s, -0.80, 2.0)), Vector((0.72 * s, -0.88, 2.5))
        rod(g, p0, p1, 0.075, k.steel, 12)
        ball(g, p1, 0.085, brass, 10)
        rod(g, p1, p2, 0.08, k.steel, 12)
        rod(g, p2 - (p2 - p1) * 0.16, p2, 0.10, iron, 12, 0.12)
        q = (p2 - p1).normalized()
        rod(g, p2 - q * 0.005, p2 + q * 0.006, 0.085, mouth, 12)
        cyl(g, (0.30 * s, -0.72, 1.40), 0.07, 0.03, brass, 'X', 14)
    for s, n in SIDES:
        h = (0.19 * s, -0.955, 1.46)
        g = k.part("Flap" + n, b, h)
        box(g, (0.095 * s, -0.965, 1.46), (0.185, 0.03, 0.44), iron, bevel=0.01)
        rod(g, (h[0], h[1], 1.24), (h[0], h[1], 1.68), 0.022, brass, 8)
        box(g, (0.05 * s, -0.985, 1.46), (0.03, 0.02, 0.14), brass, bevel=0.004)
    k.export()


KITS = {f.__name__: f for f in (sniper, warmech, hunter, ravager, rollback, reward, spider, mauler)}

if __name__ == "__main__":
    want = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name in want or KITS:
        KITS[name]()
