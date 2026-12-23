"""Shrink the base-colour (or emissive) pictures embedded in a GLB to at most N pixels a side.

A texture embedded in a GLB has no .import of its own, so Godot's
process/size_limit cannot cap it: the picture has to shrink in the file (#56).
Only images that every reference uses as a material's baseColorTexture are
touched, or with --slot emissiveTexture as its emissiveTexture (an image also used
as another map is left alone, as is one already at or under the cap). Each is resized with Lanczos and
written back in its own format (PNG stays PNG, JPEG stays JPEG at quality 95).
Every other byte of the file keeps its value: accessors, meshes, nodes,
materials and names; only the binary chunk is repacked around the new pictures.

Measure before shrinking: tools/texture_cap_ab.tscn with slots=albedo (or
slots=emission) renders the model with the pictures full size and capped in one
process.

    python tools/glb_cap_textures.py <in.glb> <out.glb> [--max 512] [--slot emissiveTexture]
    python tools/glb_cap_textures.py --self-test     # the rules above, on GLBs built in memory (CI)
"""
import io
import json
import struct
import sys

from PIL import Image

GLB_MAGIC = 0x46546C67
JSON_CHUNK = 0x4E4F534A
BIN_CHUNK = 0x004E4942
# Extensions that can point at images some other way than textures[].source.
IMAGE_EXTENSIONS = ("KHR_texture_basisu", "EXT_texture_webp", "MSFT_texture_dds", "EXT_texture_avif")


def read_glb(raw):
    magic, _version, length = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC:
        raise ValueError("not a GLB")
    off, gltf, binbuf = 12, None, b""
    while off < length:
        clen, ctype = struct.unpack_from("<II", raw, off)
        body = raw[off + 8: off + 8 + clen]
        if ctype == JSON_CHUNK:
            gltf = json.loads(body.decode("utf-8"))
        elif ctype == BIN_CHUNK:
            binbuf = body
        off += 8 + clen
    return gltf, binbuf


def write_glb(gltf, binbuf):
    js = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    js += b" " * (-len(js) % 4)
    binbuf += b"\0" * (-len(binbuf) % 4)
    total = 12 + 8 + len(js) + 8 + len(binbuf)
    return (struct.pack("<III", GLB_MAGIC, 2, total) + struct.pack("<II", len(js), JSON_CHUNK) + js
            + struct.pack("<II", len(binbuf), BIN_CHUNK) + binbuf)


def _texture_refs(node, out, key=None):
    """(textureInfo key, texture index) for every textureInfo under node."""
    if isinstance(node, dict):
        if key is not None and "index" in node and isinstance(node["index"], int):
            out.append((key, node["index"]))
        for k, v in node.items():
            _texture_refs(v, out, k)
    elif isinstance(node, list):
        for v in node:
            _texture_refs(v, out, key)
    return out


def images_only_in(gltf, slot):
    """Image indices that every reference uses as `slot`."""
    uses = {}
    for mat in gltf.get("materials", []):
        for key, tex in _texture_refs(mat, []):
            src = gltf["textures"][tex].get("source")
            if src is not None:
                uses.setdefault(src, set()).add(key)
    return sorted(i for i, keys in uses.items() if keys == {slot})


def cap(raw, limit, slot="baseColorTexture"):
    """The GLB with one slot's pictures capped, and a list of what changed."""
    gltf, binbuf = read_glb(raw)
    used = [e for e in gltf.get("extensionsUsed", []) if e in IMAGE_EXTENSIONS]
    if used:
        raise SystemExit(f"uses {used}: images may be referenced in ways this script does not follow")
    if len(gltf.get("buffers", [])) != 1 or "uri" in gltf["buffers"][0]:
        raise SystemExit("expects one buffer, the GLB's own binary chunk")
    images = gltf.get("images", [])
    new_bytes, changes = {}, []
    for i in images_only_in(gltf, slot):
        img = images[i]
        if "bufferView" not in img:
            continue
        view = gltf["bufferViews"][img["bufferView"]]
        start = view.get("byteOffset", 0)
        data = binbuf[start:start + view["byteLength"]]
        pic = Image.open(io.BytesIO(data))
        w, h = pic.size
        if max(w, h) <= limit:
            continue
        s = limit / max(w, h)
        small = pic.resize((max(1, round(w * s)), max(1, round(h * s))), Image.Resampling.LANCZOS)
        out = io.BytesIO()
        if img.get("mimeType") == "image/jpeg":
            small.convert("RGB").save(out, "JPEG", quality=95)
        else:
            small.save(out, "PNG", optimize=True)
        new_bytes[img["bufferView"]] = out.getvalue()
        changes.append((i, img.get("name", ""), (w, h), small.size, len(data), len(out.getvalue())))
    if not changes:
        return raw, []
    # Repack every view in order, 4-byte aligned, with the new pictures in place.
    packed = bytearray()
    for vi, view in enumerate(gltf["bufferViews"]):
        start = view.get("byteOffset", 0)
        data = new_bytes.get(vi, binbuf[start:start + view["byteLength"]])
        packed += b"\0" * (-len(packed) % 4)
        view["byteOffset"] = len(packed)
        view["byteLength"] = len(data)
        packed += data
    gltf["buffers"][0]["byteLength"] = len(packed)
    return write_glb(gltf, bytes(packed)), changes


def self_test():
    def png(size, colour):
        b = io.BytesIO()
        Image.new("RGB", size, colour).save(b, "PNG")
        return b.getvalue()
    accessor = struct.pack("<9f", 0, 0, 0, 1, 0, 0, 0, 1, 0)
    pics = [png((64, 32), (200, 10, 10)), png((64, 64), (10, 200, 10)), png((64, 64), (10, 10, 200)), png((16, 16), (9, 9, 9)), png((64, 64), (90, 80, 10))]
    blob, views = bytearray(), []
    for part in [accessor] + pics:
        blob += b"\0" * (-len(blob) % 4)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(part)})
        blob += part
    gltf = {
        "asset": {"version": "2.0"},
        "buffers": [{"byteLength": len(blob)}],
        "bufferViews": views,
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"}],
        "meshes": [{"name": "m", "primitives": [{"attributes": {"POSITION": 0}, "material": 0}]}],
        "images": [{"bufferView": 1 + i, "mimeType": "image/png", "name": f"img{i}"} for i in range(5)],
        "textures": [{"source": i} for i in range(5)],
        "materials": [
            {"name": "a", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}},
            # image 1: base colour here, emissive below -> shared, left alone
            {"name": "b", "pbrMetallicRoughness": {"baseColorTexture": {"index": 1}}, "emissiveTexture": {"index": 1}},
            {"name": "c", "normalTexture": {"index": 2}},
            {"name": "d", "pbrMetallicRoughness": {"baseColorTexture": {"index": 3}}},  # already small
            {"name": "e", "emissiveTexture": {"index": 4}},
        ],
    }
    raw = write_glb(gltf, bytes(blob))
    out, changes = cap(raw, 32)
    g2, b2 = read_glb(out)
    ok = True

    def check(cond, what):
        nonlocal ok
        print(("ok   " if cond else "FAIL ") + what)
        ok = ok and cond

    def pic(g, b, i):
        v = g["bufferViews"][g["images"][i]["bufferView"]]
        return b[v["byteOffset"]:v["byteOffset"] + v["byteLength"]]

    check([c[0] for c in changes] == [0], "only the base-colour-only image over the cap changes, got %s" % [c[0] for c in changes])
    check(Image.open(io.BytesIO(pic(g2, b2, 0))).size == (32, 16), "it keeps its aspect: 64x32 -> 32x16")
    check(all(pic(g2, b2, i) == pics[i] for i in (1, 2, 3, 4)), "the shared, normal, small and emissive images keep their bytes")
    v = g2["bufferViews"][0]
    check(b2[v["byteOffset"]:v["byteOffset"] + v["byteLength"]] == accessor, "accessor data keeps its bytes")
    check(all(v["byteOffset"] % 4 == 0 for v in g2["bufferViews"]), "every view stays 4-byte aligned")
    check(0 <= len(b2) - g2["buffers"][0]["byteLength"] < 4, "the buffer length is the chunk's, less its padding")
    strip = lambda g: {k: v for k, v in g.items() if k not in ("bufferViews", "buffers")}
    check(strip(g2) == strip(gltf), "nodes, meshes, materials, images and names are unchanged")
    check(cap(out, 32)[1] == [], "a second pass changes nothing")
    lit, changes = cap(raw, 32, "emissiveTexture")
    g3, b3 = read_glb(lit)
    check([c[0] for c in changes] == [4], "--slot emissiveTexture changes only the emissive-only image, got %s" % [c[0] for c in changes])
    check(all(pic(g3, b3, i) == pics[i] for i in range(4)), "and leaves the shared and base-colour ones their bytes")
    print("RESULT", "PASS" if ok else "FAIL")
    return 0 if ok else 1


def main(argv):
    if argv[:1] == ["--self-test"]:
        return self_test()
    if len(argv) < 2:
        print(__doc__)
        return 2
    limit = int(argv[argv.index("--max") + 1]) if "--max" in argv else 512
    slot = argv[argv.index("--slot") + 1] if "--slot" in argv else "baseColorTexture"
    if slot not in ("baseColorTexture", "emissiveTexture"):
        raise SystemExit(f"--slot is baseColorTexture or emissiveTexture, not {slot}")
    raw = open(argv[0], "rb").read()
    out, changes = cap(raw, limit, slot)
    if not changes:
        print(f"{argv[0]}: no {slot} picture over {limit} px, nothing written")
        return 1
    for i, name, before, after, b0, b1 in changes:
        print(f"image {i} {name!r}: {before[0]}x{before[1]} -> {after[0]}x{after[1]}, {b0:,} -> {b1:,} bytes")
    open(argv[1], "wb").write(out)
    print(f"{argv[0]}: {len(raw):,} -> {len(out):,} bytes, {len(changes)} picture(s) capped at {limit}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
