"""Which probes of tools/probes.txt one of several machines runs (#620).

CI splits the suite over a matrix, because one probe after the other took 174
minutes. Every probe goes to exactly one shard, the slowest first and each to the
shard with the least to do so far. How slow a probe is stands behind it in
probes.txt ("# 254 s", CI's time); one without a number counts as USUAL. A number
that is wrong or missing only makes the shards uneven, it never loses a probe.

    python tools/probe_shard.py 3/10 [manifest]   # the scenes of the third of ten, one per line
    python tools/probe_shard.py --plan 10         # minutes per shard
    python tools/probe_shard.py --self-test

tools/run_tests.sh calls it when SHARD is set: SHARD=3/10 tools/run_tests.sh
"""
import os
import re
import sys

MANIFEST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "probes.txt")
USUAL = 12  # seconds: the mean of the probes that have no number (CI, 2026-12-29)
SECONDS = re.compile(r"^\s*(\d+) s\b")


def read(lines):
    """[(scene, seconds)] in the order of the list."""
    out = []
    for raw in lines:
        scene, _, note = raw.partition("#")
        scene = scene.strip()
        if scene:
            m = SECONDS.match(note)
            out.append((scene, int(m.group(1)) if m else USUAL))
    return out


def split(probes, n):
    """n lists of (scene, seconds), each in the order of the list."""
    place = {scene: i for i, (scene, _) in enumerate(probes)}
    shards = [[] for _ in range(n)]
    load = [0] * n
    for scene, secs in sorted(probes, key=lambda p: (-p[1], p[0])):
        k = load.index(min(load))
        shards[k].append((scene, secs))
        load[k] += secs
    return [sorted(s, key=lambda p: place[p[0]]) for s in shards]


def parse(spec):
    m = re.fullmatch(r"(\d+)/(\d+)", spec)
    if not m or not 1 <= int(m.group(1)) <= int(m.group(2)):
        raise SystemExit("probe_shard: expected <shard>/<shards> as in 3/10, got %r" % spec)
    return int(m.group(1)), int(m.group(2))


def self_test():
    with open(MANIFEST, encoding="utf-8") as f:
        probes = read(f)
    assert len(probes) > 100, "the manifest cannot be read"
    for n in range(1, 21):
        shards = split(probes, n)
        seen = [scene for s in shards for scene, _ in s]
        assert sorted(seen) == sorted(scene for scene, _ in probes), "%d shards: not every probe once" % n
        assert all(shards), "%d shards: one has nothing to do" % n
        loads = [sum(secs for _, secs in s) for s in shards]
        assert max(loads) - min(loads) <= max(secs for _, secs in probes), "%d shards: uneven, %s" % (n, loads)
    assert read(["# a comment\n", "\n", "res://a.tscn\n", "res://b.tscn  # 90 s\n", "res://c.tscn # 3 cases\n"]) \
        == [("res://a.tscn", USUAL), ("res://b.tscn", 90), ("res://c.tscn", USUAL)], "numbers behind a probe"
    for bad in ("0/10", "11/10", "3", "3/0", ""):
        try:
            parse(bad)
        except SystemExit:
            continue
        raise AssertionError("%r is no shard and was taken for one" % bad)
    print("probe_shard self-test OK: %d probes" % len(probes))


def main(argv):
    if argv[:1] == ["--self-test"]:
        return self_test()
    if argv[:1] == ["--plan"] and len(argv) == 2:
        with open(MANIFEST, encoding="utf-8") as f:
            for i, s in enumerate(split(read(f), int(argv[1]))):
                print("shard %2d: %3d probes, %.1f min" % (i + 1, len(s), sum(secs for _, secs in s) / 60))
        return None
    if not argv:
        raise SystemExit(__doc__)
    k, n = parse(argv[0])
    with open(argv[1] if len(argv) > 1 else MANIFEST, encoding="utf-8") as f:
        for scene, _ in split(read(f), n)[k - 1]:
            print(scene)
    return None


if __name__ == "__main__":
    main(sys.argv[1:])
