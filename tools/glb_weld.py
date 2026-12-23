"""Weld the vertices of a GLB that say the same thing (#56).

A decimated or flat-exported mesh keeps a vertex per triangle corner: BEHEMOTH-X
stored 442,808 for 332,752 triangles, over 242,668 distinct points of position
and UV. Two vertices of one primitive become one when position, UV and every
other attribute are equal to the bit and their normals are within --degrees of
each other; the survivor takes the mean normal. Hard edges are wider than that
and stay. Triangles keep their order and winding; nodes, materials and textures
are untouched. A primitive with morph targets or a skin is left alone.

    python tools/glb_weld.py <in.glb> <out.glb> [--degrees 2]
    python tools/glb_weld.py --self-test     # the rules above, on a mesh built in memory (CI)

Only the static source shrinks here: re-import, then compare with
tools/scene_weight.gd and look at the model.
"""
import sys

import numpy as np

from glb_cap_textures import read_glb, write_glb

TYPES = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
DTYPES = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}


def read_accessor(gltf, binbuf, index):
    acc = gltf["accessors"][index]
    if "sparse" in acc or "bufferView" not in acc:
        raise SystemExit("sparse accessors are not followed")
    view = gltf["bufferViews"][acc["bufferView"]]
    n, dt = TYPES[acc["type"]], np.dtype(DTYPES[acc["componentType"]])
    width = n * dt.itemsize
    stride = view.get("byteStride", width)
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    raw = np.frombuffer(binbuf, np.uint8, (acc["count"] - 1) * stride + width, start)
    rows = np.lib.stride_tricks.as_strided(raw, (acc["count"], width), (stride, 1))
    return np.ascontiguousarray(rows).view(dt).reshape(acc["count"], n)


def weld(attributes, indices, degrees):
    """(attributes, indices) with equal vertices merged. attributes: name -> (n, k) array."""
    normal = attributes["NORMAL"].astype(np.float64)
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    rest = np.hstack([a.reshape(len(a), -1).view(np.uint8).reshape(len(a), -1)
                      for k, a in sorted(attributes.items()) if k != "NORMAL"])
    key = np.ascontiguousarray(rest).view(np.dtype((np.void, rest.shape[1]))).ravel()
    _, group = np.unique(key, return_inverse=True)
    group = group.ravel()
    order = np.argsort(group, kind="stable")
    bounds = np.flatnonzero(np.diff(group[order])) + 1
    limit = np.cos(np.radians(degrees))
    target = np.empty(len(group), dtype=np.int64)
    keep, means = [], []
    for members in np.split(order, bounds):
        heads = []  # [new index, first normal, sum]: against the first, so a chain of small steps cannot walk
        for v in members:
            for h in heads:
                if h[1] @ normal[v] >= limit:
                    h[2] += normal[v]
                    target[v] = h[0]
                    break
            else:
                heads.append([len(keep), normal[v], normal[v].copy()])
                target[v] = len(keep)
                keep.append(v)
                means.append(heads[-1][2])
    keep = np.array(keep)
    # Back to the order the first of each appears in, which the vertex cache likes.
    back = np.argsort(keep, kind="stable")
    rank = np.empty_like(back)
    rank[back] = np.arange(len(back))
    out = {k: a[keep[back]] for k, a in attributes.items()}
    mean = np.array(means)[back]
    out["NORMAL"] = (mean / np.linalg.norm(mean, axis=1, keepdims=True)).astype(np.float32)
    return out, rank[target][indices]


def weld_glb(raw, degrees):
    gltf, binbuf = read_glb(raw)
    if len(gltf.get("buffers", [])) != 1 or "uri" in gltf["buffers"][0]:
        raise SystemExit("expects one buffer, the GLB's own binary chunk")
    skinned = {n["mesh"] for n in gltf.get("nodes", []) if "skin" in n and "mesh" in n}
    jobs, touched, done = [], set(), []
    for mi, mesh in enumerate(gltf["meshes"]):
        for p in mesh["primitives"]:
            names = [*p["attributes"].values(), p.get("indices")]
            if mi in skinned or "targets" in p or "indices" not in p or p.get("mode", 4) != 4 or "NORMAL" not in p["attributes"]:
                continue
            jobs.append((mesh.get("name", ""), p))
            touched.update(names)
    for mesh in gltf["meshes"]:  # an accessor another primitive also reads must keep its bytes
        for p in mesh["primitives"]:
            if not any(p is j[1] for j in jobs) and touched & {*p["attributes"].values(), p.get("indices")}:
                raise SystemExit("a primitive shares its accessors with one that cannot be welded")
    fresh = {}  # accessor index -> array
    for name, p in jobs:
        attrs = {k: read_accessor(gltf, binbuf, i) for k, i in p["attributes"].items()}
        idx = read_accessor(gltf, binbuf, p["indices"]).ravel()
        if set(p["attributes"].values()) & set(fresh):
            raise SystemExit("two primitives share vertices: not followed")
        out, new_idx = weld(attrs, idx, degrees)
        done.append((name, len(idx) // 3, len(attrs["POSITION"]), len(out["POSITION"])))
        for k, i in p["attributes"].items():
            fresh[i] = out[k]
        fresh[p["indices"]] = new_idx.astype(np.uint32 if len(out["POSITION"]) > 65535 else np.uint16)
    # Repack: the untouched views as they are, then a view per rewritten accessor.
    used = {a["bufferView"] for i, a in enumerate(gltf["accessors"]) if i not in fresh and "bufferView" in a}
    used |= {im["bufferView"] for im in gltf.get("images", []) if "bufferView" in im}
    packed, views, moved = bytearray(), [], {}

    def add(data, view):
        packed.extend(b"\0" * (-len(packed) % 4))
        views.append({**view, "buffer": 0, "byteOffset": len(packed), "byteLength": len(data)})
        packed.extend(data)
        return len(views) - 1

    for vi, view in enumerate(gltf["bufferViews"]):
        if vi in used:
            o = view.get("byteOffset", 0)
            moved[vi] = add(binbuf[o:o + view["byteLength"]], view)
    for i, acc in enumerate(gltf["accessors"]):
        if i in fresh:
            data = fresh[i]
            index = data.ndim == 1
            acc["bufferView"] = add(data.tobytes(), {"target": 34963 if index else 34962})
            acc.pop("byteOffset", None)
            acc["count"] = len(data)
            if index:
                acc["componentType"] = 5125 if data.dtype == np.uint32 else 5123
        elif "bufferView" in acc:
            acc["bufferView"] = moved[acc["bufferView"]]
    for im in gltf.get("images", []):
        if "bufferView" in im:
            im["bufferView"] = moved[im["bufferView"]]
    gltf["bufferViews"] = views
    gltf["buffers"][0]["byteLength"] = len(packed)
    return write_glb(gltf, bytes(packed)), done


def self_test():
    ok = True

    def check(cond, what):
        nonlocal ok
        print(("ok   " if cond else "FAIL ") + what)
        ok = ok and bool(cond)

    tilt = lambda d: [np.sin(np.radians(d)), 0.0, np.cos(np.radians(d))]
    # Two triangles of a quad, six corners. Corners 1 and 2 of the first are 2 and 0 of the second.
    pos = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 1, 0], [1, 1, 0], [1, 0, 0]], np.float32)
    uv = pos[:, :2].copy()
    idx = np.arange(6)

    def run(normals, uvs=uv, degrees=2.0):
        return weld({"POSITION": pos, "NORMAL": np.array(normals, np.float32), "TEXCOORD_0": uvs}, idx, degrees)

    out, new = run([tilt(0)] * 6)
    check(len(out["POSITION"]) == 4, "a flat quad of six corners welds to four, got %d" % len(out["POSITION"]))
    check(np.array_equal(out["POSITION"][new], pos) and np.array_equal(out["TEXCOORD_0"][new], uv), "every corner still finds its own position and UV, in order")
    out, new = run([tilt(0)] * 3 + [tilt(1)] * 3)
    check(len(out["POSITION"]) == 4 and np.allclose(out["NORMAL"][new[1]], tilt(0.5), atol=1e-4), "normals 1 degree apart weld to their mean")
    out, _ = run([tilt(0)] * 3 + [tilt(30)] * 3)
    check(len(out["POSITION"]) == 6, "a 30 degree edge stays hard")
    seam = uv.copy()
    seam[3:] += 0.5
    out, _ = run([tilt(0)] * 6, seam)
    check(len(out["POSITION"]) == 6, "a UV seam stays split")
    # The whole file: the welded mesh beside an image and a mesh with morph targets.
    blob, views, accs = bytearray(), [], []
    for a, t in ((pos, "VEC3"), (np.array([tilt(0)] * 6, np.float32), "VEC3"), (uv, "VEC2"), (idx.astype(np.uint16), "SCALAR")) * 2:
        blob += b"\0" * (-len(blob) % 4)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes})
        accs.append({"bufferView": len(views) - 1, "count": len(a), "type": t, "componentType": 5123 if t == "SCALAR" else 5126})
        blob += a.tobytes()
    blob += b"\0" * (-len(blob) % 4)
    views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": 5})
    blob += b"image"
    prim = lambda o: {"attributes": {"POSITION": o, "NORMAL": o + 1, "TEXCOORD_0": o + 2}, "indices": o + 3, "material": 0}
    gltf = {"asset": {"version": "2.0"}, "buffers": [{"byteLength": len(blob)}], "bufferViews": views, "accessors": accs,
            "images": [{"bufferView": 8, "mimeType": "image/png"}], "materials": [{"name": "m"}],
            "meshes": [{"name": "a", "primitives": [prim(0)]}, {"name": "b", "primitives": [{**prim(4), "targets": [{"POSITION": 4}]}]}]}
    raw, done = weld_glb(write_glb(gltf, bytes(blob)), 2.0)
    g, b = read_glb(raw)
    p = g["meshes"][0]["primitives"][0]
    got = read_accessor(g, b, p["attributes"]["POSITION"])[read_accessor(g, b, p["indices"]).ravel()]
    check(done == [("a", 2, 6, 4)] and np.array_equal(got, pos), "in a file, the plain mesh welds and draws the same corners")
    check(np.array_equal(read_accessor(g, b, 4), pos), "the mesh with morph targets keeps its vertices")
    v = g["bufferViews"][g["images"][0]["bufferView"]]
    check(b[v["byteOffset"]:v["byteOffset"] + 5] == b"image", "the image keeps its bytes")
    print("RESULT", "PASS" if ok else "FAIL")
    return 0 if ok else 1


def main(argv):
    if argv[:1] == ["--self-test"]:
        return self_test()
    if len(argv) < 2:
        print(__doc__)
        return 2
    degrees = float(argv[argv.index("--degrees") + 1]) if "--degrees" in argv else 2.0
    raw = open(argv[0], "rb").read()
    out, done = weld_glb(raw, degrees)
    for name, tris, before, after in done:
        print(f"{name}: {tris:,} triangles, {before:,} -> {after:,} vertices")
    print(f"{argv[0]}: {len(raw):,} -> {len(out):,} bytes, {sum(d[2] for d in done):,} -> {sum(d[3] for d in done):,} vertices")
    open(argv[1], "wb").write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
